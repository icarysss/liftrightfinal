"""
liftright_recorder.py
==================================================================
Records the Arduino serial stream to a CSV and auto-segments reps when the
session ends. Replaces the Serial-Monitor -> Notepad -> Claude workflow.

Per session it captures PARTICIPANT + EXERCISE + FORM LABEL up front, so every
rep is labeled at record time (no rep-by-rep marking later). Collect each
condition as its own single-label session: one 'good' set, then one set per
deliberate error.

Flow:
  1. asks participant id, exercise (1-4), form label, expected rep count
  2. sends calibration keypress 'c', waits for you to confirm it finished
  3. sends 'l' to start the stream, writes every data line to a CSV
  4. sends 'l' to stop, segments immediately, prints the rep count
  5. warns on COUNT MISMATCH so you can re-record on the spot

Windows setup (one time):
    pip install pyserial pandas numpy scipy

Run:
    python liftright_recorder.py --port COM5
    python liftright_recorder.py --list        (to find your COM port)
"""

import argparse
import sys
import time
import threading
from pathlib import Path

try:
    import serial
    import serial.tools.list_ports
except ImportError:
    sys.exit("Missing pyserial. Run:  pip install pyserial pandas numpy scipy")

import liftright_segmenter as seg

BAUD = 115200
EXERCISES = ["bicep", "tricep", "squat", "rdl"]

# Suggested form labels per exercise (you can type any label though).
FORMS = {
    "bicep":  ["good", "incompletecurl", "incompleteextension", "elbowdrift", "snapback"],
    "tricep": ["good", "incompleteextension", "snapback", "flare"],
    "squat":  ["good", "shallow", "fastdescent"],
    "rdl":    ["good", "excessivekneebend", "bounce"],
}
OUTDIR = Path("sessions")


def list_ports():
    ports = list(serial.tools.list_ports.comports())
    if not ports:
        print("No serial ports found. Is the Arduino plugged in?")
        return
    print("Available serial ports:")
    for p in ports:
        print(f"  {p.device}  ({p.description})")


def pick_from(prompt, options):
    print(f"\n{prompt}")
    for i, o in enumerate(options, 1):
        print(f"  {i}. {o}")
    print("  (or type a custom label)")
    while True:
        c = input("Choose: ").strip()
        if c.isdigit() and 1 <= int(c) <= len(options):
            return options[int(c) - 1]
        if c:                     # allow a free-text custom label
            return c.lower().replace(" ", "")
        print("  Please choose a number or type a label.")


def next_filepath(participant, exercise, form):
    OUTDIR.mkdir(exist_ok=True)
    n = 1
    while (OUTDIR / f"{participant}_{exercise}_{form}_{n}.csv").exists():
        n += 1
    return OUTDIR / f"{participant}_{exercise}_{form}_{n}.csv"


class SerialReader(threading.Thread):
    def __init__(self, ser):
        super().__init__(daemon=True)
        self.ser = ser
        self.recording = False
        self.lines = []
        self.header_written = False
        self.fh = None
        self._stop = False
        self.echo = True

    def start_recording(self, path):
        self.fh = open(path, "w", newline="")
        self.header_written = False
        self.lines = []
        self.recording = True

    def stop_recording(self):
        self.recording = False
        if self.fh:
            self.fh.flush(); self.fh.close(); self.fh = None

    def run(self):
        while not self._stop:
            try:
                raw = self.ser.readline().decode("utf-8", errors="ignore").strip()
            except Exception:
                continue
            if not raw:
                continue
            if self.echo and not self.recording:
                print(f"   [arduino] {raw}")
            if self.recording:
                if raw.startswith("#"):
                    if "t_ms" in raw and not self.header_written:
                        header = raw.split("CSV ON")[-1].strip()
                        self.fh.write(header + "\n"); self.header_written = True
                    continue
                # write the column header on the first data-looking line if the
                # firmware didn't emit a banner
                if not self.header_written and "t_ms" in raw:
                    self.fh.write(raw + "\n"); self.header_written = True; continue
                self.fh.write(raw + "\n")
                self.lines.append(raw)

    def stop(self):
        self._stop = True


def run_session(reader, ser, participant):
    exercise = pick_from("Which exercise?", EXERCISES)
    form = pick_from(f"Form label for this set ({exercise})?", FORMS.get(exercise, ["good", "bad"]))
    try:
        expected = int(input("How many reps will they do this set? ").strip())
    except ValueError:
        expected = None

    input("\nPress ENTER, then have them hold the START position "
          "(straight arm / standing). I'll send 'c' to calibrate...")
    reader.echo = True
    ser.write(b"c\n")
    print("Calibrating... follow the device prompts (straight, then bent).")
    time.sleep(1.0)
    input("When calibration has FINISHED on the device, press ENTER to arm recording...")

    path = next_filepath(participant, exercise, form)
    ser.write(b"l\n")
    reader.start_recording(path)
    print(f"\n>>> RECORDING [{exercise}/{form}] -> {path.name}. Do the reps now.")
    input(">>> Press ENTER the moment they finish the set...")
    ser.write(b"l\n")
    time.sleep(0.3)
    reader.stop_recording()
    n_lines = len(reader.lines)
    print(f">>> Stopped. {n_lines} samples captured.")
    if n_lines < 50:
        print("!! Very few samples — check the connection / that 'l' started the stream.")
        return

    try:
        reps = seg.segment_file(str(path), exercise=exercise, form=form,
                                participant=participant, expected=expected)
        n = len(reps)
        print(f">>> Segmented {n} reps -> {path.stem}_reps.csv")
        if expected is not None and n != expected:
            print(f"!!  COUNT MISMATCH: expected {expected}, got {n}. "
                  f"Re-record or hand-check before using this file.")
        else:
            print("    Count matches. Good to go.")
    except Exception as e:
        print(f"!! Segmentation failed: {e}. Raw CSV is still saved at {path}.")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", help="e.g. COM5")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if args.list or not args.port:
        list_ports()
        if not args.port:
            sys.exit("\nRe-run with --port COMx")

    ser = serial.Serial(args.port, BAUD, timeout=1)
    time.sleep(2)
    reader = SerialReader(ser); reader.start()
    print(f"Connected to {args.port} @ {BAUD}.")

    participant = input("Participant ID (e.g. p01): ").strip() or "anon"
    try:
        while True:
            run_session(reader, ser, participant)
            again = input("\nAnother set? [Enter=yes / n=new participant / q=quit]: ").strip().lower()
            if again == "q":
                break
            if again == "n":
                participant = input("New participant ID: ").strip() or "anon"
    finally:
        reader.stop(); ser.close()
        print("Closed serial port. Files are in the 'sessions' folder.")


if __name__ == "__main__":
    main()
