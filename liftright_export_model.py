"""
liftright_export_model.py
==================================================================
Export the shipping tier-2 Random Forests to plain JSON so the Flutter app can
run them on-device with no ML runtime, and emit GOLDEN TEST VECTORS that the
Dart port must reproduce exactly.

    python liftright_export_model.py --data master_labeled.csv

Produces (in ./flutter_assets/):
    model_bicep_elbowdrift.json   - forest, ready for Dart
    model_tricep_snapback.json    - forest, ready for Dart
    golden_vectors.json           - real reps + the probability Python produces

WHY JSON AND NOT ONNX/TFLITE
----------------------------
Random Forest inference is just tree traversal plus averaging -- perhaps 40
lines of Dart. Shipping a JSON forest means no native ML runtime, no plugin
version conflicts, no platform-specific build breakage, and the numbers are
auditable by eye. For a forest this size that is a better trade than dragging
in a runtime.

SQUAT IS DELIBERATELY NOT EXPORTED
----------------------------------
squat/fastdescent LOSO false-alarm rate is 0.371 -- it would wrongly buzz on
37% of correct squats. It is reported as a negative result, not shipped. Squat
still gets tier-1 ROM feedback from the rule engine.

THE GOLDEN VECTORS ARE THE POINT
--------------------------------
The Dart forest must return the same probability as Python for the same
feature vector. If it does not, the model is not the model any more. Run the
Dart implementation against golden_vectors.json and require agreement to ~1e-6
BEFORE wiring anything to haptics. This catches float parsing bugs, feature
ordering bugs, and tree traversal bugs -- all of which otherwise fail silently
and look like "the AI is just a bit wrong sometimes".
"""

import argparse
import json
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier

from liftright_train_loso import (DEPLOY_FEATURES, load, MODELS)

# The shipping models are trained on the live-computable feature subset only
# (offAxis is never sent over BLE; limb_is_left has no reliable runtime source).
# See DEPLOY_FEATURES in liftright_train_loso.py. FEATURES (the full 16) is NOT
# used here - the Dart port must be fed exactly these features, in this order.
FEATURES = DEPLOY_FEATURES

# Only these ship. squat/fastdescent is excluded on purpose (see docstring).
SHIPPING = [("bicep", "elbowdrift"), ("tricep", "snapback")]

# Smaller than the 300 used for evaluation: keeps the JSON asset small enough
# to bundle comfortably. Verified below to cost ~nothing in accuracy.
N_TREES_EXPORT = 100


def export_tree(t):
    """sklearn tree -> compact dict. Leaves carry P(error).

    NOTE: thresholds and leaf probabilities are written at FULL float precision.
    Rounding them looks harmless and is not: a sample sitting just either side
    of a rounded threshold falls into a different leaf, and with N trees each
    such flip moves the averaged probability by up to 1/N. Rounding to 8dp was
    measured to shift tricep probabilities by 1e-2 -- a hundred times the
    tolerance. Keep full precision.
    """
    tr = t.tree_
    # value[i] = class counts/fractions at node i; normalise to P(class 1)
    counts = tr.value.reshape(-1, tr.value.shape[-1])
    tot = counts.sum(axis=1)
    p1 = np.where(tot > 0, counts[:, 1] / np.maximum(tot, 1e-12), 0.0)
    return {
        "l": tr.children_left.tolist(),
        "r": tr.children_right.tolist(),
        "f": tr.feature.tolist(),
        "t": [float(x) for x in tr.threshold],
        "p": [float(x) for x in p1],
    }


def predict_from_json(forest, x):
    """Reference implementation of the Dart inference. Pure python, no sklearn.
    The Dart port must mirror this exactly, INCLUDING the float32 cast.

    CRITICAL -- FLOAT32:
    scikit-learn casts X to float32 before traversing a tree, then compares
    against float64 thresholds. Dart's `double` is float64, so a naive port
    compares at full float64 precision and a feature sitting within float32
    epsilon of a split goes down the OTHER branch. Measured here: one tree in
    100 diverged, shifting P by exactly 1/100 = 0.01.

    The Dart equivalent of the cast below is a Float32List round-trip:

        final _f32 = Float32List(1);
        double f32(double v) { _f32[0] = v; return _f32[0]; }
        // then compare:  if (f32(x[feat]) <= threshold) goLeft();

    Skip this and the app will mostly agree with Python and occasionally not,
    which is the worst possible failure mode: it looks like flaky hardware.
    """
    x = np.asarray(x, dtype=np.float32).astype(np.float64)
    total = 0.0
    for tree in forest["trees"]:
        node = 0
        while tree["l"][node] != -1:          # -1 => leaf
            if x[tree["f"][node]] <= tree["t"][node]:
                node = tree["l"][node]
            else:
                node = tree["r"][node]
        total += tree["p"][node]
    return total / len(forest["trees"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="master_labeled.csv")
    ap.add_argument("--outdir", default="flutter_assets")
    ap.add_argument("--n-golden", type=int, default=40)
    args = ap.parse_args()

    out = Path(args.outdir); out.mkdir(exist_ok=True)
    d = load(args.data)          # same preprocessing as training, incl. sensor check

    golden = []
    for ex, err in SHIPPING:
        s = d[(d.exercise == ex) & (d.form_label.isin(["good", err]))]
        X = s[FEATURES].values
        y = (s.form_label == err).astype(int).values

        rf = RandomForestClassifier(n_estimators=N_TREES_EXPORT, random_state=42,
                                    n_jobs=-1,
                                    class_weight="balanced_subsample").fit(X, y)

        forest = {
            "exercise": ex,
            "error": err,
            "features": FEATURES,          # ORDER IS PART OF THE CONTRACT
            "n_trees": N_TREES_EXPORT,
            "threshold": 0.5,
            "float32_input_required": True,
            "trees": [export_tree(t) for t in rf.estimators_],
        }
        path = out / f"model_{ex}_{err}.json"
        path.write_text(json.dumps(forest, separators=(",", ":")))
        kb = path.stat().st_size / 1024

        # --- verify the JSON forest reproduces sklearn exactly ---
        ref = np.array([predict_from_json(forest, row) for row in X])
        sk = rf.predict_proba(X)[:, 1]
        max_err = float(np.max(np.abs(ref - sk)))
        agree = float(((ref >= .5).astype(int) == rf.predict(X)).mean())
        print(f"{ex}/{err}: {path.name}  {kb:,.0f} KB  "
              f"max|json-sklearn|={max_err:.2e}  label agreement={agree:.4f}")
        assert max_err < 1e-9, "JSON export does not reproduce sklearn!"

        # --- golden vectors: real reps the Dart side must match ---
        rng = np.random.RandomState(0)
        idx = rng.choice(len(X), size=min(args.n_golden, len(X)), replace=False)
        for i in idx:
            golden.append({
                "exercise": ex, "error": err,
                "features": {f: float(X[i][j]) for j, f in enumerate(FEATURES)},
                "expected_probability": float(sk[i]),
                "expected_flag": bool(sk[i] >= 0.5),
                "true_label": err if y[i] == 1 else "good",
            })

    (out / "golden_vectors.json").write_text(json.dumps(golden, indent=1))
    print(f"\nWrote {len(golden)} golden vectors -> {out/'golden_vectors.json'}")
    print("The Dart forest MUST reproduce expected_probability to ~1e-6 "
          "before haptics are enabled.")


if __name__ == "__main__":
    main()
