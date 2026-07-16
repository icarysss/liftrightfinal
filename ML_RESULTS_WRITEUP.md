# LiftRight — Tier-2 Error Classification: Methods & Results

Machine-learning component for the movement errors that **cannot** be detected
by range-of-motion rules. The tier-1 ROM errors (shallow depth, excessive knee
bend, incomplete curl/extension) are handled by the rule-based detector and are
not part of this model.

---

## 1. Why a model at all (and only here)

The system is deliberately **hybrid**. Errors that are fully described by "how
far the joint travelled" are handled by an explainable one-line threshold on
`rom_deg`; no model is needed and none would be better. A model is used only
for errors that ROM cannot see.

The dataset confirms this split rather than assuming it. Measuring how well
`rom_deg` alone separates each tier-2 error (AUC, 1.0 = perfect, 0.5 = chance):

| Error | `rom_deg` AUC |
|---|---|
| tricep snapback | 0.540 |
| squat fastdescent | 0.566 |

Both are near chance. These errors are genuinely invisible to a ROM rule, which
is precisely why they were assigned to the model.

---

## 2. Data

**11 participants (p7–p17), 2,065 segmented reps**, three exercises. Each
participant contributed both left- and right-limb sessions. Every session is
single-condition (one form label per recording), labelled at record time.

RDL was **excluded from the study**: participants were not familiar enough with
the movement to execute a proper hinge, so neither the good-form reference nor
the deliberate error could be collected reliably. Collecting unreliable data
would have been worse than collecting none.

### Preprocessing (all label-blind)

| Step | Reason |
|---|---|
| Identity derived from filename, not the typed field | Recordings from two laptops were merged with an `l` filename prefix to avoid overwrites; the `participant` column drifted out of sync (`1p16`, `anon`). Grouping on it would have split one person across LOSO folds — undetectable leakage. |
| Rep 1 of each session dropped (120 rows, 5.8%) | A recording lead-in artifact inflates rep 1's `concentric_ms` (~2.4× on bicep). The artifact is **class-balanced**, so removal costs data but introduces no bias. |
| Inverted IMU mounting auto-detected and corrected | See §3. |

---

## 3. Sensor-placement validation

One IMU sits on each side of the joint, and one segment always rotates more
than the other during a rep — the forearm out-rotates the upper arm (curl,
pushdown); the thigh out-rotates the shank (squat). This is a property of the
**movement**, not of form quality, so it holds for good and bad reps alike.

A participant whose median `imu2/imu1` angular-velocity ratio falls on the
opposite side of 1.0 from the cohort has their sensors on reversed segments.
The check **never looks at the form label**, so using it to clean data cannot
inflate reported scores.

It flagged one participant, consistently across all three exercises:

| Person | Exercise | Their ratio | Cohort ratio |
|---|---|---|---|
| p14 | bicep | 0.34 | 2.81 |
| p14 | tricep | 0.23 | 3.63 |
| p14 | squat | 1.99 | 0.50 |

p14's IMU1/IMU2 features were swapped back. This is data repair of a
documented collection error, in the same category as correcting a mistyped
participant ID — not tuning.

---

## 4. Validation method

**Leave-One-Subject-Out (LOSO), grouped by person.** Train on all but one
participant, test only on the held-out participant, repeat for every
participant, pool the held-out predictions.

- A **random rep-level split would be invalid here**: reps from the same person
  would appear in both train and test, letting the model learn that person's
  baseline and report a score that would not survive a new user.
- **Grouping is by person, not by limb or file.** A person's left and right
  sessions are not independent samples — same body, same technique — so both
  are held out together.
- A fold is only scored if the held-out person has **both** classes. p11 has 40
  squat `fastdescent` reps but no good squats, so p11 cannot be a squat test
  fold (9 scorable squat folds instead of 10). p7 has no squat data at all.

**Features (16, identical for all three models):** `rom_deg`, `mean_offAxis`,
`peak_offAxis`, `offAxis_range`, `concentric_ms`, `eccentric_ms`,
`tempo_ratio`, `peak_vel_up`, `peak_vel_down`, `vel_asymmetry`,
`imu1_gyro_rms`, `imu1_gyro_peak`, `imu2_gyro_rms`, `imu2_gyro_peak`,
`duration_ms`, `limb_is_left`.

**Deliberately excluded:** `source_file` (the filename contains the label);
`person`/`participant` (identity); absolute `rest_baseline_jointAngle` and
`peak_jointAngle` (mounting-dependent — `rom_deg` is the frame-invariant
equivalent and is kept); `peak_emg` (the shipping hardware is IMU-only, and EMG
was present in only ~72% of reps); `n_samples` (perfectly redundant with
`duration_ms`).

**Model:** Random Forest, 300 trees, `class_weight="balanced_subsample"`,
fixed seed.

---

## 5. Results

