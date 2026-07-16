import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../theme/app_colors_enhanced.dart';
import '../services/accessibility_service.dart';
import '../services/ai_service.dart';
import '../services/dataset_recorder.dart';
import '../services/emg_rep_detector.dart';
import '../services/exercise_rep_thresholds.dart';
import '../services/rep_form_summary.dart';
import '../services/rep_phase_tracker.dart';
import '../services/form_ai/form_ai_engine.dart';
import '../services/form_ai/form_ai_models.dart';
import '../widgets/live_tracking_feed.dart';

class ActiveWorkoutScreen extends StatefulWidget {
  const ActiveWorkoutScreen({
    super.key,
    required this.exerciseName,
    required this.targetSets,
    required this.targetReps,
    required this.targetWeight,
    required this.sessionId,
    required this.setId,
  });

  final String exerciseName;
  final int targetSets;
  final int targetReps;
  final double targetWeight;
  final int sessionId;
  final int setId;

  @override
  State<ActiveWorkoutScreen> createState() => _ActiveWorkoutScreenState();
}

class _ActiveWorkoutScreenState extends State<ActiveWorkoutScreen> {
  late final RepThresholds _thresholds = ExerciseRepThresholds.forExercise(widget.exerciseName);
  // Arm-side selector only matters for upper-body (arm) exercises - the two
  // physical units are always arm+leg for squat/deadlift regardless of this.
  // Testing is currently unilateral with a single working arm-band pair,
  // which is always wired to report as the 'master' unit in the combined
  // BLE packet no matter which physical arm it's strapped to - that's a
  // fixed hardware identity, not something the app reassigns. So this is a
  // *label* only ("which arm is the one connected band on right now"), not
  // a channel selector - detection always reads the one connected unit
  // (see ExerciseRepThresholds.connectedArmUnitPrefix). Changing it just
  // relabels the live feed and the JSON export's field names/tag; it never
  // resets the in-progress rep count.
  ArmSide _armSide = ArmSide.left;
  bool get _armSideSelectable => !_thresholds.isLowerBody;

  // IMU-driven: provides ROM/tempo/anchor-sway/engagement detail per rep
  // (RepFormSummary), but its own angle-threshold rep count is kept only as
  // a diagnostic cross-check now - see _emgDetectorLeft below for the count that
  // actually drives the UI/target-reached logic AND the JSON export (it used
  // to read _tracker.repSegments instead, which gated "view/save" and the
  // rep count on the IMU angle state machine completing a full idle->...->
  // idle cycle - much stricter than the EMG onset/offset detector, so it
  // routinely lagged or missed reps the EMG detector already counted).
  late final RepPhaseTracker _tracker = RepPhaseTracker(thresholds: _thresholds);
  // EMG-driven: the more reliable signal in this system for "did a rep just
  // happen" (onset/offset hysteresis on the EMG envelope, not peak-picking -
  // the peak sits mid-rep, not at a boundary). Owns the official rep count
  // AND is the source of truth for which reps are in the JSON export.
  late final EmgRepDetector _emgDetectorLeft = EmgRepDetector(thresholds: _thresholds);
  // Second detector reading the slave unit's EMG channel directly, so
  // upper-body exercises (two arm bands) get an independent rep count for
  // the right arm instead of the slave channel never being counted at all.
  // Only meaningful/shown when _armSideSelectable (upper body) - squat/
  // deadlift's slave channel is the leg unit, not a second arm.
  late final EmgRepDetector _emgDetectorRight =
      EmgRepDetector(thresholds: _thresholds, unitPrefixOverride: 'slave');
  late final String _emgField = ExerciseRepThresholds.emgFieldFor(_thresholds);
  late final String _jointAngleField = ExerciseRepThresholds.jointAngleFieldFor(_thresholds);

  // Per-packet CSV dataset recorder for AI-training data capture (separate
  // from the JSON export above) - a distinct 100Hz consumer, same pattern as
  // _tracker/_emgDetectorLeft, so it owns its own robust dataset rep_number
  // instead of sharing either existing rep counter.
  late final DatasetRecorder _recorder = DatasetRecorder(
    sessionId: widget.sessionId,
    exerciseName: widget.exerciseName,
    thresholds: _thresholds,
    limbSide: () => _armSideSelectable ? _armSide.name : 'leg',
  );
  Timer? _flushTimer;
  bool _isExportingCsv = false;
  bool _isSavingRecording = false;
  double _lastEmgValue = 0;
  double _lastEmgValueRight = 0;
  double _lastJointAngle = 0;
  int _currentSet = 1;

