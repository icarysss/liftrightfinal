#!/usr/bin/env python3
"""
LiftRight — Stage 2 live terminal test
======================================

Reads the ESP32 sensor stream over serial, segments reps in real time with the
SAME RepSegmenter used offline, evaluates each completed rep with the SAME rule
engine, and prints the verdict as you lift:

    REP  4: BAD  rom= 34.1  — Squat deeper — hit full depth before standing up.

No app rebuild, no file round-trip. Tweak a threshold in liftright_rules.py,
re-run this, do a set, watch it call your reps. That's the fast loop.

REQUIREMENTS
------------
    pip install pyserial
    build_reps.py and liftright_rules.py in the same folder as this script.

RUN
---
    python live_stream_demo.py --exercise squat --port COM5 --baud 115200
    (Windows ports look like COM5; macOS/Linux like /dev/ttyUSB0 or /dev/cu.usbserial-XXXX)

    On connect, this sends the same calibration handshake as the Arduino/
    PlatformIO Serial Monitor: writes 'c' to trigger calibration, echoes the
    firmware's status messages to the terminal, waits for you to press Enter
    once calibration looks done, then writes 'l' to start the data stream.
    Override the characters with --calibrate-char / --start-char, or skip the
    handshake entirely with --skip-calibration if the board is already
    streaming.

EXPECTED SERIAL FORMAT
----------------------
Each line = one sample, the same 18 comma-separated fields as the recorded .txt:
    t_ms, a1x,a1y,a1z, g1x,g1y,g1z, a2x,a2y,a2z, g2x,g2y,g2z,
    jointAngle, accelFlex, offAxis, emg, atRest

If your firmware prints a different order or a subset, adjust parse_line() below —
that's the ONE project-specific spot. Everything else is shared with the offline path.

To test WITHOUT hardware, use --replay <file.txt> to stream a recorded file through
the exact same path at real-ish speed.
"""

import argparse
import time

import build_reps as br
import liftright_rules as lr


def parse_line(line):
    """
    Turn one serial line into a sample dict. Returns None for non-data lines
    (boot messages, blanks, partial reads). ADJUST HERE if your firmware's
    output columns differ from the recorded .txt layout.
    """
    line = line.strip()
    if not line:
        return None
    parts = line.split(",")
    if len(parts) < len(br.RAW_COLS):
        return None
    try:
        return {name: float(v) for name, v in zip(br.RAW_COLS, parts)}
    except ValueError:
        return None  # header/boot text, not a sample


# Which gate signal each exercise segments on. Most exercises re-anchor to a clean
# pose every rep, so the fused jointAngle is reliable. The RDL hip hinge does NOT —
# its jointAngle drifts away and merges reps — so it gates on the drift-free
# accelFlex channel instead (see build_reps.RepSegmenter docstring).
GATE_BY_EXERCISE = {"rdl": "accelFlex"}


def run(sample_source, exercise, sensitivity="loose"):
    """Drive the segmenter+engine from any iterator of raw lines."""
    gate = GATE_BY_EXERCISE.get(exercise, "jointAngle")
    seg = br.RepSegmenter(gate=gate)
    reference = {}                             # grows as reps complete (for bicep heuristic)
    completed = []

    print(f"\nLiftRight live test — exercise={exercise}, sensitivity={sensitivity}")
    print("waiting for reps... (Ctrl+C to stop)\n")

    for line in sample_source:
        s = parse_line(line)
        if s is None:
            continue
        rep = seg.feed(s)
        if rep:
            _handle_rep(rep, exercise, sensitivity, completed)

    # flush a rep still in progress at end of stream
    rep = seg.finish()
    if rep:
        _handle_rep(rep, exercise, sensitivity, completed)

    _summary(completed)


def _handle_rep(rep, exercise, sensitivity, completed):
    import pandas as pd
    # session reference from reps so far (used by the bicep curl/ext heuristic)
    prior = completed + [rep]
    reference = lr.compute_session_reference(pd.DataFrame(prior))

    res = lr.evaluate_rep(rep, exercise, sensitivity, reference)
    rep["_verdict"] = res["verdict"]
    completed.append(rep)

    tag = "BAD " if res["verdict"] == "bad" else "good"
    msg = f'  — {" ".join(res["messages"])}' if res["verdict"] == "bad" else ""
    print(f"REP {rep['rep_number']:>2}: {tag} rom={rep['rom_deg']:6.1f}{msg}")


