import json
import os
from typing import Dict

import numpy as np
import tensorflow as tf
from flask import Flask, jsonify, request

MODEL_DIR = os.path.join(os.path.dirname(__file__), 'models')
RECOMMENDATION_MODEL_PATH = os.path.join(MODEL_DIR, 'recommendation_model')
POSE_MODEL_PATH = os.path.join(MODEL_DIR, 'pose_model')

app = Flask(__name__)

GOAL_MAPPING = {
    'endurance': 0,
    'strength': 1,
    'fat_loss': 2,
    'mobility': 3,
    'balanced': 4,
}

RECOMMENDATION_LABELS = {
    0: 'Low-impact mobility and recovery plan.',
    1: 'Balanced strength + cardio routine.',
    2: 'High-intensity strength and power workout.',
}

POSE_LABELS = {
    0: 'Excellent form detected.',
    1: 'Form is acceptable, but a few adjustments would help.',
    2: 'Your pose needs improvement. Focus on alignment and control.',
}


def ensure_model_dir():
    os.makedirs(MODEL_DIR, exist_ok=True)


def build_recommendation_model(input_dim: int = 8, output_dim: int = 3):
    model = tf.keras.Sequential([
        tf.keras.layers.Input(shape=(input_dim,)),
        tf.keras.layers.Dense(64, activation='relu'),
        tf.keras.layers.Dense(32, activation='relu'),
        tf.keras.layers.Dense(output_dim, activation='softmax'),
    ])
    model.compile(
        optimizer='adam',
        loss='sparse_categorical_crossentropy',
        metrics=['accuracy'],
    )
    return model


def build_pose_model(input_dim: int = 5, output_dim: int = 3):
    model = tf.keras.Sequential([
        tf.keras.layers.Input(shape=(input_dim,)),
        tf.keras.layers.Dense(48, activation='relu'),
        tf.keras.layers.Dense(24, activation='relu'),
        tf.keras.layers.Dense(output_dim, activation='softmax'),
    ])
    model.compile(
        optimizer='adam',
        loss='sparse_categorical_crossentropy',
        metrics=['accuracy'],
    )
    return model


def normalize_recommendation_features(features: np.ndarray) -> np.ndarray:
    scaled = features.copy().astype(np.float32)
    scaled[:, 0] /= 100.0
    scaled[:, 1] /= 1.0
    scaled[:, 2] /= 250.0
    scaled[:, 3] /= 150.0
    scaled[:, 4] /= 3.0
    scaled[:, 5] /= 3.0
    scaled[:, 6] /= 4.0
    scaled[:, 7] /= 100.0
    return scaled


def normalize_pose_features(features: np.ndarray) -> np.ndarray:
    scaled = features.copy().astype(np.float32)
    scaled[:, 0] /= 180.0
    scaled[:, 1] /= 180.0
    scaled[:, 2] /= 180.0
    scaled[:, 3] /= 180.0
    scaled[:, 4] /= 1.0
    return scaled


def create_recommendation_dataset(sample_count: int = 1200):
    xs = []
    ys = []

    for _ in range(sample_count):
        age = np.random.randint(18, 75)
        sex = np.random.choice([0, 1])
        height = np.random.uniform(150, 195)
        weight = np.random.uniform(50, 110)
        activity = np.random.randint(0, 4)
        fitness = np.random.randint(0, 4)
        goal = np.random.choice(list(GOAL_MAPPING.values()))
        current_progress = np.random.randint(0, 101)
        last_exercise = np.random.randint(0, 5)

        score = 0
        if age > 55 or activity < 1 or goal == GOAL_MAPPING['mobility']:
            score = 0
        elif fitness < 2 or goal == GOAL_MAPPING['fat_loss']:
            score = 1
        else:
            score = 2

        xs.append([age, sex, height, weight, activity, fitness, goal, current_progress])
        ys.append(score)

    return normalize_recommendation_features(np.array(xs)), np.array(ys)


def create_pose_dataset(sample_count: int = 1000):
    xs = []
    ys = []

    for _ in range(sample_count):
        knee_angle = np.random.uniform(60, 170)
        hip_angle = np.random.uniform(20, 140)
        shoulder_angle = np.random.uniform(20, 130)
        torso_angle = np.random.uniform(0, 30)
        symmetry = np.random.uniform(0.4, 1.0)
        variation = abs(knee_angle - 90) + abs(hip_angle - 45) + abs(shoulder_angle - 45) + torso_angle

        if variation < 35 and symmetry > 0.85:
            label = 0
        elif variation < 65 and symmetry > 0.65:
            label = 1
        else:
            label = 2

        xs.append([knee_angle, hip_angle, shoulder_angle, torso_angle, symmetry])
        ys.append(label)

    return normalize_pose_features(np.array(xs)), np.array(ys)


