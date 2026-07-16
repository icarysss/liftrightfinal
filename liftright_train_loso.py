"""
liftright_train_loso.py
==================================================================
Train + evaluate the tier-2 error classifiers with Leave-One-Subject-Out
(LOSO) cross-validation.

    python liftright_train_loso.py --data master_labeled.csv
    python liftright_train_loso.py --data master_labeled.csv --save-models

Three binary Random Forests, one per tier-2 error:
    bicep  : good vs elbowdrift
    tricep : good vs snapback
    squat  : good vs fastdescent

WHY LOSO (and not a random split)
---------------------------------
A random rep-level split puts reps from the SAME person in both train and
test. The model then learns that person's baseline and scores well without
generalizing -- an inflated number that does not survive a new user. LOSO
trains on all-but-one person and tests only on the held-out person, repeated
for every person. It answers the question that actually matters: does this
work on someone the model has never seen?

GROUPING IS BY PERSON, NOT BY FILE OR LIMB
------------------------------------------
Each person contributes left- AND right-limb sessions. Those are not
independent samples -- same body, same technique. Both limbs of a person are
held out together. Grouping by anything finer (file, limb, the typed
'participant' field) leaks the person across the split.

FEATURES
--------
Identity, bookkeeping and label-bearing columns are excluded. Notably dropped:
  source_file              - the filename literally contains the label
  rest/peak_jointAngle     - mounting-dependent absolute angles; rom_deg is the
                             frame-invariant version and is kept instead
  peak_emg                 - hardware is IMU-only; present in only ~72% of reps
  n_samples                - perfectly redundant with duration_ms
Rep 1 of each session is dropped: a recording lead-in artifact inflates its
concentric_ms (~2.4x on bicep). The artifact is class-balanced, so removing it
costs ~6% of rows and introduces no bias.
"""

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import LeaveOneGroupOut
from sklearn.metrics import (accuracy_score, precision_score, recall_score,
                             f1_score, confusion_matrix, roc_auc_score)

# ---------------------------------------------------------------------------
MODELS = [
    ("bicep", "elbowdrift"),
    ("tricep", "snapback"),
    ("squat", "fastdescent"),
]

FEATURES = [
    "rom_deg",
    "mean_offAxis", "peak_offAxis", "offAxis_range",
    "concentric_ms", "eccentric_ms", "tempo_ratio",
    "peak_vel_up", "peak_vel_down", "vel_asymmetry",
    "imu1_gyro_rms", "imu1_gyro_peak", "imu2_gyro_rms", "imu2_gyro_peak",
    "duration_ms", "limb_is_left",
]

# ---------------------------------------------------------------------------
# DEPLOYABLE (on-phone) feature subset
# ---------------------------------------------------------------------------
# The 16-feature study above is the documented, defensible result. But two of
# those features cannot be reproduced at LIVE inference time on the phone, so
# the SHIPPING tier-2 models are retrained on the subset that can:
#
#   * offAxis (mean/peak/range) - the firmware computes offAxisDeg on the Slave
#     from a calibrated hinge axis, but it is NEVER transmitted in the BLE
#     SensorPacket, and the app has no faithful way to reconstruct it
#     (dataset_recorder.dart leaves the column empty for exactly this reason).
#   * limb_is_left - derived at training time from the recording filename. Live,
#     the app always reads the single 'master' unit and the arm-side control is
#     a manual label (defaults to left), so there is no reliable runtime source.
#
# Feeding placeholders for features the forest was fit on would put every live
# rep off the training distribution, so instead we drop them and retrain. Run
#   python liftright_train_loso.py --deploy-features
# to LOSO-validate that bicep/tricep still clear their bars on this subset;
# liftright_export_model.py ships models built on exactly DEPLOY_FEATURES.
DEPLOY_DROP = ["mean_offAxis", "peak_offAxis", "offAxis_range", "limb_is_left"]
DEPLOY_FEATURES = [f for f in FEATURES if f not in DEPLOY_DROP]

