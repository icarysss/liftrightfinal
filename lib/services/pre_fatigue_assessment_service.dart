import 'package:flutter/foundation.dart';

/// Result of a pre-fatigue (EMG-based) readiness assessment.
///
/// Not to be confused with the unrelated [ReadinessAssessmentService], which
/// computes a different, history-based score (days since last workout,
/// performance history) for a separate screen flow.
class PreFatigueAssessmentResult {
  const PreFatigueAssessmentResult({
    required this.mvcReference,
    required this.normalizedStrainPercent,
    required this.normalizedFatigueIndex,
    required this.readinessScore,
  });

  /// Peak EMG envelope observed during the MVC calibration hold.
  final double mvcReference;

  /// 0-100. Average baseline-rep EMG relative to [mvcReference].
  final double normalizedStrainPercent;

  /// 0-100. Rise in EMG amplitude from the first to the last baseline rep,
  /// relative to [mvcReference] (floored at 0 if amplitude didn't rise).
  final double normalizedFatigueIndex;

  /// 0-100. This session's own (1 - strain%) * 0.6 + (1 - fatigue%) * 0.4,
  /// scaled to 0-100. Kept for backward compatibility with existing callers/
  /// tests of [PreFatigueAssessmentService.compute] - NOT what's shown to the
  /// user or persisted as the session's readiness score; see
  /// [PreFatigueReadinessOutcome.readinessScore] for that (produced by
  /// [PreFatigueAssessmentService.computeReadiness]).
  final double readinessScore;
}

/// Final pre-workout safety score: [PreFatigueAssessmentService.computeReadiness]
/// cross-references the user's historical muscle-strain trend with this
/// session's real-time baseline EMG fatigue reading. This - not
/// [PreFatigueAssessmentResult.readinessScore] - is what's displayed and
/// persisted (`workout_session.readiness_score`).
class PreFatigueReadinessOutcome {
  const PreFatigueReadinessOutcome({
    required this.mvcReference,
    required this.normalizedStrainPercent,
    required this.normalizedFatigueIndex,
    required this.historicalStrainAvg,
    required this.isFirstSession,
    required this.readinessScore,
  });

  /// This session's own peak EMG envelope from the MVC calibration hold.
  final double mvcReference;

  /// This session's own strain reading (see [PreFatigueAssessmentResult.normalizedStrainPercent]).
  /// Not used to score this session - it's what gets persisted so it can
  /// feed [historicalStrainAvg] for future sessions.
  final double normalizedStrainPercent;

  /// This session's own real-time fatigue reading (see
  /// [PreFatigueAssessmentResult.normalizedFatigueIndex]). This IS scored -
  /// it's the "real-time baseline EMG fatigue reading" side of the formula
  /// (zeroed out on [isFirstSession], same as [historicalStrainAvg]).
  final double normalizedFatigueIndex;

  /// Average of up to [PreFatigueAssessmentService.historicalWindowSessions]
  /// prior sessions' [normalizedStrainPercent] readings. 0 when [isFirstSession].
  final double historicalStrainAvg;

  /// True when the user has no prior session with a recorded strain
  /// reading yet - [readinessScore] is forced to a neutral 100 in that case
  /// rather than scored against a strain/fatigue baseline that doesn't
  /// exist yet (see [PreFatigueAssessmentService.computeReadiness]).
  final bool isFirstSession;

  /// 0-100 pre-workout safety score - see
  /// [PreFatigueAssessmentService.computeReadiness] for the formula.
  final double readinessScore;

  /// Below [PreFatigueAssessmentService.safetyThreshold], a rest day is advised.
  bool get needsRest => readinessScore < PreFatigueAssessmentService.safetyThreshold;
}

/// Computes and holds the latest pre-fatigue assessment result so it can be
/// read by a later screen (e.g. when creating the workout session) without
/// route arguments - same cross-screen sharing pattern as
/// `ExerciseSelectionService`.
class PreFatigueAssessmentService extends ChangeNotifier {
  /// Weight of the historical muscle-strain trend in [computeReadiness]'s
  /// final score, vs. [fatigueWeight] for this session's real-time fatigue
  /// reading. Strain carries more weight because cumulative strain across
  /// sessions - not a single session's live fatigue - is the primary
  /// injury-risk signal this algorithm is meant to catch; today's fatigue
  /// reading corroborates rather than drives the score. Engineering default,
  /// not from a cited source - tune to match your paper's weighting if it
  /// specifies one.
  static const double strainWeight = 0.6;

  /// See [strainWeight].
  static const double fatigueWeight = 0.4;

  /// Rolling window of prior sessions averaged into
  /// [PreFatigueReadinessOutcome.historicalStrainAvg]. 5 is an engineering
  /// default (recent-session window, avoids diluting a current strain trend
  /// with stale data) - not from a cited source; change to match your
  /// paper's specified N.
  static const int historicalWindowSessions = 5;

  /// Below this score, [PreFatigueReadinessOutcome.needsRest] advises a rest day.
  static const double safetyThreshold = 50.0;

