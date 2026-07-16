#!/usr/bin/env python3
"""
LiftRight — rep segmenter (build_reps)
======================================

Turns a raw per-sample sensor stream into per-rep summary rows matching the
LiftRight `_reps.csv` schema. ONE detection core, usable two ways:

  * BATCH   — segment a whole recorded .txt file offline.
  * STREAM  — feed samples one at a time (live from the ESP32); a completed
              rep is returned the instant it ends.

Because both paths share the same RepSegmenter state machine, offline results
and live results agree — no "works on the file, breaks on the stream" surprise.

SEGMENTATION SIGNAL (hybrid, as chosen):
  EMG when the channel is alive; jointAngle deviation as fallback when EMG is
  dead/flat (several LiftRight units log EMG pinned at ~7-42). The segmenter
  auto-detects which to use from the signal's dynamic range, per session.

  A "rep" = one active excursion: the gating signal rises above a rest baseline,
  stays up, then returns to rest (hysteresis prevents double-counting on wobble).
  Rep metrics (rom_deg, peak/baseline angle, peak_emg, mean_offAxis) are always
  computed from jointAngle/EMG over the rep window, so rom_deg stays comparable
  to the existing reference set regardless of which gate fired.

RAW INPUT COLUMNS (18, comma-separated; leading name/comment/blank lines skipped):
  t_ms, a1x,a1y,a1z, g1x,g1y,g1z, a2x,a2y,a2z, g2x,g2y,g2z,
  jointAngle, accelFlex, offAxis, emg, atRest

OUTPUT COLUMNS (_reps.csv schema; err_ columns are blank placeholders — the rule
engine fills verdicts, the segmenter does not label form):
  rep_number, start_row, end_row, n_samples, start_t_ms, end_t_ms,
  rest_baseline_jointAngle, peak_jointAngle, rom_deg, peak_emg, mean_offAxis,
  human_label

USAGE
-----
  # batch: segment one recording
  python build_reps.py raw_session.txt --out session_reps.csv

  # batch: print rep count only (quick check)
  python build_reps.py raw_session.txt

  # stream: see live_stream_demo.py for wiring to a serial port
"""

import argparse
import csv
import io
import os
from collections import deque

RAW_COLS = ["t_ms", "a1x", "a1y", "a1z", "g1x", "g1y", "g1z",
            "a2x", "a2y", "a2z", "g2x", "g2y", "g2z",
            "jointAngle", "accelFlex", "offAxis", "emg", "atRest"]

OUT_COLS = ["rep_number", "start_row", "end_row", "n_samples",
            "start_t_ms", "end_t_ms", "rest_baseline_jointAngle",
            "peak_jointAngle", "rom_deg", "peak_emg", "mean_offAxis",
            "human_label"]


# ---------------------------------------------------------------------------
# Tuning constants (50 Hz sensor). Change here if your sample rate differs.
# ---------------------------------------------------------------------------
FS = 50                       # sample rate (Hz) — LiftRight logs at 50 Hz (20 ms)
SMOOTH_N = 7                  # moving-average window on the gating signal (~140 ms)
MIN_REP_SAMPLES = 30          # reject blips shorter than ~0.6 s
MIN_REP_ROM = 5.0             # reject "reps" with < 5 deg of motion (noise/false trigger)
MIN_REST_SAMPLES = 8          # samples below-threshold needed to close a rep (~0.16 s)
ON_FRAC = 0.35                # enter ACTIVE at baseline + ON_FRAC * span
OFF_FRAC = 0.20               # leave ACTIVE at baseline + OFF_FRAC * span (hysteresis)
EMG_ALIVE_RANGE = 100.0       # EMG dynamic range above this => treat channel as alive
CALIB_SAMPLES = 100           # samples used to learn baselines before detecting (~2 s)


def _moving_avg(seq, n):
    if len(seq) < n:
        return sum(seq) / len(seq)
    return sum(list(seq)[-n:]) / n