| Model | Reps | Folds | Accuracy | Precision | Recall | AUC | **False-alarm** | Baseline |
|---|---|---|---|---|---|---|---|---|
| **bicep elbowdrift** | 712 | 10 | **0.878** | 0.884 | 0.886 | **0.921** | 0.131 | 0.529 |
| **tricep snapback** | 709 | 10 | **0.863** | 0.862 | 0.860 | **0.928** | 0.134 | 0.506 |
| squat fastdescent | 486 | 9 | 0.739 | 0.717 | 0.837 | 0.806 | **0.371** | 0.529 |

*False-alarm rate = proportion of good reps wrongly flagged. For a live haptic
device this is the critical metric: a buzz on a correct rep teaches the user to
distrust the device.*

**Bicep and tricep are deployable.** Both clear their majority-class baseline by
~35 points, generalize to unseen participants, and hold false alarms near 13%.
Feature importance matches the predicted physics: elbow drift is driven by
upper-arm rotation (`imu1_gyro_rms`, the top feature), snapback by forearm
angular spike plus tempo (`imu2_gyro_peak`, `tempo_ratio`).

**Squat fastdescent is reported as a negative result — see §6.**

### Per-fold consistency

| Model | mean | sd | worst fold |
|---|---|---|---|
| bicep elbowdrift | 0.876 | 0.169 | p14 (0.526) |
| tricep snapback | 0.858 | **0.100** | p8 (0.643) |
| squat fastdescent | 0.750 | 0.165 | p16 (0.526) |

Tricep is the most consistent across people (sd 0.100). Bicep's spread is
driven almost entirely by p14 (§6.1); the other nine folds range 0.68–1.00.

---

## 6. Negative results and limitations

### 6.1 Squat fastdescent is not shippable

At its best configuration the model still **false-alarms on 37% of good
squats**. Under this project's stated tuning philosophy — false alarms are worse
than misses, because an unwarranted buzz destroys user trust — a detector that
misfires on more than a third of correct reps is not deployable. It is reported
here rather than shipped.

Two diagnosed causes, both in the data rather than the model:

**(a) p16 performed the wrong error.** Their `fastdescent` reps have *smaller*
ROM (60° vs 85°) and shorter duration (520 ms vs 860 ms) but **lower** peak
descent velocity (228 vs 254 °/s) than their own good reps — they performed
*shallow* squats, not *fast* ones. The specified error was not executed. p16 is
consequently the worst squat fold (0.526).

**(b) Descent speed does not transfer across people.** Median peak descent
velocity per participant:

| | slowest | fastest |
|---|---|---|
| good reps | 100.8 °/s (p12) | **254.0 °/s (p16)** |
| fastdescent reps | **124.2 °/s (p12)** | 303.0 °/s (p14) |

**p12's deliberate fast descent (124 °/s) is half the speed of p16's normal
squat (254 °/s).** Absolute descent speed therefore cannot separate the classes
across a population: one person's error looks like another person's correct
form. The per-fold pattern confirms this — for p10, p13, p14 and p16 the model
returns recall 1.000 with precision ≈0.51, i.e. it flags nearly everything.

This mirrors the earlier finding for `knees_past_toes`, where one subject's
correct deep squat was deeper than another's flagged rep. Squat form appears to
carry substantially more inter-personal variation than the upper-body
movements, which is consistent with both results.

**What would fix it:** per-person calibration — expressing descent speed
relative to that individual's own baseline rather than an absolute threshold.
That is a change to the deployment model (each user would record a short
good-form reference set before use), not a change to the classifier, and is
recommended as future work.

### 6.2 p14 has genuinely atypical bicep form

After the mounting correction, p14's *good* bicep reps still show upper-arm
rotation (`imu1_gyro_rms` ≈ 58) roughly midway between the cohort's good reps
(≈28) and the cohort's elbow-drift reps (≈86). p14 swings on good form. The
model, trained on the other ten participants, flags these as drift — p14's fold
scores 0.526 while the remaining nine range 0.68–1.00.

This is not corrected. Excluding p14 raises bicep accuracy to 0.912 with a
false-alarm rate of 0.071, but excluding a participant for performing the
movement atypically would bias the result toward an idealised population. The
reported figures **include** p14. The exclusion figure is given only as a
sensitivity check.

### 6.3 Scope limits

- **11 participants.** Sufficient for LOSO-validated evidence of
  cross-participant generalization, but not for a claim about the general
  population. The honest claim is: *generalizes to unseen participants within
  this cohort.*
- **Squat coverage is 9 of 11 folds** (p7 has no squat data; p11 has no good
  squats).
- **`duration_ms` ranks highly for squat** (AUC 0.714). This is legitimate —
  a fast descent genuinely is a shorter rep — not a shortcut, but it should be
  stated rather than left for a reader to discover.
