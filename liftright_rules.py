#!/usr/bin/env python3
"""
LiftRight — Stage 1 offline rule-based form-detection engine
============================================================

Reads a rep-segmented session CSV, applies per-exercise threshold rules to each
rep, and returns every rep flagged good/bad with the specific error(s) and the
mapped corrective feedback message. Also ships a validation mode that runs the
rules against the full labeled dataset and prints the confusion matrix
(good reps passed vs bad reps caught) per error — the evidence table for the paper.

The canonical trigger is `rom_deg` (per-rep range of motion): it is invariant to
sensor reference-frame offset and baseline drift, unlike absolute joint angles.

USAGE
-----
  # Flag a single session (auto-detects exercise from filename, or pass --exercise)
  python liftright_rules.py path/to/session_reps.csv --exercise squat

  # Run the full validation table across the labeled dataset
  python liftright_rules.py --validate --data-root .

  # Choose sensitivity: loose (default, few false alarms) or balanced
  python liftright_rules.py session.csv --exercise rdl --sensitivity balanced

DESIGN NOTES
------------
* Thresholds were derived from the good-form reference distribution (per-exercise
  p10/p90 for 'loose', good/bad median-midpoint for 'balanced').
* `rom_deg` is measured on whichever signal the segmenter gates on. That is
  jointAngle for squat/bicep/tricep, but accelFlex for the RDL (its jointAngle
  drifts during the hinge). So the RDL thresholds live on a DIFFERENT scale than
  the other exercises' — don't compare the numbers across exercises.
  The RDL pair is provisional: validated on one lifter's live labeled sets
  (25 good / 10 bad), not on the 1054-rep reference dataset.
* 'loose' is the demo default: false alarms on a live haptic buzz erode trust more
  than a missed rep, so the thresholds sit at the edge of the good distribution.
* squat `knees_past_toes` is INCLUDED but flagged low_confidence=True: it does not
  separate on rom_deg (good deep squats reach higher ROM than the bad examples),
  so its rule fires rarely and should be treated as unvalidated pending a
  raw-signal (sagittal shank translation) feature. See README / validation output.
* bicep `incomplete_curl` vs `incomplete_extension` share the same low-ROM signature.
  The combined "incomplete ROM" detection is validated; the curl-vs-extension split
  is a per-session heuristic (peak-deficit vs baseline-excess relative to the
  session reference) and is marked heuristic=True.
"""

import argparse
import glob
import os
import sys
import pandas as pd


# ----------------------------------------------------------------------------
# Threshold configuration.  direction 'low'  -> flag when rom_deg <  value
#                           direction 'high' -> flag when rom_deg >  value
# ----------------------------------------------------------------------------
THRESHOLDS = {
    "squat": {
        "shallow_depth":   {"direction": "low",  "loose": 38.3, "balanced": 50.6},
        "knees_past_toes": {"direction": "high", "loose": 96.9, "balanced": 90.0,
                            "low_confidence": True},
    },
    "rdl": {
        # NOTE: accelFlex-scale ROM, not jointAngle — the RDL gates on accelFlex because
        # its fused jointAngle drifts away during the hinge (see build_reps.RepSegmenter).
        # The old 42.1/41.6 pair was jointAngle-scale and false-alarmed on good reps.
        # Recalibrated from live labeled sets: 25 good reps (max 42.2) vs 10 deliberate
        # excessive-knee-bend reps (min 63.0) — a clean ~21 deg gap. Both presets sit
        # inside that gap (100% catch, 100% pass on that data).
        "excessive_knee_bend": {"direction": "high", "loose": 55.0, "balanced": 52.2},
    },
    "bicep": {
        "incomplete_curl":      {"direction": "low", "loose": 102.8, "balanced": 105.1,
                                 "heuristic": True},
        "incomplete_extension": {"direction": "low", "loose": 102.8, "balanced": 100.0,
                                 "heuristic": True},
    },
    "tricep": {
        "incomplete_extension": {"direction": "low", "loose": 107.3, "balanced": 103.9},
    },
}

# Corrective feedback strings surfaced to the athlete (drives the color cue / TTS;
# the boolean good/bad drives the haptic buzz).
FEEDBACK = {
    "shallow_depth":              "Squat deeper — hit full depth before standing up.",
    "knees_past_toes":            "Keep your knees behind your toes — sit back into the hips.",
    "excessive_knee_bend":        "Too much knee bend — hinge at the hips, keep the shins vertical.",
    ("bicep", "incomplete_curl"):      "Curl all the way up — full contraction at the top.",
    ("bicep", "incomplete_extension"): "Lower all the way — fully extend the arm at the bottom.",
    ("tricep", "incomplete_extension"):"Extend fully — lock out at the bottom of the pushdown.",
}

GOOD_MESSAGE = "Good rep."


def feedback_for(exercise, error):
    """Resolve the feedback string for an (exercise, error) pair."""
    return FEEDBACK.get((exercise, error)) or FEEDBACK.get(error, f"Check form: {error}")


