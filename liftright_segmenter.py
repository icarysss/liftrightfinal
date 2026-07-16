"""
liftright_segmenter.py
==================================================================
Rep segmentation + per-rep feature extraction for LiftRight.

Importable (used by liftright_recorder.py) and runnable standalone:

    python liftright_segmenter.py raw_session.csv --exercise squat
    python liftright_segmenter.py raw.csv --exercise bicep --form good --expected 10

Produces <name>_reps.csv, one row per rep, with:

  IDENTITY   rep_number, exercise, form_label, participant
  TIMING     start_row, end_row, n_samples, start_t_ms, end_t_ms, duration_ms
  ROM (tier-1 rule features)
             rest_baseline_jointAngle, peak_jointAngle, rom_deg
  OFF-AXIS   mean_offAxis, peak_offAxis, offAxis_range
  TEMPO/CONTROL (tier-2 ML features, from the per-sample signal)
             concentric_ms, eccentric_ms, tempo_ratio,
             peak_vel_up, peak_vel_down, vel_asymmetry
  SEGMENT ROTATION (tier-2 ML features, e.g. elbow drift/swing)
             imu1_gyro_rms, imu1_gyro_peak, imu2_gyro_rms, imu2_gyro_peak
  peak_emg   (kept for completeness; 0 on IMU-only rigs)

The ROM block is what the tier-1 rule system uses and is unchanged. Everything
below it is new and exists for the tier-2 errors you're handing to ML
(bicep elbow drift, tricep snap-back, squat fast-descent). Those live in the
velocity and segment-rotation numbers, which is why we now read the per-sample
gyro channels instead of only the summary.

Method (unchanged core): detect peaks/troughs on jointAngle with find_peaks,
bound each rep by troughs, peak = max angle, rest = min on approach to peak,
rom_deg = peak - rest. Segments with no peak (recording-edge fragments) are
dropped. Non-data lines (calibration echoes, 'mBias1=...' diagnostics) are
filtered out.
"""

import argparse
import io
import re
import sys
from pathlib import Path

import pandas as pd
import numpy as np
from scipy.signal import find_peaks


# Lower prominence = more sensitive (catches small bad reps). squat/rdl kept
# sensitive because shallow/short bad reps are exactly what must not be merged.
EXERCISE_SETTINGS = {
    "bicep":  {"prominence": 15, "distance": 20},
    "tricep": {"prominence": 15, "distance": 20},
    "squat":  {"prominence": 10, "distance": 20},
    "rdl":    {"prominence": 10, "distance": 20},
}
DEFAULT_SETTING = {"prominence": 15, "distance": 20}

_DATA_ROW = re.compile(r"^\s*\d+\s*,")

# known form labels we may find embedded in a filename (for auto-labeling)
_KNOWN_FORMS = [
    "good", "shallow", "kneespasttoes", "valgus", "excessivekneebend",
    "incompletecurl", "incompleteextension", "elbowdrift", "swing",
    "snapback", "fastdescent", "bounce", "flare", "bad",
]


# ---------------------------------------------------------------------------
def _load_raw(path: str) -> pd.DataFrame:
    """Read a raw stream CSV robustly, skipping interleaved non-data lines."""
    with open(path, "r", errors="ignore") as f:
        lines = f.readlines()

    header = None
    for ln in lines:
        if "jointAngle" in ln:
            header = ln.strip().lstrip("# ").replace("CSV ON", "").strip()
            break
    if header is None:
        raise ValueError(f"{path}: could not find a header row with 'jointAngle'.")
    cols = [c.strip() for c in header.split(",")]
    ncol = len(cols)

    good, skipped = [], 0
    for ln in lines:
        s = ln.strip()
        if not s or "jointAngle" in s:
            continue
        if not _DATA_ROW.match(s) or s.count(",") != ncol - 1:
            skipped += 1
            continue
        good.append(s)
    if not good:
        raise ValueError(f"{path}: no valid data rows found after filtering.")

    df = pd.read_csv(io.StringIO("\n".join(good)), header=None, names=cols)
    df = df.rename(columns={df.columns[0]: "t_ms"})
    for needed in ("t_ms", "jointAngle"):
        if needed not in df.columns:
            raise ValueError(f"{path}: missing '{needed}'. Columns: {list(df.columns)}")
    for c in df.columns:
        df[c] = pd.to_numeric(df[c], errors="coerce")
    before = len(df)
    df = df.dropna(subset=["t_ms", "jointAngle"]).reset_index(drop=True)
    if skipped or before - len(df):
        print(f"   (skipped {skipped} non-data line(s), {before - len(df)} malformed row(s))")
    return df