def ensure_recommendation_model():
    if os.path.exists(RECOMMENDATION_MODEL_PATH):
        return tf.keras.models.load_model(RECOMMENDATION_MODEL_PATH)

    model = build_recommendation_model()
    x_train, y_train = create_recommendation_dataset()
    model.fit(x_train, y_train, epochs=20, batch_size=32, verbose=0)
    model.save(RECOMMENDATION_MODEL_PATH)
    return model


def ensure_pose_model():
    if os.path.exists(POSE_MODEL_PATH):
        return tf.keras.models.load_model(POSE_MODEL_PATH)

    model = build_pose_model()
    x_train, y_train = create_pose_dataset()
    model.fit(x_train, y_train, epochs=20, batch_size=32, verbose=0)
    model.save(POSE_MODEL_PATH)
    return model


def normalize_recommendation_payload(payload: Dict) -> np.ndarray:
    age = float(payload.get('age', 30))
    sex = 1.0 if payload.get('sex', 'female').lower().startswith('f') else 0.0
    height = float(payload.get('height', 170.0))
    weight = float(payload.get('weight', 70.0))
    activity = float(payload.get('activity_level', 1.0))
    fitness = float(payload.get('fitness_level', 1.0))
    goal = float(GOAL_MAPPING.get(payload.get('goal', 'balanced'), 4))
    current_progress = float(payload.get('current_progress', 50.0))
    return normalize_recommendation_features(np.array([[age, sex, height, weight, activity, fitness, goal, current_progress]]))


def normalize_pose_payload(payload: Dict) -> np.ndarray:
    knee = float(payload.get('knee_angle', 90.0))
    hip = float(payload.get('hip_angle', 45.0))
    shoulder = float(payload.get('shoulder_angle', 45.0))
    torso = float(payload.get('torso_angle', 10.0))
    symmetry = float(payload.get('symmetry', 0.9))
    return normalize_pose_features(np.array([[knee, hip, shoulder, torso, symmetry]]))


def map_recommendation_label(label: int) -> Dict[str, str]:
    text = RECOMMENDATION_LABELS.get(label, RECOMMENDATION_LABELS[1])
    strategy = {
        0: 'Focus on mobility, warm-up, and joint-friendly circuits.',
        1: 'Mix moderate lifting and interval cardio for sustainable progress.',
        2: 'Push tempo strength sets with controlled form and recovery.',
    }.get(label, 'Balanced training for consistent results.')
    return {'recommendation': text, 'strategy': strategy}


def map_pose_label(label: int) -> Dict[str, str]:
    text = POSE_LABELS.get(label, POSE_LABELS[1])
    assessment = {
        0: 'Solid posture, stable core, and smooth movement.',
        1: 'Good effort, refine your alignment and cadence.',
        2: 'Slow down, reset your spine, and tighten your core.',
    }.get(label, 'Focus on improving your alignment.');
    return {'feedback': text, 'assessment': assessment}


@app.route('/recommendation', methods=['POST'])
def recommendation():
    payload = request.get_json(force=True)
    if payload is None:
        return jsonify({'error': 'Request body must be valid JSON'}), 400

    features = normalize_recommendation_payload(payload)
    predictions = recommendation_model.predict(features, verbose=0)
    label = int(np.argmax(predictions[0]))
    confidence = float(np.max(predictions[0]))
    label_data = map_recommendation_label(label)

    return jsonify({
        'recommendation': label_data['recommendation'],
        'strategy': label_data['strategy'],
        'confidence': round(confidence, 3),
    })


@app.route('/pose-analysis', methods=['POST'])
def pose_analysis():
    payload = request.get_json(force=True)
    if payload is None:
        return jsonify({'error': 'Request body must be valid JSON'}), 400

    features = normalize_pose_payload(payload)
    predictions = pose_model.predict(features, verbose=0)
    label = int(np.argmax(predictions[0]))
    confidence = float(np.max(predictions[0]))
    label_data = map_pose_label(label)

    return jsonify({
        'feedback': label_data['feedback'],
        'assessment': label_data['assessment'],
        'confidence': round(confidence, 3),
    })