class RepSegmenter:
    """
    Streaming rep detector. Feed samples with .feed(sample); it returns a
    completed-rep dict when a rep ends, else None. Same object works for a whole
    file (feed every row) or a live stream (feed as samples arrive).
    """

    def __init__(self, fs=FS, gate="jointAngle"):
        """
        gate : 'jointAngle' (default, most reliable for exercises that re-anchor
                             to a clean pose each rep — squat/bicep/tricep),
               'accelFlex'  (accelerometer-derived flex angle; gravity-referenced
                             so it does NOT drift. Use for movements where the
                             fused jointAngle accumulates orientation drift and
                             never returns to baseline — e.g. the RDL hip hinge,
                             where jointAngle can ramp away to >150 deg and merge
                             every rep into one. rom_deg is then measured on
                             accelFlex too, so its scale differs from jointAngle.),
               'emg'        (segment on EMG envelope; under-segments some reps
                             even on live channels, kept for experimentation),
               'auto'       (EMG if the channel is clearly alive, else jointAngle).
        """
        self.fs = fs
        self._gate_mode = gate
        # column we threshold on (and measure rom_deg from) unless gating on EMG.
        # 'emg'/'auto' fall back to jointAngle for level tracking during calibration.
        self._gate_col = gate if gate in ("jointAngle", "accelFlex") else "jointAngle"
        self.i = -1                       # sample index (row number in the stream)
        self.rep_number = 0
        self._buf = []                    # rows of the current candidate rep
        self._state = "REST"
        self._below_run = 0
        self._smooth_win = deque(maxlen=SMOOTH_N)
        # rolling stats for baseline/span estimation
        self._gate_hist = deque(maxlen=CALIB_SAMPLES * 4)
        self._emg_min = None
        self._emg_max = None
        self._calibrated = (gate != "auto")   # only 'auto' needs a calibration wait
        self._use_emg = (gate == "emg")
        self._on = None
        self._off = None

    # -- signal helpers ----------------------------------------------------
    def _gate_value(self, s):
        """The signal we threshold on: EMG envelope if using EMG, else the gate column."""
        if self._use_emg:
            return abs(s["emg"])
        return s[self._gate_col]

    def _recalc_levels(self):
        hist = list(self._gate_hist)
        lo = _percentile(hist, 10)
        hi = _percentile(hist, 90)
        span = max(hi - lo, 1e-6)
        self._on = lo + ON_FRAC * span
        self._off = lo + OFF_FRAC * span

    # -- main entry --------------------------------------------------------
    def feed(self, s):
        """
        Feed one sample dict (keys = RAW_COLS, numeric). Returns a rep dict when a
        rep just completed, otherwise None.
        """
        self.i += 1

        # Track EMG range (only needed for 'auto' mode's alive decision)
        e = abs(s["emg"])
        self._emg_min = e if self._emg_min is None else min(self._emg_min, e)
        self._emg_max = e if self._emg_max is None else max(self._emg_max, e)

        # 'auto' mode: wait one calibration window, then pick the gate signal
        if not self._calibrated:
            self._gate_hist.append(s["jointAngle"])   # provisional (jointAngle) during calib
            if self.i + 1 >= CALIB_SAMPLES:
                self._decide_emg_alive()
                self._calibrated = True
            return None  # still learning baselines

        g = self._gate_value(s)
        self._gate_hist.append(g)
        self._smooth_win.append(g)
        gs = _moving_avg(self._smooth_win, SMOOTH_N)

        # warm up level estimation before allowing any transitions
        if len(self._gate_hist) < CALIB_SAMPLES:
            return None
        self._recalc_levels()

        rep = None
        if self._state == "REST":
            if gs >= self._on:
                self._state = "ACTIVE"
                self._buf = [(self.i, s)]
                self._below_run = 0
        else:  # ACTIVE
            self._buf.append((self.i, s))
            if gs <= self._off:
                self._below_run += 1
                if self._below_run >= MIN_REST_SAMPLES:
                    rep = self._close_rep()
                    self._state = "REST"
                    self._below_run = 0
            else:
                self._below_run = 0
        return rep

    def _decide_emg_alive(self):
        """'auto' mode only: use EMG if its dynamic range clears the alive floor."""
        rng = (self._emg_max or 0) - (self._emg_min or 0)
        self._use_emg = rng >= EMG_ALIVE_RANGE

    def _close_rep(self):
        rows = self._buf
        if len(rows) < MIN_REP_SAMPLES:
            return None
        idxs = [i for i, _ in rows]
        ja = [r["jointAngle"] for _, r in rows]
        emg = [r["emg"] for _, r in rows]
        off = [r["offAxis"] for _, r in rows]
        t = [r["t_ms"] for _, r in rows]
        base = min(ja)                     # jointAngle baseline/peak kept for the
        peak = max(ja)                     # output columns and the bicep heuristic
        # rom_deg is measured on the SAME signal we gate on, so it stays meaningful
        # when jointAngle drifts (accelFlex gate). For jointAngle gate this is
        # identical to peak-base above.
        gate_series = [self._gate_value(r) for _, r in rows]
        rom = max(gate_series) - min(gate_series)
        if rom < MIN_REP_ROM:
            return None                    # not a real rep — just noise/shuffle
        self.rep_number += 1
        return {
            "rep_number": self.rep_number,
            "start_row": idxs[0],
            "end_row": idxs[-1],
            "n_samples": len(rows),
            "start_t_ms": int(t[0]),
            "end_t_ms": int(t[-1]),
            "rest_baseline_jointAngle": round(base, 2),
            "peak_jointAngle": round(peak, 2),
            "rom_deg": round(rom, 2),
            "peak_emg": int(max(emg)),
            "mean_offAxis": round(sum(off) / len(off), 2),
            "human_label": "",
        }

    def finish(self):
        """Call at end of stream/file to flush a rep still in progress."""
        if self._state == "ACTIVE":
            rep = self._close_rep()
            self._state = "REST"
            return rep
        return None