RF_PARAMS = dict(n_estimators=300, random_state=42, n_jobs=-1,
                 class_weight="balanced_subsample")


# ---------------------------------------------------------------------------
# Sensor-placement validation
# ---------------------------------------------------------------------------
# The two IMUs sit on different body segments, and one segment always rotates
# more than the other during a rep:
#     bicep / tricep : the forearm (IMU2) rotates far more than the upper arm
#                      (IMU1)  -> median imu2/imu1 ratio > 1
#     squat          : the thigh (IMU1) rotates more than the shank (IMU2)
#                      -> median imu2/imu1 ratio < 1
# This is a property of the movement, not of form quality, so it holds for good
# AND bad reps alike. If a participant's ratio lands on the opposite side of 1
# from the rest of the cohort, their IMUs were mounted on reversed segments.
#
# This check is label-blind: it never looks at form_label, so using it to clean
# the data cannot inflate the reported scores. It is the sensor equivalent of
# fixing a mistyped participant ID.

def detect_swapped_imus(d, verbose=True):
    """Return {(person, exercise)} whose IMU mounting looks inverted."""
    flagged = set()
    rows = []
    for ex in d.exercise.unique():
        s = d[d.exercise == ex].copy()
        ratio = (s.imu2_gyro_rms / s.imu1_gyro_rms.replace(0, np.nan))
        s = s.assign(_ratio=ratio)
        per_person = s.groupby("person")._ratio.median()
        cohort = per_person.median()
        cohort_side = cohort > 1.0
        for person, r in per_person.items():
            if pd.isna(r):
                continue
            if (r > 1.0) != cohort_side:
                flagged.add((person, ex))
                rows.append({"person": person, "exercise": ex,
                             "their_ratio": round(r, 2),
                             "cohort_ratio": round(cohort, 2)})
    if verbose and rows:
        print("\n!! SENSOR-PLACEMENT CHECK: inverted IMU mounting detected")
        print("   (imu2/imu1 angular-velocity ratio on the opposite side of 1.0"
              " from the cohort)")
        print(pd.DataFrame(rows).to_string(index=False))
        print("   -> IMU1/IMU2 features swapped back for these person-exercise"
              " pairs.")
    elif verbose:
        print("\n  Sensor-placement check: all mountings consistent.")
    return flagged


def fix_swapped_imus(d, flagged):
    """Swap imu1<->imu2 features for the flagged (person, exercise) pairs."""
    d = d.copy()
    for person, ex in flagged:
        m = (d.person == person) & (d.exercise == ex)
        for a, b in [("imu1_gyro_rms", "imu2_gyro_rms"),
                     ("imu1_gyro_peak", "imu2_gyro_peak")]:
            tmp = d.loc[m, a].copy()
            d.loc[m, a] = d.loc[m, b].values
            d.loc[m, b] = tmp.values
    return d


# ---------------------------------------------------------------------------
def load(path, skip_sensor_check=False):
    d = pd.read_csv(path)
    for col in ("person", "limb", "exercise", "form_label", "rep_number"):
        if col not in d.columns:
            raise ValueError(
                f"{path}: missing '{col}'. Rebuild with liftright_build_master.py "
                f"(it derives person/limb from the filename)."
            )
    before = len(d)
    d = d[d.rep_number != 1].copy()          # drop lead-in artifact
    d["limb_is_left"] = (d.limb == "left").astype(int)
    print(f"Loaded {before} reps; dropped {before - len(d)} rep-1 rows "
          f"(lead-in artifact) -> {len(d)} usable.")
    if not skip_sensor_check:
        flagged = detect_swapped_imus(d)
        if flagged:
            d = fix_swapped_imus(d, flagged)
    return d