def read_expected(path: str):
    """Read '# expected_reps=N' if the recorder wrote it into the raw file.
    Makes a session self-describing: re-segmentation later needs no manual input."""
    try:
        with open(path, "r", errors="ignore") as f:
            for _ in range(5):
                ln = f.readline()
                if not ln:
                    break
                m = re.search(r"expected_reps\s*=\s*(\d+)", ln)
                if m:
                    return int(m.group(1))
    except Exception:
        pass
    return None


def _infer_form(path: str):
    stem = Path(path).stem.lower()
    for f in _KNOWN_FORMS:
        if f in stem:
            return f
    return None


def _gyro_mag(df, prefix):
    """Per-sample gyro magnitude for IMU 'g1' or 'g2', or None if absent."""
    cols = [f"{prefix}{ax}" for ax in ("x", "y", "z")]
    if not all(c in df.columns for c in cols):
        return None
    g = df[cols].values.astype(float)
    return np.sqrt((g ** 2).sum(axis=1))


# A dropped peak taller than this fraction of the kept peaks' median prominence
# is treated as a genuine rep, not a signal artifact.
_REAL_REP_FRAC = 0.5


def _detect_peaks(ja, distance, base_prom, expected=None):
    """Find rep-top peaks. Returns (peaks, prominence_used, status, message).

    status: True  = count matches `expected`
            False = count does NOT match (caller should warn)
            None  = no `expected` given

    The operator-entered `expected` guides sensitivity, but NEVER at the cost of
    silently deleting real reps. Three cases:

      natural == expected   -> done.

      natural  > expected   -> either signal artifacts (e.g. elbow drift's
        wandering baseline creating small extra bumps) or the participant simply
        did more reps than stated. We raise prominence until the count matches,
        then inspect what got dropped: if every dropped peak is small relative to
        the kept ones, they were artifacts and the forced result stands. If any
        dropped peak is comparable in size to the kept ones, it is a real rep --
        we KEEP ALL the natural peaks and report a mismatch instead of destroying
        data. (Real reps get dropped from anywhere in the set, not the end, so
        silent truncation would corrupt the middle of a session.)

      natural  < expected   -> reps may have merged (common when a bad rep is
        tiny). We lower prominence to try to recover them.
    """
    nat, props = find_peaks(ja, prominence=base_prom, distance=distance)
    nat_prom = props["prominences"]
    if expected is None:
        return nat, base_prom, None, ""
    if len(nat) == expected:
        return nat, base_prom, True, ""

    # ---- fewer peaks than expected: try to recover merged reps -------------
    if len(nat) < expected:
        best = (abs(len(nat) - expected), base_prom, nat)
        for prom in range(base_prom - 1, 2, -1):
            pk, _ = find_peaks(ja, prominence=prom, distance=distance)
            if len(pk) == expected:
                return (pk, prom, True,
                        f"recovered {expected - len(nat)} merged rep(s) at higher "
                        f"sensitivity (prominence {prom})")
            err = abs(len(pk) - expected)
            if err < best[0]:
                best = (err, prom, pk)
        return (best[2], best[1], False,
                f"could not resolve {expected} distinct reps (best {len(best[2])}). "
                f"Reps may have merged in the signal — hand-check this file.")

    # ---- more peaks than expected: artifacts, or genuine extra reps? -------
    forced = fprom = None
    for prom in range(base_prom + 1, 500):
        pk, _ = find_peaks(ja, prominence=prom, distance=distance)
        if len(pk) == expected:
            forced, fprom = pk, prom
            break
        if len(pk) < expected:
            break
    if forced is None:
        return (nat, base_prom, False,
                f"detected {len(nat)} reps but you entered {expected}; could not "
                f"reconcile. Keeping all {len(nat)} — hand-check this file.")

    dropped_mask = ~np.isin(nat, forced)
    dropped, kept = nat_prom[dropped_mask], nat_prom[~dropped_mask]
    if len(dropped) and dropped.max() > _REAL_REP_FRAC * np.median(kept):
        return (nat, base_prom, False,
                f"detected {len(nat)} full-size reps but you entered {expected}. "
                f"The {len(dropped)} extra peak(s) look like GENUINE reps, not "
                f"artifacts — keeping all {len(nat)}. Check the rep count you "
                f"entered (or whether the participant did extra reps).")
    return (forced, fprom, True,
            f"filtered {len(dropped)} low-prominence artifact(s) to match "
            f"{expected} reps (prominence {fprom})")


