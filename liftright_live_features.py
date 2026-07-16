"""
liftright_live_features.py
==================================================================
LIVE (streaming) tier-2 feature extraction for LiftRight.

The tier-2 Random Forests (bicep elbowdrift, tricep snapback) are trained on a
16-column feature set produced OFFLINE by liftright_segmenter.segment_file()
(scipy.find_peaks over a whole recording). That segmenter cannot run live. The
streaming segmenter that CAN run live is build_reps.RepSegmenter, but it only
emits the tier-1 subset (rom_deg, peak_emg, mean_offAxis).

This module bridges the two: it wraps build_reps.RepSegmenter WITHOUT touching
its (validated) rep-boundary detection, and at the moment a rep closes it
computes the tier-2 features from the rep's raw sample buffer, porting the
formulas VERBATIM from liftright_segmenter.segment_file()'s per-rep block. The
same buffer the boundary detector already accumulated (_buf: every RAW_COLS
sample of the rep) is all that's needed -- no find_peaks, no whole-file view.

WHY THE FORMULAS ARE COPIED, NOT REIMAGINED
-------------------------------------------
A live feature that is computed even slightly differently from the training
feature silently shifts every rep off the model's training distribution -- the
model then "works, but is a bit wrong sometimes", the worst failure mode. So
the velocity/tempo/gyro math below is a line-for-line port of segment_file(),
including its ROUNDING (rom 2dp, tempo 3dp, velocity 1dp, gyro 2dp, times to
int). The training CSV holds those rounded numbers, so the model learned on
them; the golden vectors carry those rounded numbers; live extraction must
round the same way or the numbers stop being the numbers.

DEPLOYABLE FEATURE SUBSET (12, not 16)
--------------------------------------
offAxis (mean/peak/range) is never transmitted over BLE and limb_is_left has
no reliable runtime source, so the shipping models are retrained without them
(see liftright_train_loso.DEPLOY_FEATURES). This extractor therefore emits the
12 live-computable features only. The gate/rom for the exercises that HAVE a
tier-2 model (bicep, tricep) is jointAngle, so velocity/tempo -- which
segment_file always measures on jointAngle -- match by construction.

USAGE
-----
    from liftright_live_features import FeatureSegmenter
    seg = FeatureSegmenter()               # jointAngle gate (bicep/tricep/squat)
    for sample in stream:                  # sample = dict over RAW_COLS
        rep = seg.feed(sample)
        if rep:
            print(rep["rep_number"], rep["tier2_features"])
    tail = seg.finish()
"""

from collections import deque

import numpy as np

from build_reps import RepSegmenter

# Rolling raw-sample history kept so a closed rep's feature window can be
# reconstructed trough-to-trough. Must comfortably span one full rep plus the
# rest on either side; 500 samples = 10 s at 50 Hz is ample.
HISTORY_LEN = 500


# The 12 live-computable features. ORDER HERE IS NOT THE CONTRACT -- each
# model JSON carries its own "features" array and the consumer must order the
# values by that. This list only documents which features this module emits.
TIER2_FEATURE_NAMES = [
    "rom_deg",
    "concentric_ms", "eccentric_ms", "tempo_ratio",
    "peak_vel_up", "peak_vel_down", "vel_asymmetry",
    "imu1_gyro_rms", "imu1_gyro_peak", "imu2_gyro_rms", "imu2_gyro_peak",
    "duration_ms",
]


def _gyro_mag(rows, prefix):
    """Per-sample gyro magnitude sqrt(gx^2+gy^2+gz^2) for IMU 'g1'/'g2' over a
    rep's raw rows, or None if the channels are absent (mirrors
    liftright_segmenter._gyro_mag but over a row list rather than a DataFrame)."""
    cols = [f"{prefix}{ax}" for ax in ("x", "y", "z")]
    if not all(c in rows[0] for c in cols):
        return None
    g = np.array([[r[c] for c in cols] for r in rows], dtype=float)
    return np.sqrt((g ** 2).sum(axis=1))