# ----------------------------------------------------------------------------
# Per-session reference
# ----------------------------------------------------------------------------
def compute_session_reference(reps):
    """
    Summarize a session's own reps so rules can adapt to the individual.

    Returns a dict with the session's ROM/peak/baseline central tendency and the
    session's best (max) ROM, used by the bicep curl-vs-extension heuristic and
    available for relative-mode thresholds.
    """
    ref = {
        "n_reps": len(reps),
        "rom_median": float(reps["rom_deg"].median()),
        "rom_max": float(reps["rom_deg"].max()),
        "rom_min": float(reps["rom_deg"].min()),
    }
    if "peak_jointAngle" in reps.columns:
        ref["peak_median"] = float(reps["peak_jointAngle"].median())
        ref["peak_best"] = float(reps["peak_jointAngle"].max())
    if "rest_baseline_jointAngle" in reps.columns:
        ref["base_median"] = float(reps["rest_baseline_jointAngle"].median())
    return ref


# ----------------------------------------------------------------------------
# Core rule evaluation
# ----------------------------------------------------------------------------
def evaluate_rep(rep, exercise, sensitivity="loose", reference=None):
    """
    Apply the exercise's rules to a single rep row.

    Parameters
    ----------
    rep : pandas Series (or dict-like) with at least 'rom_deg'.
    exercise : one of THRESHOLDS keys.
    sensitivity : 'loose' or 'balanced'.
    reference : optional session-reference dict (for the bicep heuristic).

    Returns
    -------
    dict: {verdict: 'good'|'bad', errors: [...], messages: [...], flags: {err_x: 0/1}}
    """
    rom = float(rep["rom_deg"])
    rules = THRESHOLDS.get(exercise, {})
    errors, messages, flags = [], [], {}

    for error, cfg in rules.items():
        T = cfg[sensitivity]
        fired = (rom < T) if cfg["direction"] == "low" else (rom > T)
        flags[f"err_{error}"] = int(fired)
        if fired:
            errors.append(error)
            messages.append(feedback_for(exercise, error))

    # bicep: if incomplete fired, use session reference to guess curl vs extension.
    if exercise == "bicep" and reference and ("peak_jointAngle" in rep) and \
       (flags.get("err_incomplete_curl") or flags.get("err_incomplete_extension")):
        _refine_bicep(rep, reference, flags, errors, messages)

    verdict = "bad" if errors else "good"
    if not errors:
        messages = [GOOD_MESSAGE]
    return {"verdict": verdict, "errors": errors, "messages": messages, "flags": flags}


def _refine_bicep(rep, reference, flags, errors, messages):
    """
    Heuristic curl-vs-extension attribution within a session.
    Curl deficit  -> this rep's peak falls well short of the session's best peak.
    Extension deficit -> this rep's baseline sits well above the session's median baseline.
    Only reshuffles which of the two low-ROM labels applies; does not change the
    good/bad verdict. Marked heuristic (unvalidated cross-session).
    """
    peak = float(rep["peak_jointAngle"])
    base = float(rep.get("rest_baseline_jointAngle", reference.get("base_median", 0)))
    peak_gap = reference.get("peak_best", peak) - peak          # large -> short of top
    base_gap = base - reference.get("base_median", base)        # large -> didn't return down
    # decide dominant deficit
    curl = peak_gap >= base_gap
    for e in ("incomplete_curl", "incomplete_extension"):
        flags[f"err_{e}"] = int((e == "incomplete_curl") == curl)
    errors[:] = [e for e in ("incomplete_curl", "incomplete_extension")
                 if flags[f"err_{e}"]]
    messages[:] = [feedback_for("bicep", e) for e in errors]


def evaluate_session(reps, exercise, sensitivity="loose"):
    """Annotate every rep in a session. Returns a copy of the df with verdict/error/message columns."""
    reps = reps.copy().reset_index(drop=True)
    reference = compute_session_reference(reps)
    verdicts, errs, msgs = [], [], []
    flag_cols = {}
    for _, rep in reps.iterrows():
        res = evaluate_rep(rep, exercise, sensitivity, reference)
        verdicts.append(res["verdict"])
        errs.append(";".join(res["errors"]) if res["errors"] else "")
        msgs.append(" ".join(res["messages"]))
        for k, v in res["flags"].items():
            flag_cols.setdefault(k, []).append(v)
    reps["verdict"] = verdicts
    reps["errors_fired"] = errs
    reps["feedback"] = msgs
    for k, v in flag_cols.items():
        reps[f"pred_{k}"] = v
    return reps


# ----------------------------------------------------------------------------
# Validation: confusion matrix per error across the labeled dataset
# ----------------------------------------------------------------------------
def _load_labeled(data_root):
    """Load every good+bad reference/bad-form file into one labeled frame."""
    srcs = [
        ("squats_reference", "squat", "good"), ("bad_form/squat", "squat", "bad"),
        ("rdl_reference", "rdl", "good"),      ("bad_form/rdl", "rdl", "bad"),
        ("bicep_reference", "bicep", "good"),  ("bad_form/bicep", "bicep", "bad"),
        ("tricep_reference", "tricep", "good"),("bad_form/tricep", "tricep", "bad"),
    ]
    frames = []
    for folder, ex, form in srcs:
        for f in sorted(glob.glob(os.path.join(data_root, folder, "*.csv"))):
            df = pd.read_csv(f)
            df["exercise"] = ex
            df["form"] = form
            frames.append(df)
    if not frames:
        raise SystemExit(f"No labeled data found under {data_root} "
                         f"(expected squats_reference/, bad_form/, ...).")
    return pd.concat(frames, ignore_index=True)