def _summary(completed):
    if not completed:
        print("\n(no reps detected)")
        return
    bad = sum(1 for r in completed if r.get("_verdict") == "bad")
    print(f"\nset complete — {len(completed)} reps, {bad} flagged bad.")


def tee_raw(source, path):
    """
    Pass raw lines through unchanged while appending each DATA line to `path`.
    Writes only lines that parse as samples, so the saved file is a clean raw
    .txt in the RAW_COLS layout — replayable via --replay and inspectable to
    tune the segmenter. Non-data lines (boot/calibration text) are skipped.
    """
    with open(path, "w", encoding="utf-8") as fh:
        for line in source:
            if parse_line(line) is not None:
                fh.write(line if line.endswith("\n") else line + "\n")
                fh.flush()
            yield line


def replay_lines(path, fs=50):
    """Yield lines from a recorded .txt at ~real time, to test without hardware."""
    dt = 1.0 / fs
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for ln in fh:
            yield ln
            time.sleep(dt * 0.2)   # 5x speed so a set doesn't take a full minute


def serial_lines(port, baud, calibrate_char="c", start_char="l", line_ending="\n",
                  skip_calibration=False):
    """
    Yield lines from the ESP32 serial port.

    Mirrors the same handshake used in the Arduino/PlatformIO Serial Monitor:
    send `calibrate_char`, watch the firmware's calibration status messages,
    then (once you confirm it's done) send `start_char` to begin the data
    stream. Pass skip_calibration=True to go straight to reading, e.g. if the
    firmware is already calibrated/streaming from a prior run.
    """
    try:
        import serial  # pyserial
    except ImportError:
        raise SystemExit("pyserial not installed. Run:  pip install pyserial")
    import threading

    ser = serial.Serial(port, baud, timeout=1)
    try:
        time.sleep(2)  # let the board finish its reset-on-connect boot
        ser.reset_input_buffer()

        if not skip_calibration:
            ser.write((calibrate_char + line_ending).encode())
            print(f"\nsent calibration trigger ({calibrate_char!r}). "
                  f"watching for calibration messages...")
            print("press Enter here once calibration looks done to start streaming.\n")

            ready = threading.Event()
            threading.Thread(target=lambda: (input(), ready.set()), daemon=True).start()

            while not ready.is_set():
                raw = ser.readline()
                if raw:
                    line = raw.decode("utf-8", errors="ignore").rstrip()
                    if line:
                        print(f"  [esp32] {line}")

            ser.reset_input_buffer()
            ser.write((start_char + line_ending).encode())
            print(f"\nsent start-stream trigger ({start_char!r}). reading samples...\n")

        while True:
            raw = ser.readline()
            if raw:
                yield raw.decode("utf-8", errors="ignore")
    finally:
        ser.close()


def main():
    ap = argparse.ArgumentParser(description="LiftRight live rep verdict stream")
    ap.add_argument("--exercise", required=True, choices=list(lr.THRESHOLDS))
    ap.add_argument("--sensitivity", default="loose", choices=["loose", "balanced"])
    ap.add_argument("--port", help="serial port (e.g. COM5, /dev/ttyUSB0)")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--replay", help="replay a recorded .txt instead of live serial")
    ap.add_argument("--calibrate-char", default="c",
                     help="character sent to trigger firmware calibration (default 'c')")
    ap.add_argument("--start-char", default="l",
                     help="character sent to start the data stream after calibration (default 'l')")
    ap.add_argument("--skip-calibration", action="store_true",
                     help="skip the calibrate/start handshake and read the port directly")
    ap.add_argument("--record", metavar="FILE.txt",
                     help="save the raw live sample stream to a .txt (replayable, for tuning)")
    args = ap.parse_args()

    if args.replay:
        src = replay_lines(args.replay)
    elif args.port:
        src = serial_lines(args.port, args.baud, args.calibrate_char, args.start_char,
                            skip_calibration=args.skip_calibration)
    else:
        ap.error("provide --port for live serial, or --replay <file.txt> to test")

    if args.record:
        src = tee_raw(src, args.record)
        print(f"recording raw stream to {args.record}")

    try:
        run(src, args.exercise, args.sensitivity)
    except KeyboardInterrupt:
        print("\nstopped.")


if __name__ == "__main__":
    main()