LIVE_COACHING_EXERCISE_ALIASES = {
    'bicep curl': 'bicep_curl',
    'tricep pushdown': 'tricep_pushdown',
    'squat': 'squat',
    'barbell squat': 'squat',
    'romanian deadlift': 'romanian_deadlift',
    'deadlift': 'romanian_deadlift',  # legacy name, kept for older sessions/tests
}

# Real-Time Exercise Feedback Dataset (73 entries, 4 exercises) condensed
# into per-exercise phrase pools keyed by condition + severity ('good' has
# no sub-key - it's a flat pool). Comments cite the dataset row each phrase
# came from.
#
# Not every row is wired to a condition: some describe signals this rig
# can't measure with a single arm/leg band of orientation-only IMUs + one
# EMG channel - wrist flexion/hyperextension, foot/heel contact, knee
# valgus (lateral knee deviation), and any left/right *bilateral* comparison
# (this rig wears one band at a time, not a left+right pair simultaneously).
# Those rows are listed in a comment at the end of each exercise's bank
# rather than silently dropped, so the gap (and what would close it - a
# wrist/foot sensor, or running both bands at once and comparing them) stays
# visible instead of being quietly forgotten.
#
# One phrase was reworded for accuracy: dataset row 10 ("You're leaning
# slightly left") names a specific side. This rig can tell *that* the torso
# swayed laterally (from the anchor IMU's roll deviation) but not reliably
# *which* physical side is "left" vs "right" for a given mount/orientation
# (see the IMU mounting-direction issue resolved earlier for squat/deadlift)
# - so the phrase below is kept direction-neutral rather than risk telling
# someone they're leaning the wrong way.
LIVE_COACHING_PHRASES = {
    'romanian_deadlift': {
        'good': [
            'Great hinge! Keep driving those hips back.',  # row 1
            'Perfect bar path — keep it close to your legs.',  # row 2
            'Nice and controlled on the way down!',  # row 3
            'Solid lockout — squeeze those glutes and hold.',  # row 4
            'Great tempo — your reps are very consistent.',  # row 5
            'Core is solid — keep that brace throughout.',  # row 6
        ],
        'sway_forward': {
            'warning': ['Watch your back angle — stay neutral as you hinge.'],  # row 7
            'critical': ['Stop! Round back detected — reset and brace your core.'],  # row 14
        },
        'sway_lateral': {
            'warning': ["You're leaning to one side — stay centered."],  # row 10 (reworded, see module docstring above)
            'critical': ['Big lean to one side — stop and check your stance.'],  # row 16
        },
        'fast_eccentric': {
            'warning': ['Slow it down — control the lowering phase.'],  # row 9
        },
        'reduced_rom': {
            'warning': ["You're cutting the rep short — go deeper if you can."],  # row 13
        },
        'jerk_onset': {
            'critical': ["Don't yank the bar — start the pull smooth and controlled."],  # row 15
        },
        'fatigue_trend': {
            'critical': ['Your form is breaking down — end the set here.'],  # row 17
        },
        # Not reachable with this rig: row 8 (bar drift via a wrist sensor),
        # row 11 (hip drop asymmetry - needs simultaneous left+right bands),
        # row 12 (wrist flexion/hyperextension at lockout), row 18 (knee valgus).
    },
    'squat': {
        'good': [
            'Beautiful squat — depth and balance are on point!',  # row 19
            'Bar is tracking perfectly vertical — keep it up.',  # row 20
            'You hit depth — great job getting below parallel.',  # row 21
            'Hips and knees rising together — textbook drive!',  # row 22
            'Solid lockout — stand tall and own that rep.',  # row 23
            'Core is tight — great stability through the whole rep.',  # row 24
        ],
        'sway_forward': {
            'warning': ['Chest is dropping — keep your torso upright.'],  # row 26
            'critical': ['Too much forward lean — you risk lower back injury. Reset!'],  # row 33
        },
        'sway_lateral': {
            'warning': ["You're shifting to one side — stay centered."],  # row 27
            'critical': ["You're leaning heavily to one side — stop the set."],  # row 35
        },
        'reduced_rom': {
            'warning': ["Go a little deeper — you're just above parallel."],  # row 25
        },
        'tempo_inconsistency': {
            'warning': ["You're slowing down — keep your rep tempo steady."],  # row 30
        },
        'stuck_mid_rep': {
            'critical': ["You're stuck! Bail safely if you can't complete the rep."],  # row 34
        },
        # Not reachable with this rig: row 28 (good-morning pattern - needs
        # separate hip vs shoulder sensors), row 29 and row 36 (heel lift -
        # needs a foot sensor), row 31 (bar drift via a shoulder sensor),
        # row 32 (knee valgus).
    },
    'tricep_pushdown': {
        'good': [
            'Full extension — triceps are firing perfectly!',  # row 37
            "Elbows are locked in — that's exactly right.",  # row 38
            'Great control on the way back up — keep it slow.',  # row 39
            'Your reps are super consistent — nice rhythm.',  # row 40
            'Shoulders are down and back — great stability.',  # row 41
            'Excellent squeeze at the bottom — keep doing that.',  # row 42
        ],
        'sway': {
            'warning': [
                "Keep your elbows tucked in — they're drifting out.",  # row 43
                'Shoulders are creeping forward — pin your elbows back.',  # row 46
            ],
            'critical': ["Your elbows are way out — triceps aren't working at all."],  # row 51
        },
        'reduced_rom': {
            'warning': ["Extend all the way — don't stop short."],  # row 45
        },
        'loss_of_control': {
            'warning': ['Slow the return down — control the cable on the way up.'],  # row 47
            'critical': ["You're losing control of the movement — end the set."],  # row 53
        },
        'low_engagement': {
            'warning': ['Stay upright — your torso is starting to lean in.'],  # row 49
            'critical': ['Too much momentum! Drop the weight and use strict form.'],  # row 50
        },
        # Not reachable with this rig: row 44 (wrist flexion), row 48
        # (shoulder shrug), row 52 (wrist hyperextension), row 54 (trap
        # dominance/shoulder elevation) - these need a wrist sensor or a
        # translation-sensitive shoulder sensor; this rig's IMUs measure
        # orientation only, not position, so a shrug (vertical translation
        # with little rotation) isn't reliably distinguishable from sway.
    },
    'bicep_curl': {
        'good': [
            'Full range of motion — biceps are working hard!',  # row 55
            'Elbows are locked in — perfect isolation.',  # row 56
            'Great wrist rotation on the way up — maximizing that peak.',  # row 57
            'Slow and controlled on the way down — great work!',  # row 58
            'Both arms are perfectly in sync — keep it up.',  # row 59
            "Excellent squeeze at the top — that's how you build peaks.",  # row 60
            'Shoulders are still — pure bicep work, exactly right.',  # row 61
        ],
        'sway': {
            'warning': [
                'Elbows are moving forward — keep them pinned to your sides.',  # row 62
                'Shoulders are coming up — keep them down and back.',  # row 68
            ],
            'critical': ["Elbows are way out — biceps aren't isolated at all. Reset."],  # row 70
        },
        'reduced_rom': {
            'warning': ['Extend your arms fully at the bottom before curling again.'],  # row 63
        },
        'fast_eccentric': {
            'warning': ["Slow down the lowering phase — don't just drop it."],  # row 65
        },
        'low_engagement': {
            'warning': ['A little bit of swinging — try to keep your torso still.'],  # row 64
            'critical': ["You're swinging hard — stop and drop the weight now."],  # row 69
        },
        'stuck_mid_rep': {
            'critical': ["Looks like you've hit failure — rack it safely."],  # row 71
        },
        # Not reachable with this rig: row 66 (wrist hyperextension), row 67
        # (bilateral left/right asymmetry - needs simultaneous left+right
        # bands), row 72 (wrist injury risk), row 73 (severe asymmetry).
    },
}