def validate(data_root=".", sensitivity="loose"):
    """Print and return the per-error confusion matrix over the labeled dataset."""
    data = _load_labeled(data_root)
    results = []
    for exercise, rules in THRESHOLDS.items():
        for error, cfg in rules.items():
            ex_rows = data[data["exercise"] == exercise]
            true_col = f"err_{error}"
            if true_col not in ex_rows.columns:
                continue
            truth = ex_rows[true_col].fillna(0).astype(int)
            T = cfg[sensitivity]
            pred = (ex_rows["rom_deg"] < T) if cfg["direction"] == "low" \
                else (ex_rows["rom_deg"] > T)
            pred = pred.astype(int)
            tp = int(((pred == 1) & (truth == 1)).sum())
            fp = int(((pred == 1) & (truth == 0)).sum())
            tn = int(((pred == 0) & (truth == 0)).sum())
            fn = int(((pred == 0) & (truth == 1)).sum())
            recall = tp / (tp + fn) if (tp + fn) else 0.0       # bad reps caught
            spec = tn / (tn + fp) if (tn + fp) else 0.0         # good reps passed
            prec = tp / (tp + fp) if (tp + fp) else 0.0
            f1 = (2 * prec * recall / (prec + recall)) if (prec + recall) else 0.0
            results.append(dict(exercise=exercise, error=error, direction=cfg["direction"],
                                threshold=T, TP=tp, FP=fp, TN=tn, FN=fn,
                                recall=recall, specificity=spec, precision=prec, f1=f1,
                                note=("LOW-CONFIDENCE: does not separate on ROM"
                                      if cfg.get("low_confidence") else
                                      "heuristic curl/ext split" if cfg.get("heuristic") else "")))
    res = pd.DataFrame(results)

    print(f"\nLiftRight rule-engine validation  (sensitivity = {sensitivity})")
    print("=" * 100)
    print(f"{'exercise':7} {'error':22} {'dir':4} {'T':>6} "
          f"{'catch':>7} {'pass':>7} {'prec':>7} {'F1':>6}   note")
    print("-" * 100)
    for _, r in res.iterrows():
        print(f"{r.exercise:7} {r.error:22} {r.direction:4} {r.threshold:6.1f} "
              f"{r.recall:6.1%} {r.specificity:6.1%} {r.precision:6.1%} {r.f1:5.2f}   {r.note}")
    print("-" * 100)
    print("catch = recall (bad reps correctly flagged) | pass = specificity (good reps left alone)")
    return res


# ----------------------------------------------------------------------------
# CLI
# ----------------------------------------------------------------------------
def _guess_exercise(path):
    n = os.path.basename(path).lower()
    if n.startswith("q") or "squat" in n:  return "squat"
    if n.startswith("r") or "rdl" in n or "deadlift" in n: return "rdl"
    if "tricep" in n or n.startswith("t"): return "tricep"
    if "bicep" in n or n.startswith("b"):  return "bicep"
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(description="LiftRight offline rule-based form detector")
    ap.add_argument("session", nargs="?", help="rep-segmented session CSV to evaluate")
    ap.add_argument("--exercise", choices=list(THRESHOLDS), help="override exercise")
    ap.add_argument("--sensitivity", choices=["loose", "balanced"], default="loose")
    ap.add_argument("--validate", action="store_true", help="run the labeled-dataset validation table")
    ap.add_argument("--data-root", default=".", help="root containing *_reference/ and bad_form/")
    ap.add_argument("--out", help="write annotated session CSV here")
    args = ap.parse_args(argv)

    if args.validate:
        validate(args.data_root, args.sensitivity)
        return

    if not args.session:
        ap.error("provide a session CSV, or use --validate")

    exercise = args.exercise or _guess_exercise(args.session)
    if exercise not in THRESHOLDS:
        ap.error(f"could not determine exercise for {args.session}; pass --exercise")

    reps = pd.read_csv(args.session)
    annotated = evaluate_session(reps, exercise, args.sensitivity)

    n_bad = (annotated["verdict"] == "bad").sum()
    print(f"\n{os.path.basename(args.session)}  [{exercise}, {args.sensitivity}]  "
          f"{len(annotated)} reps -> {n_bad} flagged\n")
    for _, r in annotated.iterrows():
        tag = "BAD " if r["verdict"] == "bad" else "good"
        detail = f" — {r['feedback']}" if r["verdict"] == "bad" else ""
        print(f"  rep {int(r['rep_number']):>2}: {tag} rom={r['rom_deg']:6.1f}{detail}")

    if args.out:
        annotated.to_csv(args.out, index=False)
        print(f"\nannotated session written to {args.out}")


if __name__ == "__main__":
    main()