def compute_tier2_features(rows):
    """Compute the 12 tier-2 features from ONE completed rep's raw sample rows.

    `rows` is the list of RAW_COLS sample dicts the streaming segmenter
    accumulated for the rep (RepSegmenter._buf's sample dicts). This is a
    verbatim port of liftright_segmenter.segment_file()'s per-rep feature block,
    with the rep window taken as the whole buffer and the "peak" taken as the
    sample of maximum jointAngle within it (segment_file uses the find_peaks
    peak; for a single rep buffer that is its jointAngle argmax).

    Returns a dict keyed by TIER2_FEATURE_NAMES. Values are rounded EXACTLY as
    segment_file rounds them (the model was trained on those rounded numbers).
    """
    ja = np.array([r["jointAngle"] for r in rows], dtype=float)
    t = np.array([r["t_ms"] for r in rows], dtype=float)
    n = len(rows)

    # Peak = jointAngle argmax within the buffer (segment_file's `ip`, but
    # local to this rep window). i0/i1 are the window ends (whole buffer).
    ip = int(np.argmax(ja))
    i0, i1 = 0, n - 1

    ja_seg = ja[i0:i1 + 1]
    t_seg = t[i0:i1 + 1]
    rest_val = float(np.min(ja[i0:ip + 1]))     # min on APPROACH to peak
    peak_val = float(ja[ip])

    # --- tempo / velocity (per-sample), segment_file lines 276-285 ---
    dt = np.diff(t_seg) / 1000.0
    dt[dt == 0] = np.nan
    vel = np.diff(ja_seg) / dt                   # deg/s
    rel_peak = ip - i0
    con_ms = float(t[ip] - t[i0])                # rest -> peak
    ecc_ms = float(t[i1] - t[ip])                # peak -> end
    vel_up = float(np.nanmax(vel[:rel_peak])) if rel_peak > 0 else np.nan
    vel_dn = float(-np.nanmin(vel[rel_peak:])) if rel_peak < len(vel) else np.nan
    tempo_ratio = (ecc_ms / con_ms) if con_ms > 0 else np.nan
    vel_asym = (vel_dn / vel_up) if (vel_up and vel_up > 0) else np.nan

    # --- segment rotation (elbow drift / snapback live here) ---
    def rms(x):
        return float(np.sqrt(np.nanmean(x ** 2))) if x is not None and len(x) else np.nan

    def pk(x):
        return float(np.nanmax(x)) if x is not None and len(x) else np.nan

    g1s = _gyro_mag(rows, "g1")
    g2s = _gyro_mag(rows, "g2")

    def _r(v, nd):
        # round-or-NaN, matching segment_file's `round(x, n) if x == x else nan`
        return round(v, nd) if v == v else np.nan

    return {
        "rom_deg": _r(peak_val - rest_val, 2),
        "concentric_ms": int(con_ms),
        "eccentric_ms": int(ecc_ms),
        "tempo_ratio": _r(tempo_ratio, 3),
        "peak_vel_up": _r(vel_up, 1),
        "peak_vel_down": _r(vel_dn, 1),
        "vel_asymmetry": _r(vel_asym, 3),
        "imu1_gyro_rms": _r(rms(g1s), 2),
        "imu1_gyro_peak": _r(pk(g1s), 2),
        "imu2_gyro_rms": _r(rms(g2s), 2),
        "imu2_gyro_peak": _r(pk(g2s), 2),
        "duration_ms": int(t[i1] - t[i0]),
    }


class FeatureSegmenter(RepSegmenter):
    """RepSegmenter that also attaches tier-2 features to every completed rep.

    Boundary DETECTION (state machine, hysteresis, gating, rep counting) is
    inherited UNCHANGED. Only the feature WINDOW is extended: the base
    segmenter's active buffer spans just the ~ON->OFF middle of a rep, but the
    tier-2 models were trained on liftright_segmenter's find_peaks windows,
    which span trough-to-trough. Feeding the narrower window would shift every
    extent-based feature (rom_deg, concentric_ms, tempo_ratio, gyro RMS, ...)
    off the training distribution.

    So we keep a rolling raw-sample history and, when a rep closes, reconstruct
    the trough-to-trough window:
        start = jointAngle argmin from the previous rep's window end up to this
                rep's peak      (recovers the full rise from rest, which the
                                 ON threshold clipped off)
        peak  = jointAngle argmax within the rep
        end   = jointAngle argmin from the peak to the base buffer's last sample
                (the settle tail the segmenter already captured past OFF)
    then compute features over that window. This mirrors segment_file's
    trough-to-trough boundaries for a re-anchoring movement without any extra
    look-ahead latency beyond the segmenter's existing rest-confirmation delay.

    THE DART PORT MUST MIRROR THIS RECONSTRUCTION EXACTLY -- same history, same
    argmin/argmax bounds, same prev-window-end tracking -- or live features
    diverge from this reference.
    """

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        # (global_idx, sample_dict) for the most recent HISTORY_LEN samples.
        self._history = deque(maxlen=HISTORY_LEN)
        # Global index where the previous emitted rep's window ended, so a new
        # rep's start-trough search can't reach back into the previous rep.
        self._prev_window_end = -1

    def feed(self, s):
        rep = super().feed(s)               # increments self.i; may close a rep
        self._history.append((self.i, s))
        if rep is not None:
            rep["tier2_features"] = self._reconstruct_features(rep)
        return rep

    def finish(self):
        rep = super().finish()
        if rep is not None:
            rep["tier2_features"] = self._reconstruct_features(rep)
        return rep

    def _reconstruct_features(self, rep):
        idx = [i for i, _ in self._history]
        ja = [r["jointAngle"] for _, r in self._history]
        start_row, end_row = rep["start_row"], rep["end_row"]

        # positions (into the history deque) of this rep's captured span
        active = [p for p, gi in enumerate(idx) if start_row <= gi <= end_row]
        if not active:                      # rep older than the history window
            return compute_tier2_features([r for _, r in self._history])
        a0, a1 = active[0], active[-1]

        # peak = jointAngle argmax over the rep's active span
        peak_pos = a0 + int(np.argmax(ja[a0:a1 + 1]))

        # start-trough: argmin from previous window end (exclusive) up to peak
        lo = 0
        for p, gi in enumerate(idx):
            if gi > self._prev_window_end:
                lo = p
                break
        start_pos = lo + int(np.argmin(ja[lo:peak_pos + 1]))

        # end-trough: argmin from peak to the base buffer's last captured sample
        end_pos = peak_pos + int(np.argmin(ja[peak_pos:a1 + 1]))

        self._prev_window_end = idx[end_pos]
        window_rows = [r for _, r in list(self._history)[start_pos:end_pos + 1]]
        return compute_tier2_features(window_rows)