  // On-device tier-1 (ROM rules) + tier-2 (RF) form engine. Runs entirely on
  // the phone from the same BLE telemetry the other consumers already receive;
  // emits a per-rep verdict that drives the visual form banner below (NO haptic
  // - the per-frame buzz stays owned by LiveTrackingFeed). Null for exercises
  // that aren't one of the four tracked movements. Loaded async in initState;
  // until then, and for unmatched exercises, no verdict is produced.
  final FormAiModels _formAiModels = FormAiModels.instance;
  FormAiEngine? _formAi;
  FormVerdict? _lastVerdict;

  // Live AI Coach: periodic snapshot of the same IMU/EMG state already
  // being updated by _handleSample below (nothing about the BLE stream or
  // sample handling itself changes) sent to the backend for a short
  // real-time coaching cue. Separate from _buildPayload's full per-rep
  // recording export - this is a lightweight, lossy snapshot, not a record.
  static const Duration _aiInsightInterval = Duration(seconds: 6);
  Timer? _aiInsightTimer;
  String? _liveCoachMessage;
  String _liveCoachSeverity = 'good';
  bool _isFetchingInsight = false;

  // Voice side of the Live AI Coach - announces active/resting phase
  // changes and speaks new coaching cues aloud. Deliberately only wired up
  // here, not on the pre-fatigue/readiness screen, even though that screen
  // also drives an EmgRepDetector through the same resting/active phases -
  // voice feedback there would talk over the MVC hold/baseline-rep
  // instructions that screen is already giving.
  EmgActivityPhase _lastAnnouncedEmgPhase = EmgActivityPhase.resting;

  @override
  void initState() {
    super.initState();
    _aiInsightTimer = Timer.periodic(_aiInsightInterval, (_) => _fetchLiveCoachInsight());
    // Flush sealed reps to disk periodically so a long session isn't held
    // entirely in RAM - keeps a small editable tail (see DatasetRecorder.
    // flushPending) so a just-finished rep can still be flagged.
    _flushTimer = Timer.periodic(const Duration(seconds: 3), (_) => _recorder.flushPending());
    _initFormAi();
  }

  /// Stand up the on-device form engine for this exercise. Loads the tier-2
  /// model assets once (fast, local) then builds the engine; squat/RDL get a
  /// tier-1-only engine (no model). Exercises outside the four tracked
  /// movements leave [_formAi] null (no verdicts).
  Future<void> _initFormAi() async {
    final exercise = formExerciseFromName(widget.exerciseName);
    if (exercise == null) return;
    await _formAiModels.ensureLoaded();
    if (!mounted) return;
    setState(() {
      _formAi = FormAiEngine(
        exercise: exercise,
        tier2Model: _formAiModels.forExercise(exercise),
      );
    });
  }

  @override
  void dispose() {
    _aiInsightTimer?.cancel();
    _flushTimer?.cancel();
    // Best-effort only - dispose() is synchronous so this write is NOT
    // guaranteed to complete before teardown. The guaranteed save points are
    // Finish Set (_handleFinishSet, awaited) and the PopScope leave-guard
    // below (also awaited); this is just a backstop for whatever gap remains
    // between the last of those and the widget actually being removed.
    unawaited(_recorder.persistAll());
    super.dispose();
  }

  void _handleArmSideChanged(ArmSide side) {
    if (side == _armSide) return;
    setState(() => _armSide = side);
  }

  void _handleSample(Map<String, dynamic> data) {
    _tracker.addSample(data);
    _emgDetectorLeft.addSample(data);
    _recorder.addSample(data);
    // On-device tier-1 + tier-2 form verdict. Returns non-null only when a rep
    // just completed; drives the visual form banner (no haptic).
    final verdict = _formAi?.addSampleMap(data);
    if (verdict != null) _lastVerdict = verdict;
    if (_armSideSelectable) {
      _emgDetectorRight.addSample(data);
      _lastEmgValueRight = (data['slave_emg_envelope'] as num?)?.toDouble() ?? _lastEmgValueRight;
    }
    _lastEmgValue = (data[_emgField] as num?)?.toDouble() ?? _lastEmgValue;
    _lastJointAngle = (data[_jointAngleField] as num?)?.toDouble() ?? _lastJointAngle;

    if (mounted && _emgDetectorLeft.phase != _lastAnnouncedEmgPhase) {
      _lastAnnouncedEmgPhase = _emgDetectorLeft.phase;
      _speak(_lastAnnouncedEmgPhase == EmgActivityPhase.active ? 'Active' : 'Resting');
    }

    if (mounted) setState(() {});
  }

