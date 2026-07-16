/// Real-Time Exercise Feedback Dataset (73 entries, 4 exercises) condensed
/// into per-exercise phrase pools - the offline-fallback mirror of
/// python_ai/app.py's `LIVE_COACHING_PHRASES`/`_resolve_live_coaching`. Used
/// by [AiService.getLocalLiveCoachingInsight] when the backend can't be
/// reached, so live coaching during a set still works offline. Keep this in
/// sync with app.py if either changes - thresholds and priority order are
/// deliberately identical between the two.
///
/// See app.py's module docstring for the full row-to-condition mapping and
/// the coverage/accuracy caveats: not every dataset row is reachable with
/// this rig (a single arm/leg band, orientation-only IMUs, one EMG channel)
/// - wrist flexion/hyperextension, foot/heel contact, knee valgus, and any
/// left/right bilateral comparison aren't measurable yet, so those rows
/// aren't wired to a condition here either. Row 10's phrase was reworded to
/// drop a specific left/right claim this rig can't reliably verify - see
/// app.py for why.
library;

class LiveCoachingExerciseBank {
  const LiveCoachingExerciseBank({
    required this.good,
    this.swayForward,
    this.swayLateral,
    this.sway,
    this.fastEccentric,
    this.reducedRom,
    this.jerkOnset,
    this.fatigueTrend,
    this.tempoInconsistency,
    this.stuckMidRep,
    this.lossOfControl,
    this.lowEngagement,
  });

  final List<String> good;
  final Map<String, List<String>>? swayForward;
  final Map<String, List<String>>? swayLateral;
  final Map<String, List<String>>? sway;
  final Map<String, List<String>>? fastEccentric;
  final Map<String, List<String>>? reducedRom;
  final Map<String, List<String>>? jerkOnset;
  final Map<String, List<String>>? fatigueTrend;
  final Map<String, List<String>>? tempoInconsistency;
  final Map<String, List<String>>? stuckMidRep;
  final Map<String, List<String>>? lossOfControl;
  final Map<String, List<String>>? lowEngagement;
}

const Map<String, String> _liveCoachingExerciseAliases = {
  'bicep curl': 'bicep_curl',
  'tricep pushdown': 'tricep_pushdown',
  'squat': 'squat',
  'barbell squat': 'squat',
  'romanian deadlift': 'romanian_deadlift',
  'deadlift': 'romanian_deadlift', // legacy name, kept for older sessions/tests
};