# Tuning knobs below are deliberately conservative first-pass estimates, not
# measured values - same caveat as the angle thresholds in
# exercise_rep_thresholds.dart: tune against real "bad rep" data once it exists.
LIVE_COACHING_SWAY_CRITICAL_DEG = 25.0  # warning tier already gated client-side at 15deg
LIVE_COACHING_FAST_ECCENTRIC_CRITICAL_RATIO = 0.25  # warning tier already gated client-side at <0.5
LIVE_COACHING_LOW_ENGAGEMENT_CRITICAL_RATIO = 1.05  # warning tier already gated client-side at <1.2
LIVE_COACHING_REDUCED_ROM_FRACTION = 0.7  # must achieve >=70% of (flexion - extension) angle range
LIVE_COACHING_JERK_ONSET_DEG_PER_MS = 0.3  # ~300 deg/sec - an aggressive yank at rep start
LIVE_COACHING_STUCK_MID_REP_RATIO = 2.0  # current phase >2x the recent average duration
LIVE_COACHING_TEMPO_INCONSISTENCY_RATIO = 1.4  # current rep >1.4x the recent average duration
LIVE_COACHING_FATIGUE_TREND_RATIO = 0.6  # engagement dropped below 60% of its early-session level
LIVE_COACHING_MIN_REPS_FOR_FATIGUE_TREND = 4  # need a few reps before "early session" means anything