def _peak_driven_bounds(ja, peaks, n):
    """Boundaries = the lowest point between consecutive peaks. Robust to a
    wandering rest baseline (doesn't assume troughs sit near a fixed value)."""
    bounds = [0]
    for i in range(len(peaks) - 1):
        a, b = peaks[i], peaks[i + 1]
        bounds.append(a + int(np.argmin(ja[a:b + 1])))
    bounds.append(n - 1)
    return [(bounds[i], bounds[i + 1]) for i in range(len(bounds) - 1)]


# ---------------------------------------------------------------------------
def segment_file(path: str, exercise: str, form: str = None,
                 participant: str = None, expected: int = None,
                 save: bool = True) -> pd.DataFrame:
    """Segment one raw session into reps with full feature set.

    `expected` (the operator-entered rep count) drives adaptive sensitivity;
    pass it whenever you know how many reps were performed."""
    setting = EXERCISE_SETTINGS.get(exercise, DEFAULT_SETTING)
    df = _load_raw(path)
    form = form or _infer_form(path)
    if expected is None:
        expected = read_expected(path)   # recorder-persisted count, if present

    ja = df["jointAngle"].values.astype(float)
    t = df["t_ms"].values.astype(float)
    n = len(df)
    emg = df["emg"].values.astype(float) if "emg" in df.columns else np.zeros(n)
    off = df["offAxis"].values.astype(float) if "offAxis" in df.columns else np.full(n, np.nan)
    g1 = _gyro_mag(df, "g1")
    g2 = _gyro_mag(df, "g2")

    peaks, prom_used, exact, msg = _detect_peaks(
        ja, setting["distance"], setting["prominence"], expected)
    if len(peaks) == 0:
        raise ValueError(f"{path}: no reps detected. Check the exercise / signal.")
    if msg:
        print(f"   {'!!' if exact is False else '  '} {msg}")

    segments = _peak_driven_bounds(ja, peaks, n)

    rows = []
    for (s, e), ip in zip(segments, peaks):
        i0, i1 = s, e
        ja_seg = ja[i0:i1 + 1]
        t_seg = t[i0:i1 + 1]
        rest_val = float(np.min(ja[i0:ip + 1]))
        peak_val = float(ja[ip])

        # --- tempo / velocity (per-sample) ---
        dt = np.diff(t_seg) / 1000.0
        dt[dt == 0] = np.nan
        vel = np.diff(ja_seg) / dt                     # deg/s
        rel_peak = ip - i0
        con_ms = float(t[ip] - t[i0])                  # rest -> peak
        ecc_ms = float(t[i1] - t[ip])                  # peak -> end
        vel_up = float(np.nanmax(vel[:rel_peak])) if rel_peak > 0 else np.nan
        vel_dn = float(-np.nanmin(vel[rel_peak:])) if rel_peak < len(vel) else np.nan
        tempo_ratio = (ecc_ms / con_ms) if con_ms > 0 else np.nan
        vel_asym = (vel_dn / vel_up) if (vel_up and vel_up > 0) else np.nan

        # --- off-axis spread ---
        off_seg = off[i0:i1 + 1]
        # --- segment rotation (elbow drift / swing lives here) ---
        def rms(x): return float(np.sqrt(np.nanmean(x ** 2))) if x is not None and len(x) else np.nan
        def pk(x):  return float(np.nanmax(x)) if x is not None and len(x) else np.nan
        g1s = g1[i0:i1 + 1] if g1 is not None else None
        g2s = g2[i0:i1 + 1] if g2 is not None else None

        rows.append({
            "start_row": i0, "end_row": i1, "n_samples": i1 - i0 + 1,
            "start_t_ms": int(t[i0]), "end_t_ms": int(t[i1]),
            "duration_ms": int(t[i1] - t[i0]),
            "rest_baseline_jointAngle": round(rest_val, 2),
            "peak_jointAngle": round(peak_val, 2),
            "rom_deg": round(peak_val - rest_val, 2),
            "mean_offAxis": round(float(np.nanmean(off_seg)), 2),
            "peak_offAxis": round(float(np.nanmax(off_seg)), 2),
            "offAxis_range": round(float(np.nanmax(off_seg) - np.nanmin(off_seg)), 2),
            "concentric_ms": int(con_ms), "eccentric_ms": int(ecc_ms),
            "tempo_ratio": round(tempo_ratio, 3) if tempo_ratio == tempo_ratio else np.nan,
            "peak_vel_up": round(vel_up, 1) if vel_up == vel_up else np.nan,
            "peak_vel_down": round(vel_dn, 1) if vel_dn == vel_dn else np.nan,
            "vel_asymmetry": round(vel_asym, 3) if vel_asym == vel_asym else np.nan,
            "imu1_gyro_rms": round(rms(g1s), 2), "imu1_gyro_peak": round(pk(g1s), 2),
            "imu2_gyro_rms": round(rms(g2s), 2), "imu2_gyro_peak": round(pk(g2s), 2),
            "peak_emg": float(np.nanmax(emg[i0:i1 + 1])) if len(emg[i0:i1 + 1]) else np.nan,
        })

    reps = pd.DataFrame(rows)
    reps.insert(0, "rep_number", range(1, len(reps) + 1))
    reps.insert(1, "exercise", exercise)
    reps.insert(2, "form_label", form if form else "")
    reps.insert(3, "participant", participant if participant else "")

    if save:
        out = Path(path).with_name(Path(path).stem + "_reps.csv")
        reps.to_csv(out, index=False)
    return reps


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("session", help="raw session CSV")
    ap.add_argument("--exercise", required=True, choices=list(EXERCISE_SETTINGS))
    ap.add_argument("--form", default=None, help="form label, e.g. good / elbowdrift / snapback")
    ap.add_argument("--participant", default=None)
    ap.add_argument("--expected", type=int, default=None, help="expected rep count; warns on mismatch")
    args = ap.parse_args()

    reps = segment_file(args.session, args.exercise, form=args.form,
                        participant=args.participant, expected=args.expected)
    with pd.option_context("display.max_columns", None, "display.width", 240):
        print(reps.to_string(index=False))
    print(f"\n{len(reps)} reps -> {Path(args.session).stem}_reps.csv")
    if args.expected is not None and len(reps) != args.expected:
        print(f"!! COUNT MISMATCH: expected {args.expected}, got {len(reps)}. Hand-check this file.",
              file=sys.stderr)


if __name__ == "__main__":
    main()