  PreFatigueReadinessOutcome? _latestResult;
  PreFatigueReadinessOutcome? get latestResult => _latestResult;

  void setResult(PreFatigueReadinessOutcome result) {
    _latestResult = result;
    notifyListeners();
  }

  void clear() {
    _latestResult = null;
    notifyListeners();
  }

  /// Pure computation - no I/O, fully unit-testable.
  ///
  /// [baselineRepAverages] is one EMG average per completed baseline rep, in
  /// chronological order (first element = first rep, last = last rep).
  static PreFatigueAssessmentResult compute({
    required double mvcReference,
    required List<double> baselineRepAverages,
  }) {
    assert(baselineRepAverages.isNotEmpty);

    final avgOfRepAverages =
        baselineRepAverages.reduce((a, b) => a + b) / baselineRepAverages.length;

    final normalizedStrainPercent = mvcReference <= 0
        ? 0.0
        : ((avgOfRepAverages / mvcReference) * 100).clamp(0.0, 100.0);

    final fatigueDelta = baselineRepAverages.last - baselineRepAverages.first;
    final normalizedFatigueIndex = mvcReference <= 0
        ? 0.0
        : ((fatigueDelta / mvcReference) * 100).clamp(0.0, 100.0);

    final readinessScore = ((1 - normalizedStrainPercent / 100) * 0.6 +
            (1 - normalizedFatigueIndex / 100) * 0.4) *
        100;

    return PreFatigueAssessmentResult(
      mvcReference: mvcReference,
      normalizedStrainPercent: normalizedStrainPercent,
      normalizedFatigueIndex: normalizedFatigueIndex,
      readinessScore: readinessScore.clamp(0.0, 100.0),
    );
  }

  /// Predictive readiness algorithm: cross-references the user's historical
  /// muscle-strain trend ([historicalStrainSamples] - up to
  /// [historicalWindowSessions] prior sessions' [PreFatigueAssessmentResult.normalizedStrainPercent]
  /// readings, oldest or newest order doesn't matter, only averaged) with
  /// this session's real-time baseline EMG fatigue reading
  /// ([normalizedFatigueIndex], from [compute] on this session's own
  /// baseline reps) to produce a single pre-workout safety score:
  ///
  /// ```
  /// readinessScore = ((1 - historicalStrainAvg/100) * strainWeight +
  ///                    (1 - normalizedFatigueIndex/100) * fatigueWeight) * 100
  /// ```
  ///
  /// On a user's first session ([historicalStrainSamples] empty - no prior
  /// session recorded a strain reading yet), there is no strain trend to
  /// cross-reference against, so both components are forced to 0 instead of
  /// scored: the outcome reads as fully ready (100) rather than penalizing a
  /// user who has no comparison data. This session's own
  /// [normalizedStrainPercent]/[normalizedFatigueIndex] are still returned
  /// as-measured (not zeroed) so the caller can persist them and seed
  /// history for the next session.
  static PreFatigueReadinessOutcome computeReadiness({
    required double mvcReference,
    required double normalizedStrainPercent,
    required double normalizedFatigueIndex,
    required List<double> historicalStrainSamples,
  }) {
    final isFirstSession = historicalStrainSamples.isEmpty;

    final historicalStrainAvg = isFirstSession
        ? 0.0
        : historicalStrainSamples.reduce((a, b) => a + b) / historicalStrainSamples.length;

    final scoredFatigue = isFirstSession ? 0.0 : normalizedFatigueIndex;

    final readinessScore = ((1 - historicalStrainAvg / 100) * strainWeight +
            (1 - scoredFatigue / 100) * fatigueWeight) *
        100;

    return PreFatigueReadinessOutcome(
      mvcReference: mvcReference,
      normalizedStrainPercent: normalizedStrainPercent,
      normalizedFatigueIndex: normalizedFatigueIndex,
      historicalStrainAvg: historicalStrainAvg,
      isFirstSession: isFirstSession,
      readinessScore: readinessScore.clamp(0.0, 100.0),
    );
  }

  /// Given an `EmgRepDetector.repSegments` map (chronologically ordered
  /// "Rep 1".."Rep N" -> sample list), returns the average EMG envelope
  /// ([emgField] - 'master_emg_envelope'/'slave_emg_envelope' depending on
  /// which unit is worn on the limb for this exercise) per rep, in
  /// chronological order. Map insertion order is preserved by Dart's default
  /// `{}` map, and the detector appends "Rep N" keys in order as reps
  /// complete, so `.entries` iteration here is safe.
  static List<double> repAverages(
    Map<String, List<Map<String, dynamic>>> repSegments,
    String emgField,
  ) {
    return repSegments.values.map((samples) {
      if (samples.isEmpty) return 0.0;
      final sum = samples.fold<double>(
        0.0,
        (acc, s) => acc + ((s[emgField] as num?)?.toDouble() ?? 0.0),
      );
      return sum / samples.length;
    }).toList();
  }
}