  /// Routes Live AI Coach speech through AccessibilityService, so it
  /// respects the same TTS on/off + speech-rate settings as the rest of the
  /// app rather than maintaining its own separate voice toggle. Guarded by
  /// the caller's own `mounted` check - this screen is the only place this
  /// voice feedback is wired up (not the pre-fatigue/readiness screen).
  void _speak(String text) {
    context.read<AccessibilityService>().speak(text);
  }

  /// Snapshot of current IMU/EMG state for the live coaching endpoint - not
  /// the full recording (see _buildPayload), just enough for a real-time cue:
  /// the latest raw readings plus the most recently completed rep's form
  /// flags (RepFormSummary, already computed client-side by _tracker).
  Map<String, dynamic> _buildAiSnapshot() {
    final formSummaries = _tracker.repFormSummaries.values.toList();
    final latestFormSummary = formSummaries.isEmpty ? null : formSummaries.last;

    // Cross-rep comparisons the dataset-driven condition engine needs but a
    // single RepFormSummary can't express on its own:
    // - "sticking point" (this rep's lift phase took far longer than recent
    //   reps - a stall mid-rep, not just a slow lift) needs recent history.
    // - "fatigue trend" (EMG engagement has dropped well below where it was
    //   earlier in the set) needs an early-session baseline to compare against.
    // Computed here (not in RepPhaseTracker) since both are about comparing
    // across reps, not measuring one.
    final priorSummaries =
        formSummaries.length > 1 ? formSummaries.sublist(0, formSummaries.length - 1) : <RepFormSummary>[];
    final recentPriorSummaries =
        priorSummaries.length > 3 ? priorSummaries.sublist(priorSummaries.length - 3) : priorSummaries;
    final recentConcentricMsAvg = recentPriorSummaries.isEmpty
        ? 0.0
        : recentPriorSummaries.map((s) => s.concentricMs).reduce((a, b) => a + b) /
            recentPriorSummaries.length;

    final earlySummaries = formSummaries.length > 2 ? formSummaries.sublist(0, 2) : formSummaries;
    final earlyEngagementRatioAvg = earlySummaries.isEmpty
        ? 0.0
        : earlySummaries.map((s) => s.engagementRatio).reduce((a, b) => a + b) / earlySummaries.length;

    return {
      'exercise_name': widget.exerciseName,
      'rep_count': _emgDetectorLeft.repCount,
      'target_reps': widget.targetReps,
      'joint_angle': _lastJointAngle,
      'extension_angle': _thresholds.extensionAngle,
      'flexion_angle': _thresholds.flexionAngle,
      'emg_envelope': _lastEmgValue,
      'emg_baseline': _emgDetectorLeft.restBaseline,
      'emg_phase': _emgDetectorLeft.phase.name,
      'imu_phase': _tracker.phase.name,
      // Live, in-progress signal: how long the rep has been stuck in its
      // current phase right now, vs. RepFormSummary's fields below which
      // only exist once a rep has actually finished one way or another.
      'current_phase_elapsed_ms': _tracker.currentPhaseElapsedMs,
      'recent_concentric_ms_avg': recentConcentricMsAvg,
      'early_engagement_ratio_avg': earlyEngagementRatioAvg,
      if (latestFormSummary != null) ...latestFormSummary.toJson().map(
            (key, value) => MapEntry('last_rep_$key', value),
          ),
    };
  }

