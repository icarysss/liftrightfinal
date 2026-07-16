# LiftRight — Project Context

## What this is
LiftRight is a capstone/thesis project: a wearable dual-sensor (IMU + EMG) system
that gives real-time exercise form feedback during strength training, via haptic
buzz + visual/color cue on a companion mobile app. Four target exercises: squat,
Romanian deadlift (RDL), bicep curl, tricep pushdown.

## Current build status
- Firmware: ESP32-C3, Madgwick filter for orientation, ESP-NOW communication,
  MPU6050 IMU + EMG sensor. Working.
- Mobile app: Flutter/Dart, already connects to the firmware and receives sensor
  data live. Working.
- Rep segmentation: `build_reps.py` — takes raw per-sample sensor streams
  (t_ms, accel/gyro x2 units, jointAngle, offAxis, emg, atRest) and segments them
  into per-rep summary rows (rep_number, start/end_row, n_samples, start/end_t_ms,
  rest_baseline_jointAngle, peak_jointAngle, rom_deg, peak_emg, mean_offAxis,
  human_label). ONE state-machine core, runs BATCH (whole file) or STREAMING
  (live samples) so offline and live agree.
  IMPORTANT: segments on `jointAngle` excursions by default, NOT EMG. Testing
  showed EMG under-segments (16 reps vs the correct 20) even on live channels,
  because muscle activation plateaus/double-bursts within a rep. jointAngle is
  the more reliable trigger and is always present (several units log dead EMG at
  7-42). `gate="emg"` and `gate="auto"` remain available for experimentation.
  (There was no `build_reps7.py` — earlier segmentation was done ad hoc; this
  file is the first reusable, version-controlled segmenter and reproduces the
  rep counts the reference dataset was built with.)
- Form-correction logic: THE ONLY REMAINING PIECE. Originally planned as an ML
  classifier, now deliberately switched to a rule-based (threshold) system —
  simpler, interpretable, defensible for a thesis panel, and cheap enough to run
  on the ESP32 itself if needed.

## The rule-based engine (already built and validated)
File: `liftright_rules.py` (should be in this repo — copy it in if not).
It reads a rep-segmented session (the `_reps.csv` schema above) and, for each
rep, compares `rom_deg` (per-rep range of motion) against a per-exercise
threshold to output good/bad + specific error + feedback message. `rom_deg` was
chosen as the trigger because it's invariant to sensor frame offset and
baseline drift, unlike absolute joint angles.

Validated against 1054 labeled reps (467 good, 587 deliberately-bad) — see
`validation_report.txt` if present. Results:

| Error | Exercise | Status | Notes |
|---|---|---|---|
| excessive_knee_bend | RDL | ✅ solid (F1 0.90) | strongest rule |
| incomplete_extension | tricep | ✅ solid (F1 0.85) | |
| shallow_depth | squat | ✅ usable (F1 0.62–0.71) | tune loose vs balanced |
| incomplete_curl / incomplete_extension (combined) | bicep | ✅ solid as combined "incomplete ROM" (~87% catch) | splitting which-of-the-two is a per-session heuristic, not fully validated |
| knees_past_toes | squat | ❌ DO NOT rely on this yet | good deep squats reach HIGHER rom_deg than the bad examples — doesn't separate on this feature. Needs a different signal (e.g. sagittal shank translation) or should stay disabled for the demo. |

Thresholds live in a `THRESHOLDS` dict at the top of `liftright_rules.py` —
one-line edits, `loose` (fewer false alarms, preferred for live demo since a
buzz on a good rep erodes trust) and `balanced` sensitivity presets exist.

## Open architecture decision
Where should the rep-segmentation + rule evaluation actually run at inference time?
- **On the ESP32**: instant haptic feedback, independent of phone connection.
  Threshold comparisons are cheap enough for the microcontroller. Matches the
  "on-device AI classification" framing in the thesis objectives.
- **On the phone (Flutter)**: simpler to build/iterate, but buzz timing depends
  on the ESP32→phone round trip.
This isn't decided yet — flag it back to me if it comes up, don't assume.

## What's next (in order — do not skip to Flutter integration)
1. **Live-terminal test (current priority)**: `live_stream_demo.py` already wires
   the ESP32 serial stream -> `build_reps.py` (streaming) -> `liftright_rules.py`
   -> real-time terminal verdicts (`REP 4: BAD — shallow depth`). Tested via
   `--replay <file.txt>` on recorded data; the ONE project-specific spot is
   `parse_line()` — confirm the firmware's serial column order/baud match before
   the first live run. Goal: validate the offline thresholds hold up on fresh
   live movement, fast loop, no app rebuild.
2. **Only after that's proven solid**: port the validated rule logic into Dart
   inside the Flutter app, wiring the boolean verdict to the haptic motor and
   the visual/color cue. By that point the detection logic is fixed and known
   good — this step should be pure translation + plumbing, not redesign.

## Working style
- I already have a working repo — don't restructure existing firmware/app code
  unless asked.
- Prefer small, testable scripts over large rewrites at this stage.
- When thresholds or rule logic need to change, edit `liftright_rules.py`
  directly rather than duplicating logic elsewhere.