def _live_coaching_exercise_key(name):
    key = (name or '').strip().lower()
    if key in LIVE_COACHING_EXERCISE_ALIASES:
        return LIVE_COACHING_EXERCISE_ALIASES[key]
    for alias, canonical in LIVE_COACHING_EXERCISE_ALIASES.items():
        if alias in key or key in alias:
            return canonical
    return None


def _live_coaching_pick_phrase(pool, rep_count):
    if not pool:
        return None
    return pool[rep_count % len(pool)]


def _resolve_live_coaching(payload):
    """Picks one phrase from LIVE_COACHING_PHRASES for this snapshot.

    The flags/measurements consumed here (last_rep_excessive_sway,
    max_anchor_deviation_deg, tempo_ratio, engagement_ratio, rom_achieved_deg,
    onset_velocity_deg_per_ms, ...) are computed client-side from the IMU/EMG
    formulas in RepPhaseTracker/RepFormSummary (Flutter) - this function's job
    is purely to prioritize them and pick exercise-appropriate, severity-
    appropriate wording from the dataset-derived phrase bank above, not to
    recompute anything from raw sensor data itself.
    """
    rep_count = int(payload.get('rep_count', 0) or 0)
    bank = LIVE_COACHING_PHRASES.get(_live_coaching_exercise_key(payload.get('exercise_name')))
    if bank is None:
        return 'Keep going - stay focused on your form.', 'good'

    imu_phase = payload.get('imu_phase')
    current_phase_elapsed_ms = float(payload.get('current_phase_elapsed_ms', 0.0) or 0.0)
    recent_concentric_ms_avg = float(payload.get('recent_concentric_ms_avg', 0.0) or 0.0)

    # Live, in-progress check first: a rep stuck mid-lift right now is more
    # urgent than anything about the *last completed* rep below.
    stuck_pool = bank.get('stuck_mid_rep', {}).get('critical')
    if (
        stuck_pool
        and imu_phase == 'concentric'
        and recent_concentric_ms_avg > 0
        and current_phase_elapsed_ms > recent_concentric_ms_avg * LIVE_COACHING_STUCK_MID_REP_RATIO
    ):
        return _live_coaching_pick_phrase(stuck_pool, rep_count), 'critical'

    expected_rom = abs(float(payload.get('flexion_angle', 0.0) or 0.0) - float(payload.get('extension_angle', 0.0) or 0.0))

    last_rep_excessive_sway = bool(payload.get('last_rep_excessive_sway', False))
    last_rep_fast_eccentric = bool(payload.get('last_rep_fast_eccentric', False))
    last_rep_low_engagement = bool(payload.get('last_rep_low_engagement', False))
    max_anchor_deviation_deg = float(payload.get('last_rep_max_anchor_deviation_deg', 0.0) or 0.0)
    sway_roll_delta_deg = float(payload.get('last_rep_sway_roll_delta_deg', 0.0) or 0.0)
    sway_pitch_delta_deg = float(payload.get('last_rep_sway_pitch_delta_deg', 0.0) or 0.0)
    rom_achieved_deg = float(payload.get('last_rep_rom_achieved_deg', 0.0) or 0.0)
    tempo_ratio = float(payload.get('last_rep_tempo_ratio', 0.0) or 0.0)
    engagement_ratio = float(payload.get('last_rep_engagement_ratio', 0.0) or 0.0)
    onset_velocity_deg_per_ms = float(payload.get('last_rep_onset_velocity_deg_per_ms', 0.0) or 0.0)
    concentric_ms = float(payload.get('last_rep_concentric_ms', 0.0) or 0.0)
    early_engagement_ratio_avg = float(payload.get('early_engagement_ratio_avg', 0.0) or 0.0)

    # Which way the sway leaned, so RDL/squat can pick "forward lean" vs
    # "lateral shift" wording instead of one generic sway phrase.
    sway_axis = None
    if max_anchor_deviation_deg > 0:
        sway_axis = 'forward' if abs(sway_pitch_delta_deg) >= abs(sway_roll_delta_deg) else 'lateral'

    def sway_pool(severity):
        if sway_axis == 'forward' and bank.get('sway_forward', {}).get(severity):
            return bank['sway_forward'][severity]
        if sway_axis == 'lateral' and bank.get('sway_lateral', {}).get(severity):
            return bank['sway_lateral'][severity]
        return bank.get('sway', {}).get(severity)

    # --- Critical tier (last completed rep) ---
    if last_rep_excessive_sway and max_anchor_deviation_deg > LIVE_COACHING_SWAY_CRITICAL_DEG:
        pool = sway_pool('critical')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'critical'

    if onset_velocity_deg_per_ms > LIVE_COACHING_JERK_ONSET_DEG_PER_MS:
        pool = bank.get('jerk_onset', {}).get('critical')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'critical'

    if 0 < tempo_ratio < LIVE_COACHING_FAST_ECCENTRIC_CRITICAL_RATIO:
        pool = bank.get('loss_of_control', {}).get('critical')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'critical'

    if 0 < engagement_ratio < LIVE_COACHING_LOW_ENGAGEMENT_CRITICAL_RATIO:
        pool = bank.get('low_engagement', {}).get('critical')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'critical'

    if (
        early_engagement_ratio_avg > 0
        and rep_count >= LIVE_COACHING_MIN_REPS_FOR_FATIGUE_TREND
        and 0 < engagement_ratio < early_engagement_ratio_avg * LIVE_COACHING_FATIGUE_TREND_RATIO
    ):
        pool = bank.get('fatigue_trend', {}).get('critical')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'critical'

    # --- Warning tier ---
    if last_rep_excessive_sway:
        pool = sway_pool('warning')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'warning'

    if last_rep_fast_eccentric:
        pool = bank.get('fast_eccentric', {}).get('warning') or bank.get('loss_of_control', {}).get('warning')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'warning'

    if expected_rom > 0 and rom_achieved_deg < expected_rom * LIVE_COACHING_REDUCED_ROM_FRACTION:
        pool = bank.get('reduced_rom', {}).get('warning')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'warning'

    if last_rep_low_engagement:
        pool = bank.get('low_engagement', {}).get('warning')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'warning'

    if recent_concentric_ms_avg > 0 and concentric_ms > recent_concentric_ms_avg * LIVE_COACHING_TEMPO_INCONSISTENCY_RATIO:
        pool = bank.get('tempo_inconsistency', {}).get('warning')
        if pool:
            return _live_coaching_pick_phrase(pool, rep_count), 'warning'

    # --- Nothing fired: positive reinforcement ---
    return _live_coaching_pick_phrase(bank.get('good', ['Keep going - stay focused on your form.']), rep_count), 'good'


@app.route('/live-coaching', methods=['POST'])
def live_coaching():
    """Real-time coaching cue for the active-workout screen.

    Consumes a periodic IMU/EMG snapshot from ActiveWorkoutScreen
    (Flutter) - rep count/phase, the live joint angle/EMG envelope, and the
    most recently completed rep's form measurements from RepFormSummary -
    and returns a short natural-language cue drawn from the Real-Time
    Exercise Feedback Dataset (73 entries, 4 exercises). See
    _resolve_live_coaching for the condition priority and
    LIVE_COACHING_PHRASES for the dataset-derived phrase bank itself.
    """
    payload = request.get_json(force=True)
    if payload is None:
        return jsonify({'error': 'Request body must be valid JSON'}), 400

    message, severity = _resolve_live_coaching(payload)
    return jsonify({'message': message, 'severity': severity})


@app.route('/health', methods=['GET'])
def health():
    return jsonify({'status': 'ok', 'version': '1.0'})


recommendation_model = None
pose_model = None

if __name__ == '__main__':
    ensure_model_dir()
    recommendation_model = ensure_recommendation_model()
    pose_model = ensure_pose_model()
    app.run(host='0.0.0.0', port=5000)