  /// Fetches one live coaching cue and updates the card - skips while a
  /// request is already in flight (a slow/offline backend call shouldn't
  /// pile up retries every _aiInsightInterval) and before any rep has
  /// completed (nothing meaningful to comment on yet).
  Future<void> _fetchLiveCoachInsight() async {
    if (_isFetchingInsight || !mounted) return;
    if (_emgDetectorLeft.repCount == 0) return;

    setState(() => _isFetchingInsight = true);
    final aiService = context.read<AiService>();
    final insight = await aiService.fetchLiveCoachingInsight(_buildAiSnapshot());

    if (!mounted) return;
    final newMessage = insight['message'] as String?;
    final newSeverity = insight['severity'] as String?;
    // Only speak when the cue actually changed - otherwise "Form looks
    // solid" (or any unchanged warning) would repeat every
    // _aiInsightInterval for as long as nothing new happens, which is more
    // annoying than helpful for something meant to run throughout a set.
    final messageChanged = newMessage != null && newMessage != _liveCoachMessage;
    setState(() {
      _isFetchingInsight = false;
      _liveCoachMessage = newMessage ?? _liveCoachMessage;
      _liveCoachSeverity = newSeverity ?? _liveCoachSeverity;
    });

    if (messageChanged) {
      _speak('${_verdictPrefixFor(_liveCoachSeverity)} $newMessage');
    }
  }

  /// Spoken-only verdict prefix announcing whether the cue means form was
  /// correct or not, before the recommendation sentence itself - the card's
  /// on-screen text stays just the plain phrase (icon/color already carry
  /// that distinction visually there).
  String _verdictPrefixFor(String severity) => switch (severity) {
        'critical' => 'Critical form issue.',
        'warning' => 'Form correction needed.',
        _ => 'Good form.',
      };

  /// Relabels a sample's arm-unit fields to match what's actually selected,
  /// so the export can't claim "left arm" data when the single connected
  /// band was really strapped to the right (the bug being fixed here: the
  /// live feed/JSON used to hardcode 'master' as "Left Arm" regardless of
  /// where it was worn). No-op for lower-body exercises (master/slave mean
  /// arm/leg there, not left/right arm).
  ///
  /// - left/right: keep only the connected unit's fields, renamed from
  ///   'master_*' to '<side>_*'. The other (disconnected/broken) unit's
  ///   fields are dropped entirely rather than recorded as if real.
  /// - both: keep both units, renamed to 'left_*'/'right_*' for a
  ///   consistent schema (master=left, slave=right, matching the live feed
  ///   panel order) - for whenever a second working band is connected.
  Map<String, dynamic> _relabelSampleForArmSide(Map<String, dynamic> sample) {
    if (_thresholds.isLowerBody) return sample;

    final connected = ExerciseRepThresholds.connectedUnitPrefix;
    final disconnected = ExerciseRepThresholds.disconnectedUnitPrefix;
    final connectedLabel = _armSide == ArmSide.right ? 'right' : 'left';

    final result = <String, dynamic>{};
    sample.forEach((key, value) {
      if (key.startsWith('${connected}_')) {
        result['${connectedLabel}_${key.substring(connected.length + 1)}'] = value;
      } else if (key.startsWith('${disconnected}_')) {
        if (_armSide == ArmSide.both) {
          result['right_${key.substring(disconnected.length + 1)}'] = value;
        }
        // else: the other unit is currently disconnected/broken - drop its
        // channel rather than recording it as if it were real data.
      } else {
        result[key] = value;
      }
    });
    return result;
  }

  Map<String, dynamic> _buildPayload() {
    final filteredReps = _emgDetectorLeft.repSegments.map(
      (label, samples) => MapEntry(label, samples.map(_relabelSampleForArmSide).toList()),
    );
    return {
      'exercise_name': widget.exerciseName,
      'session_id': widget.sessionId,
      'set_id': widget.setId,
      'target_sets': widget.targetSets,
      'target_reps': widget.targetReps,
      'target_weight': widget.targetWeight,
      'arm_side': _armSide.name,
      'recorded_at': DateTime.now().toIso8601String(),
      'reps_recorded': _emgDetectorLeft.repCount,
      if (_armSideSelectable) 'reps_recorded_right': _emgDetectorRight.repCount,
      'reps_recorded_imu_angle': _tracker.repSegments.length,
      'reps': filteredReps,
      'rep_form_summaries': _tracker.repFormSummaries.map(
        (label, summary) => MapEntry(label, summary.toJson()),
      ),
    };
  }

  /// Shows the recorded JSON right in the app, so it's viewable even if the
  /// device has no working "Save to Downloads"/share target.
  void _handleViewRecording() {
    if (_emgDetectorLeft.repSegments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No completed reps to view yet.')),
      );
      return;
    }

    final prettyJson = const JsonEncoder.withIndent('  ').convert(_buildPayload());