final Map<String, LiveCoachingExerciseBank> liveCoachingPhraseBank = {
  'romanian_deadlift': const LiveCoachingExerciseBank(
    good: [
      'Great hinge! Keep driving those hips back.', // row 1
      'Perfect bar path — keep it close to your legs.', // row 2
      'Nice and controlled on the way down!', // row 3
      'Solid lockout — squeeze those glutes and hold.', // row 4
      'Great tempo — your reps are very consistent.', // row 5
      'Core is solid — keep that brace throughout.', // row 6
    ],
    swayForward: {
      'warning': ['Watch your back angle — stay neutral as you hinge.'], // row 7
      'critical': ['Stop! Round back detected — reset and brace your core.'], // row 14
    },
    swayLateral: {
      'warning': ["You're leaning to one side — stay centered."], // row 10 (reworded, see file doc comment)
      'critical': ['Big lean to one side — stop and check your stance.'], // row 16
    },
    fastEccentric: {
      'warning': ['Slow it down — control the lowering phase.'], // row 9
    },
    reducedRom: {
      'warning': ["You're cutting the rep short — go deeper if you can."], // row 13
    },
    jerkOnset: {
      'critical': ["Don't yank the bar — start the pull smooth and controlled."], // row 15
    },
    fatigueTrend: {
      'critical': ['Your form is breaking down — end the set here.'], // row 17
    },
    // Not reachable with this rig: row 8 (bar drift via a wrist sensor), row
    // 11 (hip drop asymmetry), row 12 (wrist flexion/hyperextension), row 18
    // (knee valgus).
  ),
  'squat': const LiveCoachingExerciseBank(
    good: [
      'Beautiful squat — depth and balance are on point!', // row 19
      'Bar is tracking perfectly vertical — keep it up.', // row 20
      'You hit depth — great job getting below parallel.', // row 21
      'Hips and knees rising together — textbook drive!', // row 22
      'Solid lockout — stand tall and own that rep.', // row 23
      'Core is tight — great stability through the whole rep.', // row 24
    ],
    swayForward: {
      'warning': ['Chest is dropping — keep your torso upright.'], // row 26
      'critical': ['Too much forward lean — you risk lower back injury. Reset!'], // row 33
    },
    swayLateral: {
      'warning': ["You're shifting to one side — stay centered."], // row 27
      'critical': ["You're leaning heavily to one side — stop the set."], // row 35
    },
    reducedRom: {
      'warning': ["Go a little deeper — you're just above parallel."], // row 25
    },
    tempoInconsistency: {
      'warning': ["You're slowing down — keep your rep tempo steady."], // row 30
    },
    stuckMidRep: {
      'critical': ["You're stuck! Bail safely if you can't complete the rep."], // row 34
    },
    // Not reachable with this rig: row 28 (good-morning pattern), row 29 and
    // row 36 (heel lift), row 31 (bar drift via a shoulder sensor), row 32
    // (knee valgus).
  ),
  'tricep_pushdown': const LiveCoachingExerciseBank(
    good: [
      'Full extension — triceps are firing perfectly!', // row 37
      "Elbows are locked in — that's exactly right.", // row 38
      'Great control on the way back up — keep it slow.', // row 39
      'Your reps are super consistent — nice rhythm.', // row 40
      'Shoulders are down and back — great stability.', // row 41
      'Excellent squeeze at the bottom — keep doing that.', // row 42
    ],
    sway: {
      'warning': [
        "Keep your elbows tucked in — they're drifting out.", // row 43
        'Shoulders are creeping forward — pin your elbows back.', // row 46
      ],
      'critical': ["Your elbows are way out — triceps aren't working at all."], // row 51
    },
    reducedRom: {
      'warning': ["Extend all the way — don't stop short."], // row 45
    },
    lossOfControl: {
      'warning': ['Slow the return down — control the cable on the way up.'], // row 47
      'critical': ["You're losing control of the movement — end the set."], // row 53
    },
    lowEngagement: {
      'warning': ['Stay upright — your torso is starting to lean in.'], // row 49
      'critical': ['Too much momentum! Drop the weight and use strict form.'], // row 50
    },
    // Not reachable with this rig: row 44 (wrist flexion), row 48 (shoulder
    // shrug), row 52 (wrist hyperextension), row 54 (trap dominance) - these
    // need a wrist sensor or a translation-sensitive shoulder sensor; this
    // rig's IMUs measure orientation only.
  ),
  'bicep_curl': const LiveCoachingExerciseBank(
    good: [
      'Full range of motion — biceps are working hard!', // row 55
      'Elbows are locked in — perfect isolation.', // row 56
      'Great wrist rotation on the way up — maximizing that peak.', // row 57
      'Slow and controlled on the way down — great work!', // row 58
      'Both arms are perfectly in sync — keep it up.', // row 59
      "Excellent squeeze at the top — that's how you build peaks.", // row 60
      'Shoulders are still — pure bicep work, exactly right.', // row 61
    ],
    sway: {
      'warning': [
        'Elbows are moving forward — keep them pinned to your sides.', // row 62
        'Shoulders are coming up — keep them down and back.', // row 68
      ],
      'critical': ["Elbows are way out — biceps aren't isolated at all. Reset."], // row 70
    },
    reducedRom: {
      'warning': ['Extend your arms fully at the bottom before curling again.'], // row 63
    },
    fastEccentric: {
      'warning': ["Slow down the lowering phase — don't just drop it."], // row 65
    },
    lowEngagement: {
      'warning': ['A little bit of swinging — try to keep your torso still.'], // row 64
      'critical': ["You're swinging hard — stop and drop the weight now."], // row 69
    },
    stuckMidRep: {
      'critical': ["Looks like you've hit failure — rack it safely."], // row 71
    },
    // Not reachable with this rig: row 66 (wrist hyperextension), row 67
    // (bilateral left/right asymmetry), row 72 (wrist injury risk), row 73
    // (severe asymmetry).
  ),
};