def run_model(d, exercise, error, verbose=True, features=FEATURES):
    """LOSO-evaluate one binary model. Returns (summary_dict, per_fold_df)."""
    s = d[d.exercise == exercise].copy()
    s = s[s.form_label.isin(["good", error])]
    if s.empty:
        print(f"\n!! no data for {exercise}/{error} -- skipping.")
        return None, None

    X = s[features].values
    y = (s.form_label == error).astype(int).values     # 1 = error, 0 = good
    groups = s.person.values

    logo = LeaveOneGroupOut()
    rows, oof_true, oof_pred, oof_prob = [], [], [], []
    skipped = []

    for tr, te in logo.split(X, y, groups):
        person = groups[te][0]
        # A fold is only scoreable if the held-out person has BOTH classes.
        if len(np.unique(y[te])) < 2:
            only = "error-only" if y[te][0] == 1 else "good-only"
            skipped.append((person, only, len(te)))
            continue
        rf = RandomForestClassifier(**RF_PARAMS).fit(X[tr], y[tr])
        p = rf.predict(X[te])
        pr = rf.predict_proba(X[te])[:, 1]
        rows.append({
            "person": person, "n_test": len(te),
            "n_good": int((y[te] == 0).sum()), "n_error": int((y[te] == 1).sum()),
            "accuracy": accuracy_score(y[te], p),
            "precision": precision_score(y[te], p, zero_division=0),
            "recall": recall_score(y[te], p, zero_division=0),
            "f1": f1_score(y[te], p, zero_division=0),
            "auc": roc_auc_score(y[te], pr),
        })
        oof_true.append(y[te]); oof_pred.append(p); oof_prob.append(pr)

    per_fold = pd.DataFrame(rows)
    yt = np.concatenate(oof_true); yp = np.concatenate(oof_pred)
    ypr = np.concatenate(oof_prob)
    tn, fp, fn, tp = confusion_matrix(yt, yp).ravel()
    majority = max((yt == 0).mean(), (yt == 1).mean())

    summary = {
        "exercise": exercise, "error": error,
        "folds_scored": len(per_fold), "folds_skipped": len(skipped),
        "n_reps": int(len(yt)),
        "pooled_accuracy": accuracy_score(yt, yp),
        "pooled_precision": precision_score(yt, yp, zero_division=0),
        "pooled_recall": recall_score(yt, yp, zero_division=0),
        "pooled_f1": f1_score(yt, yp, zero_division=0),
        "pooled_auc": roc_auc_score(yt, ypr),
        "majority_baseline": majority,
        "tn": int(tn), "fp": int(fp), "fn": int(fn), "tp": int(tp),
        "false_alarm_rate": fp / max(tn + fp, 1),   # good reps wrongly buzzed
        "miss_rate": fn / max(tp + fn, 1),          # errors let through
        "mean_fold_accuracy": per_fold.accuracy.mean(),
        "std_fold_accuracy": per_fold.accuracy.std(),
        "worst_fold": per_fold.loc[per_fold.accuracy.idxmin(), "person"],
        "worst_fold_accuracy": per_fold.accuracy.min(),
    }

    if verbose:
        print(f"\n{'='*72}")
        print(f"  {exercise.upper()} : good vs {error}   "
              f"({len(yt)} reps, {len(per_fold)} LOSO folds)")
        print(f"{'='*72}")
        if skipped:
            for p_, why, n in skipped:
                print(f"  ! fold '{p_}' skipped ({why}, {n} reps) -- "
                      f"cannot score a person with only one class.")
        print("\n  Per-fold (each row = a person the model never saw):")
        print(per_fold.round(3).to_string(index=False))
        print(f"\n  Pooled confusion matrix (all held-out predictions):")
        print(f"                    predicted good   predicted {error}")
        print(f"    actual good          {tn:5d}            {fp:5d}")
        print(f"    actual {error:<12}  {fn:5d}            {tp:5d}")
        print(f"\n  Pooled accuracy : {summary['pooled_accuracy']:.3f}   "
              f"(majority baseline {majority:.3f})")
        print(f"  Precision       : {summary['pooled_precision']:.3f}   "
              f"<- of reps we flag, how many really were {error}")
        print(f"  Recall          : {summary['pooled_recall']:.3f}   "
              f"<- of real {error} reps, how many we caught")
        print(f"  F1 / AUC        : {summary['pooled_f1']:.3f} / {summary['pooled_auc']:.3f}")
        print(f"  False-alarm rate: {summary['false_alarm_rate']:.3f}   "
              f"<- good reps that would wrongly buzz")
        print(f"  Miss rate       : {summary['miss_rate']:.3f}")
        print(f"  Fold spread     : mean {summary['mean_fold_accuracy']:.3f} "
              f"+/- {summary['std_fold_accuracy']:.3f}, "
              f"worst = {summary['worst_fold']} ({summary['worst_fold_accuracy']:.3f})")
    return summary, per_fold