- **Limb balance is uneven.** p14 and p15 have right-limb sessions only, so the
  model sees few left-limb examples from them.

---

## 7. Summary

| Component | Errors | Method | Status |
|---|---|---|---|
| Rule-based | shallow depth, excessive knee bend, incomplete curl/extension | `rom_deg` threshold | Validated, explainable, shipping |
| Model | bicep elbow drift | RF + LOSO | **0.878 acc, 0.921 AUC — shipping** |
| Model | tricep snapback | RF + LOSO | **0.863 acc, 0.928 AUC — shipping** |
| Model | squat fast descent | RF + LOSO | 0.739 acc, **37% false alarm — not shipped**, reported as negative result |
| — | RDL bounce | — | Not collected (participants unfamiliar with the movement) |

Two deployable classifiers for errors no rule can detect, one honest negative
result with a diagnosed cause and a concrete path forward, on top of a
validated explainable rule system.

## Reproducing

```bash
python liftright_build_master.py            # rebuild master_labeled.csv
python liftright_train_loso.py --data master_labeled.csv
python liftright_train_loso.py --data master_labeled.csv --skip-sensor-check   # uncorrected comparison
```

Outputs `loso_summary.csv` (headline table) and `loso_per_fold.csv` (every
held-out participant's scores).

---

## 8. Deployment: on-device port (12-feature models)

The two shipping models run **entirely on the phone** (Flutter/Dart), with no
cloud and no ML runtime — the forests are exported to plain JSON and traversed
in Dart (`lib/services/form_ai/`). Getting there required dropping two of the 16
study features because they cannot be reproduced at **live** inference time:

| Dropped feature(s) | Why it can't be computed live |
|---|---|
| `mean_offAxis`, `peak_offAxis`, `offAxis_range` | The firmware computes `offAxisDeg` (Slave, from a calibrated hinge axis) but **never transmits it** over BLE, and it has no faithful app-side reconstruction. |
| `limb_is_left` | Derived at training time from the recording filename. Live, the app always reads the single `master` unit and the arm-side control is a manual label — no reliable runtime source. |

The shipping models are therefore retrained on the **12 live-computable
features** (`liftright_train_loso.DEPLOY_FEATURES`, via
`python liftright_train_loso.py --deploy-features`). Dropping the four features
did **not** cost accuracy:

| Model | 16-feat (study) | **12-feat (deployed)** |
|---|---|---|
| bicep elbowdrift | 0.878 acc / 0.131 FA / 0.921 AUC | **0.885 / 0.131 / 0.925** |
| tricep snapback | 0.863 acc / 0.134 FA / 0.928 AUC | **0.865 / 0.131 / 0.930** |
| squat fastdescent | 0.739 / 0.371 FA | 0.759 / **0.341 FA — still not shipped** |

### Live feature windowing

The models were trained on `liftright_segmenter.segment_file()` (find_peaks,
trough-to-trough windows). The only live-capable segmenter is
`build_reps.RepSegmenter` (streaming hysteresis), whose raw active buffer spans
only the ~35%→20% middle of a rep — which shifts every *extent*-based feature
(rom, tempo, durations, gyro-RMS) off the training distribution. The live
extractor (`liftright_live_features.FeatureSegmenter`, ported to
`lib/services/form_ai/tier2_features.dart`) therefore **reconstructs the
trough-to-trough window** from a rolling raw history before computing features,
without touching the validated boundary detection. Residual gap after
reconstruction: extent features match batch to ~0 on clean reps; a small
`eccentric_ms`/`tempo_ratio` residual (~13%) remains from the trailing-rest
boundary and should be re-checked once a **real** raw session is available (none
exists in the repo — the parity above is validated on synthetic data via
Python↔Dart port equality).

### Port validation (hard gates, all passing)

- **RF ↔ sklearn:** the Dart forest reproduces every entry in
  `flutter_assets/golden_vectors.json` to within 1e-6 (measured **0.0**), flags
  exact — including the mandatory float32-cast of the feature vector.
  (`test/form_ai/golden_vectors_test.dart`, or
  `dart run tool/validate_golden_vectors.dart`.)
- **Dart features ↔ Python extractor:** rep count, `rom_deg`, and all 12 features
  match to **0.0** on the synthetic parity fixture
  (`test/form_ai/feature_parity_test.dart`).
- **Combination engine:** tier-1 first; tier-2 (bicep/tricep only) only if tier-1
  passes and it isn't rep 1 of the set; squat/RDL are tier-1 only, so
  squat/fastdescent and squat/knees_past_toes are structurally unreachable
  (`test/form_ai/engine_test.dart`).

### Reproducing the deployment artifacts

```bash
python liftright_train_loso.py --data master_labeled.csv --deploy-features  # 12-feat LOSO
python liftright_export_model.py --data master_labeled.csv                  # -> flutter_assets/*.json
```