    // Rendering the full JSON in a SelectableText forces Flutter to lay out
    // and shape the entire string at once (no virtualization) - for a long
    // session with many reps this string can reach multiple megabytes, which
    // was observed to spike native heap usage enough to get the app killed.
    // Cap what's actually rendered; the Copy button below still copies the
    // complete, untruncated JSON (clipboard storage doesn't require text
    // layout, so it's cheap regardless of size) and Save/Share always
    // exports the full file.
    const maxPreviewChars = 20000;
    final isTruncated = prettyJson.length > maxPreviewChars;
    final previewText = isTruncated
        ? '${prettyJson.substring(0, maxPreviewChars)}\n\n… truncated - '
            '${prettyJson.length - maxPreviewChars} more characters not shown.\n'
            'Use Copy or Save/Share to get the complete recording.'
        : prettyJson;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Recording JSON',
                      style: Theme.of(dialogContext).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 20),
                    tooltip: 'Copy to clipboard',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: prettyJson));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Copied JSON to clipboard')),
                      );
                    },
                  ),
                ],
              ),
              if (isTruncated)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Preview truncated - showing first $maxPreviewChars of ${prettyJson.length} characters.',
                    style: const TextStyle(fontSize: 11, color: Colors.orangeAccent),
                  ),
                ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SelectableText(
                    previewText,
                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Back-fills human_label = 'bad' on every row of the rep that just
  /// finished (full or partial) - real-time ground truth from the person
  /// supervising the session, cheap to collect and independent of the live
  /// classifier. Distinguishes "nothing has finished yet" from "it finished
  /// but was already flushed to disk, too late to flag" (DatasetRecorder.
  /// flagLastRep) rather than reporting both the same way.
  void _handleFlagLastRep() {
    final outcome = _recorder.flagLastRep();
    final message = switch (outcome.result) {
      FlagResult.flagged => 'Flagged rep #${outcome.repNumber} as bad.',
      FlagResult.alreadySaved =>
        'Rep #${outcome.repNumber} already saved to disk - too late to flag.',
      FlagResult.noneFinished => 'No finished rep to flag yet.',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  /// Seals + flushes the dataset CSV and opens the share sheet - the manual
  /// counterpart to the guaranteed (but silent) flush _handleFinishSet does.
  Future<void> _handleExportCsv() async {
    setState(() => _isExportingCsv = true);
    try {
      final file = await _recorder.finishAndExport();
      if (!mounted) return;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv')],
        text: '${widget.exerciseName} dataset - ${_recorder.fullRepCount} full rep(s)',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV export failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isExportingCsv = false);
    }
  }

  /// Saves the recording to the app's own storage, then opens the native
  /// share sheet so the user can pick where it actually goes (Files/Downloads,
  /// Drive, email, etc.) - this is what makes the file downloadable/viewable
  /// outside the app, without needing fragile raw storage permissions.
  Future<void> _handleSaveRecording() async {
    if (_emgDetectorLeft.repSegments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No completed reps to save yet.')),
      );
      return;
    }

    setState(() => _isSavingRecording = true);
    try {
      final documentsDir = await getApplicationDocumentsDirectory();
      final recordingsDir = Directory('${documentsDir.path}/recordings');
      if (!await recordingsDir.exists()) {
        await recordingsDir.create(recursive: true);
      }

      final fileName = 'set${widget.setId}_${DateTime.now().millisecondsSinceEpoch}.json';
      final file = File('${recordingsDir.path}/$fileName');
      await file.writeAsString(jsonEncode(_buildPayload()));

      if (!mounted) return;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        text: '${widget.exerciseName} - ${_emgDetectorLeft.repSegments.length} rep(s) recorded',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save recording: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSavingRecording = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;
    final targetReached = _emgDetectorLeft.repCount >= widget.targetReps;

    return PopScope(
      // Blocks the immediate pop (back button, AppBar back arrow, or any
      // Navigator.pop while this route is on top) so the dataset flush below
      // can actually be awaited before the screen tears down - dispose()
      // can't await anything, so it can't be the guaranteed save point.
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _recorder.persistAll();
        if (mounted) Navigator.of(context).pop(result);
      },
      child: Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          backgroundColor: bgColor,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: textColor),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(
            widget.exerciseName,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildRepCounter(cardColor, textColor),
                const SizedBox(height: 24),
                LiveTrackingFeed(
                  isRecording: true,
                  onSample: _handleSample,
                  thresholds: _thresholds,
                  armSide: _armSideSelectable ? _armSide : null,
                  leftRepCount: _emgDetectorLeft.repCount,
                  rightRepCount: _emgDetectorRight.repCount,
                ),
                const SizedBox(height: 16),
                if (_lastVerdict != null) ...[
                  _buildFormVerdictBanner(),
                  const SizedBox(height: 16),
                ],
                FilledButton.icon(
                  onPressed: _handleFlagLastRep,
                  icon: const Icon(Icons.flag, size: 20),
                  label: const Text('FLAG LAST REP (BAD)'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: AppColorsEnhanced.accentOrange,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _isExportingCsv ? null : _handleExportCsv,
                  icon: const Icon(Icons.table_chart, size: 18),
                  label: Text(_isExportingCsv ? 'Exporting…' : 'Export dataset CSV'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 24),
                _buildRecordingExportCard(cardColor, textColor),
                const SizedBox(height: 24),
                _buildLiveCoachCard(cardColor, textColor),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: () => _handleFinishSet(context),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    backgroundColor: AppColorsEnhanced.primaryRed,
                  ),
                  child: Text(
                    targetReached ? 'TARGET REACHED · FINISH SET' : 'FINISH SET',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Visual-only per-rep form verdict banner. Green when the last completed
  /// rep passed both tiers, red with the corrective message when tier-1 (ROM)
  /// or tier-2 (RF) flagged it. Deliberately NO haptic here - the per-frame
  /// buzz stays owned by LiveTrackingFeed; this is the "banner only" surface
  /// for the per-rep verdict.
  Widget _buildFormVerdictBanner() {
    final v = _lastVerdict;
    if (v == null) return const SizedBox.shrink();
    final good = v.good;
    final color =
        good ? AppColorsEnhanced.successGreen : AppColorsEnhanced.errorRed;
    final bodyColor = Theme.of(context).brightness == Brightness.dark
        ? Colors.white70
        : AppColorsEnhanced.darkText;
    final source = switch (v.source) {
      FormVerdictSource.tier2 =>
        'AI check · ${((v.probability ?? 0) * 100).round()}% confident',
      FormVerdictSource.tier1 => 'Range-of-motion rule',
      FormVerdictSource.good => 'Form OK',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color, width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            good ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            color: color,
            size: 26,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rep ${v.repNumber} · ${good ? 'Good form' : 'Form check'}',
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: color, fontSize: 15),
                ),
                const SizedBox(height: 3),
                Text(
                  v.message,
                  style: TextStyle(fontSize: 13.5, height: 1.25, color: bodyColor),
                ),
                const SizedBox(height: 4),
                Text(
                  source,
                  style: TextStyle(
                    fontSize: 11,
                    color: color.withValues(alpha: 0.9),
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Hands off to the finish-set screen with this set's live results
  /// (current rep count, which set number this is) so it can display the
  /// actual performance instead of asking the user to type it back in.
  /// Stays on this same ActiveWorkoutScreen instance (pushNamed, not
  /// pushReplacement) so a 'next_set' result can reset the rep detectors in
  /// place rather than rebuilding a fresh screen.
  Future<void> _handleFinishSet(BuildContext context) async {
    // Guaranteed save point (item 5): don't rely on the person remembering to
    // tap "Export CSV", or on dispose()'s best-effort/unawaited flush - a
    // finished set always has a sealed, on-disk CSV artifact even if nothing
    // else is ever tapped. Safe to call again on a later set/finish (appends).
    await _recorder.finishAndExport();
    if (!mounted) return;

    final result = await Navigator.of(context).pushNamed(
      '/finish-set',
      arguments: {
        'exerciseName': widget.exerciseName,
        'targetSets': widget.targetSets,
        'targetReps': widget.targetReps,
        'targetWeight': widget.targetWeight,
        'actualReps': _emgDetectorLeft.repCount,
        'currentSet': _currentSet,
        'sessionId': widget.sessionId,
        'setId': widget.setId,
      },
    );

    if (result == 'next_set' && mounted) {
      setState(() {
        _emgDetectorLeft.reset();
        _emgDetectorRight.reset();
        _tracker.reset();
        // New set: reset the form engine so rep 1 of this set is treated as
        // rep 1 again (tier-2 skipped on the set's first rep).
        _formAi?.resetForNewSet();
        _lastVerdict = null;
        _currentSet++;
      });
    }
  }

  Widget _buildRepCounter(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Target: ${widget.targetSets} set(s) × ${widget.targetReps} reps @ ${widget.targetWeight}kg',
            style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6), fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          // Upper-body exercises (two working arm bands) show independent
          // left/right rep counts side by side instead of a single combined
          // counter, since each arm's EMG channel is tracked by its own
          // detector (_emgDetectorLeft/_emgDetectorRight) - lower-body
          // exercises only ever have one leg unit wired up, so they keep the
          // single counter.
          if (_armSideSelectable)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildSideRepCount('LEFT', _emgDetectorLeft, textColor)),
                const SizedBox(width: 16),
                Expanded(child: _buildSideRepCount('RIGHT', _emgDetectorRight, textColor)),
              ],
            )
          else
            _buildSideRepCount(null, _emgDetectorLeft, textColor),
        ],
      ),
    );
  }

  /// One side's rep count + progress bar + EMG diagnostics. [sideLabel] is
  /// null for the single-counter (lower-body) layout.
  Widget _buildSideRepCount(String? sideLabel, EmgRepDetector detector, Color textColor) {
    final reached = widget.targetReps != 0 && detector.repCount >= widget.targetReps;
    final progress = widget.targetReps == 0 ? 0.0 : (detector.repCount / widget.targetReps).clamp(0.0, 1.0);
    final accentColor = reached ? AppColorsEnhanced.successGreen : AppColorsEnhanced.primaryRed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sideLabel != null) ...[
          Text(
            sideLabel,
            style: TextStyle(fontSize: 11, letterSpacing: 0.8, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: 0.5)),
          ),
          const SizedBox(height: 4),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '${detector.repCount}',
              style: TextStyle(fontSize: sideLabel != null ? 36 : 48, fontWeight: FontWeight.w800, color: accentColor),
            ),
            Text(
              ' / ${widget.targetReps} reps',
              style: TextStyle(fontSize: sideLabel != null ? 14 : 18, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: 0.6)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: textColor.withValues(alpha: 0.08),
            color: accentColor,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'EMG: ${(detector == _emgDetectorRight ? _lastEmgValueRight : _lastEmgValue).toStringAsFixed(0)} · baseline: '
          '${detector.restBaseline.toStringAsFixed(0)} · onset>'
          '${detector.onsetThreshold.toStringAsFixed(0)} · offset<'
          '${detector.offsetThreshold.toStringAsFixed(0)} · phase: ${detector.phase.name}'
          '${sideLabel == null && _tracker.repSegments.length != detector.repCount ? ' · IMU angle count: ${_tracker.repSegments.length}' : ''}',
          style: TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.45)),
        ),
      ],
    );
  }

  Widget _buildRecordingExportCard(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Set Recording',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColor),
          ),
          const SizedBox(height: 6),
          Text(
            _emgDetectorLeft.repSegments.isEmpty
                ? 'Sensor data is segmented into reps automatically as you train.'
                : '${_emgDetectorLeft.repSegments.length} rep(s) segmented and ready to save.',
            style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6)),
          ),
          if (_armSideSelectable) ...[
            const SizedBox(height: 14),
            _buildArmSideSelector(textColor),
          ],
          if (_emgDetectorLeft.repSegments.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _emgDetectorLeft.repSegments.keys
                  .map((label) => _buildRepChip(label))
                  .toList(),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _emgDetectorLeft.repSegments.isEmpty ? null : _handleViewRecording,
                  icon: const Icon(Icons.visibility, size: 18),
                  label: const Text('View JSON'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    side: BorderSide(color: AppColorsEnhanced.primaryRed, width: 1.5),
                    foregroundColor: AppColorsEnhanced.primaryRed,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isSavingRecording ? null : _handleSaveRecording,
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: Text(_isSavingRecording ? 'Saving...' : 'Save / Share'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    backgroundColor: AppColorsEnhanced.primaryRed,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lets the user say which arm the single connected band is actually
  /// strapped to right now, so the live feed and JSON export label it
  /// correctly instead of always saying "Left Arm" (the bug this fixes) -
  /// needed for unilateral testing with one working arm-band pair. This is
  /// a label only, not a channel switch, so changing it doesn't reset the
  /// in-progress rep count.
  Widget _buildArmSideSelector(Color textColor) {
    return Row(
      children: [
        Text(
          'Arm:',
          style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6), fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SegmentedButton<ArmSide>(
            segments: const [
              ButtonSegment(value: ArmSide.left, label: Text('Left')),
              ButtonSegment(value: ArmSide.right, label: Text('Right')),
              ButtonSegment(value: ArmSide.both, label: Text('Both')),
            ],
            selected: {_armSide},
            onSelectionChanged: (selection) => _handleArmSideChanged(selection.first),
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
          ),
        ),
      ],
    );
  }

  /// Rep chip with a per-rep form-quality tag layered on the existing
  /// "did the joint move far enough" rep count - green/no-flag chips mean
  /// no sway/tempo/engagement issue was detected for that rep.
  Widget _buildRepChip(String label) {
    final summary = _tracker.repFormSummaries[label];
    final hasFlags = summary?.hasFlags ?? false;
    final flagLabels = [
      if (summary?.fastEccentric ?? false) 'fast eccentric',
      if (summary?.excessiveSway ?? false) 'excess sway',
      if (summary?.lowEngagement ?? false) 'low engagement',
    ];
    final text = flagLabels.isEmpty ? label : '$label · ${flagLabels.join(', ')}';
    final color = hasFlags ? AppColorsEnhanced.primaryRed : AppColorsEnhanced.successGreen;

    return Chip(
      label: Text(text, style: const TextStyle(fontSize: 11)),
      backgroundColor: color.withValues(alpha: 0.08),
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
    );
  }

  /// Live AI Coach card - replaces the old "AI Recommendation / COMING
  /// SOON" placeholder. Shows the latest cue from _fetchLiveCoachInsight,
  /// styled by _liveCoachSeverity, with a small pulsing dot indicating the
  /// AI is actively monitoring (rather than the card being static/
  /// disabled). The card itself never disappears once a recording starts -
  /// only its body content changes - so its presence alone doesn't depend
  /// on backend availability. New cues are also spoken aloud (see _speak
  /// in _fetchLiveCoachInsight), along with active/resting phase
  /// announcements from _handleSample.
  Widget _buildLiveCoachCard(Color cardColor, Color textColor) {
    final message = _liveCoachMessage;
    // Three severities, matching the Real-Time Exercise Feedback Dataset's
    // own Good/Warning/Critical legend: green positive reinforcement, amber
    // minor correction, red stop/reset instruction.
    final (IconData severityIcon, Color accentColor) = switch (_liveCoachSeverity) {
      'critical' => (Icons.dangerous_outlined, AppColorsEnhanced.errorRed),
      'warning' => (Icons.warning_amber_rounded, AppColorsEnhanced.accentOrange),
      _ => (Icons.check_circle_outline, AppColorsEnhanced.successGreen),
    };
    final displayColor = message == null ? textColor.withValues(alpha: 0.5) : accentColor;
    final isCritical = _liveCoachSeverity == 'critical';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 18, color: textColor.withValues(alpha: 0.5)),
              const SizedBox(width: 8),
              Text(
                'Live AI Coach',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColor),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: textColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _PulsingMonitorDot(),
                    const SizedBox(width: 6),
                    Text(
                      'MONITORING',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: 0.5)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (message == null)
            Text(
              'Complete a rep to get real-time form and fatigue feedback here.',
              style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.6)),
            )
          else
            Container(
              padding: isCritical ? const EdgeInsets.all(10) : EdgeInsets.zero,
              decoration: isCritical
                  ? BoxDecoration(
                      color: AppColorsEnhanced.errorRed.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColorsEnhanced.errorRed.withValues(alpha: 0.3)),
                    )
                  : null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(severityIcon, size: 18, color: displayColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isCritical ? FontWeight.w600 : FontWeight.normal,
                        color: isCritical ? displayColor : textColor.withValues(alpha: 0.85),
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_isFetchingInsight) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: textColor.withValues(alpha: 0.4)),
                ),
                const SizedBox(width: 8),
                Text(
                  'Checking your form...',
                  style: TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.4)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Small pulsing dot signaling "the AI is actively watching your sensor
/// data right now" - decorative only, self-contained so it doesn't pull the
/// parent screen's State into managing an AnimationController for it.
class _PulsingMonitorDot extends StatefulWidget {
  const _PulsingMonitorDot();

  @override
  State<_PulsingMonitorDot> createState() => _PulsingMonitorDotState();
}

class _PulsingMonitorDotState extends State<_PulsingMonitorDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.3, end: 1.0).animate(
        CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
      ),
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColorsEnhanced.successGreen,
        ),
      ),
    );
  }
}