def feature_importance(d, exercise, error, top=8, features=FEATURES):
    s = d[(d.exercise == exercise) & (d.form_label.isin(["good", error]))]
    X = s[features].values
    y = (s.form_label == error).astype(int).values
    rf = RandomForestClassifier(**RF_PARAMS).fit(X, y)
    return (pd.Series(rf.feature_importances_, index=features)
            .sort_values(ascending=False).head(top))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="master_labeled.csv")
    ap.add_argument("--out-prefix", default="loso")
    ap.add_argument("--skip-sensor-check", action="store_true",
                    help="do NOT auto-correct inverted IMU mounting (for comparison)")
    ap.add_argument("--save-models", action="store_true",
                    help="fit a final model per error on ALL people and save it")
    ap.add_argument("--deploy-features", action="store_true",
                    help="evaluate on the live-computable DEPLOY_FEATURES subset "
                         "(drops offAxis + limb_is_left) - the shipping config")
    args = ap.parse_args()

    feats = DEPLOY_FEATURES if args.deploy_features else FEATURES
    print(f"Using {len(feats)} features"
          f"{' (DEPLOY subset - shipping config)' if args.deploy_features else ' (full study)'}: {feats}")

    d = load(args.data, skip_sensor_check=args.skip_sensor_check)

    summaries, folds = [], []
    for ex, err in MODELS:
        summ, pf = run_model(d, ex, err, features=feats)
        if summ is None:
            continue
        summaries.append(summ)
        pf.insert(0, "exercise", ex); pf.insert(1, "error", err)
        folds.append(pf)
        print("\n  Feature importance (top 8):")
        print("    " + feature_importance(d, ex, err, features=feats).round(3)
              .to_string().replace("\n", "\n    "))

    sm = pd.DataFrame(summaries)
    print(f"\n\n{'='*72}\n  SUMMARY -- LOSO, grouped by person\n{'='*72}")
    cols = ["exercise", "error", "n_reps", "folds_scored", "pooled_accuracy",
            "pooled_precision", "pooled_recall", "pooled_f1", "pooled_auc",
            "majority_baseline", "false_alarm_rate"]
    print(sm[cols].round(3).to_string(index=False))

    sm.to_csv(f"{args.out_prefix}_summary.csv", index=False)
    pd.concat(folds).to_csv(f"{args.out_prefix}_per_fold.csv", index=False)
    print(f"\nWrote {args.out_prefix}_summary.csv and {args.out_prefix}_per_fold.csv")

    if args.save_models:
        try:
            import joblib
        except ImportError:
            print("!! joblib not installed; skipping model save "
                  "(pip install joblib)")
            return
        for ex, err in MODELS:
            s = d[(d.exercise == ex) & (d.form_label.isin(["good", err]))]
            if s.empty:
                continue
            rf = RandomForestClassifier(**RF_PARAMS).fit(
                s[feats].values, (s.form_label == err).astype(int).values)
            path = f"model_{ex}_{err}.joblib"
            joblib.dump({"model": rf, "features": feats,
                         "exercise": ex, "error": err}, path)
            print(f"  saved {path}")


if __name__ == "__main__":
    main()