def _percentile(vals, p):
    if not vals:
        return 0.0
    s = sorted(vals)
    k = (len(s) - 1) * p / 100.0
    f = int(k)
    c = min(f + 1, len(s) - 1)
    return s[f] + (s[c] - s[f]) * (k - f)


# ---------------------------------------------------------------------------
# Raw-file loading (robust to inconsistent headers) + batch segmentation
# ---------------------------------------------------------------------------
def load_raw(path):
    """Yield sample dicts from a raw .txt, skipping name/comment/blank lines."""
    rows = []
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for ln in fh:
            s = ln.strip()
            if not s:
                continue
            first = s.split(",")[0]
            try:
                float(first)
            except ValueError:
                continue
            rows.append(s)
    reader = csv.reader(io.StringIO("\n".join(rows)))
    for parts in reader:
        if len(parts) < len(RAW_COLS):
            continue
        vals = {}
        ok = True
        for name, v in zip(RAW_COLS, parts):
            try:
                vals[name] = float(v)
            except ValueError:
                ok = False
                break
        if ok:
            yield vals


def segment_file(path):
    """Batch-segment a raw .txt into a list of rep dicts (same logic as streaming)."""
    seg = RepSegmenter()
    reps = []
    for s in load_raw(path):
        r = seg.feed(s)
        if r:
            reps.append(r)
    last = seg.finish()
    if last:
        reps.append(last)
    return reps


def write_reps_csv(reps, out_path):
    with open(out_path, "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=OUT_COLS)
        w.writeheader()
        for r in reps:
            w.writerow(r)


def main(argv=None):
    ap = argparse.ArgumentParser(description="LiftRight rep segmenter")
    ap.add_argument("raw", help="raw session .txt")
    ap.add_argument("--out", help="write _reps.csv here")
    args = ap.parse_args(argv)

    reps = segment_file(args.raw)
    print(f"{os.path.basename(args.raw)}: {len(reps)} reps")
    if reps:
        roms = [r["rom_deg"] for r in reps]
        print(f"  rom_deg: min={min(roms):.1f}  max={max(roms):.1f}")
    if args.out:
        write_reps_csv(reps, args.out)
        print(f"  written -> {args.out}")


if __name__ == "__main__":
    main()