// Mirrored exactly from python_ai/app.py's LIVE_COACHING_* constants.
const double _swayCriticalDeg = 25.0;
const double _fastEccentricCriticalRatio = 0.25;
const double _lowEngagementCriticalRatio = 1.05;
const double _reducedRomFraction = 0.7;
const double _jerkOnsetDegPerMs = 0.3;
const double _stuckMidRepRatio = 2.0;
const double _tempoInconsistencyRatio = 1.4;
const double _fatigueTrendRatio = 0.6;
const int _minRepsForFatigueTrend = 4;

String? _liveCoachingExerciseKey(String? name) {
  final key = (name ?? '').trim().toLowerCase();
  final exact = _liveCoachingExerciseAliases[key];
  if (exact != null) return exact;
  for (final entry in _liveCoachingExerciseAliases.entries) {
    if (key.contains(entry.key) || entry.key.contains(key)) return entry.value;
  }
  return null;
}

String? _pickPhrase(List<String>? pool, int repCount) {
  if (pool == null || pool.isEmpty) return null;
  return pool[repCount % pool.length];
}

/// Resolves one live-coaching message+severity from [snapshot] (see
/// `ActiveWorkoutScreen._buildAiSnapshot`) - the offline counterpart of
/// app.py's `_resolve_live_coaching`. Priority order is identical: a live
/// stuck-mid-rep check first, then critical-tier completed-rep signals,
/// then warning-tier ones, then positive reinforcement.
Map<String, dynamic> resolveLiveCoachingInsight(Map<String, dynamic> snapshot) {
  final repCount = (snapshot['rep_count'] as num?)?.toInt() ?? 0;
  final bank = liveCoachingPhraseBank[_liveCoachingExerciseKey(snapshot['exercise_name'] as String?)];
  if (bank == null) {
    return {'message': 'Keep going - stay focused on your form.', 'severity': 'good'};
  }

  final imuPhase = snapshot['imu_phase'] as String?;
  final currentPhaseElapsedMs = (snapshot['current_phase_elapsed_ms'] as num?)?.toDouble() ?? 0.0;
  final recentConcentricMsAvg = (snapshot['recent_concentric_ms_avg'] as num?)?.toDouble() ?? 0.0;

  final stuckPool = bank.stuckMidRep?['critical'];
  if (stuckPool != null &&
      imuPhase == 'concentric' &&
      recentConcentricMsAvg > 0 &&
      currentPhaseElapsedMs > recentConcentricMsAvg * _stuckMidRepRatio) {
    final phrase = _pickPhrase(stuckPool, repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'critical'};
  }

  final extensionAngle = (snapshot['extension_angle'] as num?)?.toDouble() ?? 0.0;
  final flexionAngle = (snapshot['flexion_angle'] as num?)?.toDouble() ?? 0.0;
  final expectedRom = (flexionAngle - extensionAngle).abs();

  final excessiveSway = snapshot['last_rep_excessive_sway'] == true;
  final fastEccentricFlag = snapshot['last_rep_fast_eccentric'] == true;
  final lowEngagementFlag = snapshot['last_rep_low_engagement'] == true;
  final maxAnchorDeviationDeg = (snapshot['last_rep_max_anchor_deviation_deg'] as num?)?.toDouble() ?? 0.0;
  final swayRollDeltaDeg = (snapshot['last_rep_sway_roll_delta_deg'] as num?)?.toDouble() ?? 0.0;
  final swayPitchDeltaDeg = (snapshot['last_rep_sway_pitch_delta_deg'] as num?)?.toDouble() ?? 0.0;
  final romAchievedDeg = (snapshot['last_rep_rom_achieved_deg'] as num?)?.toDouble() ?? 0.0;
  final tempoRatio = (snapshot['last_rep_tempo_ratio'] as num?)?.toDouble() ?? 0.0;
  final engagementRatio = (snapshot['last_rep_engagement_ratio'] as num?)?.toDouble() ?? 0.0;
  final onsetVelocityDegPerMs = (snapshot['last_rep_onset_velocity_deg_per_ms'] as num?)?.toDouble() ?? 0.0;
  final concentricMs = (snapshot['last_rep_concentric_ms'] as num?)?.toDouble() ?? 0.0;
  final earlyEngagementRatioAvg = (snapshot['early_engagement_ratio_avg'] as num?)?.toDouble() ?? 0.0;

  String? swayAxis;
  if (maxAnchorDeviationDeg > 0) {
    swayAxis = swayPitchDeltaDeg.abs() >= swayRollDeltaDeg.abs() ? 'forward' : 'lateral';
  }

  List<String>? swayPool(String severity) {
    if (swayAxis == 'forward' && bank.swayForward?[severity] != null) {
      return bank.swayForward![severity];
    }
    if (swayAxis == 'lateral' && bank.swayLateral?[severity] != null) {
      return bank.swayLateral![severity];
    }
    return bank.sway?[severity];
  }

  // --- Critical tier (last completed rep) ---
  if (excessiveSway && maxAnchorDeviationDeg > _swayCriticalDeg) {
    final phrase = _pickPhrase(swayPool('critical'), repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'critical'};
  }
  if (onsetVelocityDegPerMs > _jerkOnsetDegPerMs) {
    final phrase = _pickPhrase(bank.jerkOnset?['critical'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'critical'};
  }
  if (tempoRatio > 0 && tempoRatio < _fastEccentricCriticalRatio) {
    final phrase = _pickPhrase(bank.lossOfControl?['critical'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'critical'};
  }
  if (engagementRatio > 0 && engagementRatio < _lowEngagementCriticalRatio) {
    final phrase = _pickPhrase(bank.lowEngagement?['critical'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'critical'};
  }
  if (earlyEngagementRatioAvg > 0 &&
      repCount >= _minRepsForFatigueTrend &&
      engagementRatio > 0 &&
      engagementRatio < earlyEngagementRatioAvg * _fatigueTrendRatio) {
    final phrase = _pickPhrase(bank.fatigueTrend?['critical'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'critical'};
  }

  // --- Warning tier ---
  if (excessiveSway) {
    final phrase = _pickPhrase(swayPool('warning'), repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'warning'};
  }
  if (fastEccentricFlag) {
    final phrase = _pickPhrase(bank.fastEccentric?['warning'] ?? bank.lossOfControl?['warning'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'warning'};
  }
  if (expectedRom > 0 && romAchievedDeg < expectedRom * _reducedRomFraction) {
    final phrase = _pickPhrase(bank.reducedRom?['warning'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'warning'};
  }
  if (lowEngagementFlag) {
    final phrase = _pickPhrase(bank.lowEngagement?['warning'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'warning'};
  }
  if (recentConcentricMsAvg > 0 && concentricMs > recentConcentricMsAvg * _tempoInconsistencyRatio) {
    final phrase = _pickPhrase(bank.tempoInconsistency?['warning'], repCount);
    if (phrase != null) return {'message': phrase, 'severity': 'warning'};
  }

  // --- Nothing fired: positive reinforcement ---
  final goodPhrase = _pickPhrase(bank.good, repCount) ?? 'Keep going - stay focused on your form.';
  return {'message': goodPhrase, 'severity': 'good'};
}
