import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/app_colors_enhanced.dart';
import '../services/auth_service.dart';
import '../database/database_manager.dart';

/// One completed workout_session, collapsed from its (possibly several)
/// workout_set rows - a session only ever covers one exercise, so start/end
/// time, readiness score and MVC are shared across its sets; form score is
/// averaged across them for a single per-session number.
class _SessionRecord {
  const _SessionRecord({
    required this.sessionId,
    required this.exerciseName,
    required this.start,
    required this.end,
    required this.formPercent,
    required this.readinessScore,
    required this.mvc,
  });

  final int sessionId;
  final String exerciseName;
  final DateTime start;
  final DateTime? end;
  final double? formPercent;
  final double? readinessScore;
  final double? mvc;
}

/// Combined Workout History + Workout Analysis screen - a calendar up top,
/// and the "workout analysis" (per-exercise form score % + readiness score,
/// grouped Upper/Lower Body) for whichever date is selected below it. These
/// used to be two separate destinations (a flat history list, and a
/// standalone analysis screen fed by live session data); this merges them
/// into one screen so the STATS button on the greetings page and the
/// "Workout History" button after finishing a set both land in the same
/// place, and that place defaults to showing today's analysis immediately
/// rather than requiring an extra tap. Tapping an exercise opens a
/// scrollable popup listing every session logged for that exercise on that
/// day (a user can perform the same exercise more than once in a day), each
/// with its own start/end time, form score, readiness score, MVC, and an AI
/// verdict (placeholder - no real model wired up yet).
class WorkoutHistoryScreen extends StatefulWidget {
  const WorkoutHistoryScreen({super.key});

  @override
  State<WorkoutHistoryScreen> createState() => _WorkoutHistoryScreenState();
}

class _WorkoutHistoryScreenState extends State<WorkoutHistoryScreen> {
  /// The full exercise catalog this app offers (see ExerciseSelectionScreen /
  /// ExerciseRepThresholds), grouped the same way the exercise-selection
  /// screen does (Upper Body / Lower Body) - the analysis panel below the
  /// calendar always lists all four, marking whichever weren't performed on
  /// the selected date as "No Data" rather than only showing what has data.
  static const Map<String, List<String>> _exercisesByCategory = {
    'Upper Body': ['Bicep Curl', 'Tricep Pushdown'],
    'Lower Body': ['Squat', 'Romanian Deadlift'],
  };

  late Future<List<Map<String, dynamic>>> _historyFuture;
  DateTime _visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _selectedDate = _dateOnly(DateTime.now());

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    final userId = AuthService().currentUserId ?? 1;
    _historyFuture = DatabaseManager().getWorkoutHistoryDetailed(userId);
  }

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Collapses the raw (session, set) rows into one [_SessionRecord] per
  /// session_id - a session can have more than one workout_set row (one per
  /// set number within that exercise attempt), which would otherwise show up
  /// as multiple, misleadingly-separate "sessions" for the same attempt.
  List<_SessionRecord> _buildSessionRecords(List<Map<String, dynamic>> rows) {
    final bySession = <int, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final sessionId = row['session_id'] as int?;
      if (sessionId == null) continue;
      bySession.putIfAbsent(sessionId, () => []).add(row);
    }

    final records = <_SessionRecord>[];
    for (final entry in bySession.entries) {
      final setRows = entry.value;
      final first = setRows.first;
      final start = DateTime.tryParse(first['start_time']?.toString() ?? '');
      final exerciseName = first['exercise_name']?.toString();
      if (start == null || exerciseName == null) continue;

      final formValues = setRows
          .map((r) => (r['form_success_percent'] as num?)?.toDouble())
          .whereType<double>()
          .toList();
      final avgForm =
          formValues.isEmpty ? null : formValues.reduce((a, b) => a + b) / formValues.length;

      records.add(_SessionRecord(
        sessionId: entry.key,
        exerciseName: exerciseName,
        start: start,
        end: DateTime.tryParse(first['end_time']?.toString() ?? ''),
        formPercent: avgForm,
        readinessScore: (first['readiness_score'] as num?)?.toDouble(),
        mvc: (first['rms_mvc'] as num?)?.toDouble(),
      ));
    }
    records.sort((a, b) => a.start.compareTo(b.start));
    return records;
  }

  /// Every session for a given day, grouped by exercise name - multiple
  /// sessions for the same exercise/day are kept as a list (chronological)
  /// so the detail popup can scroll through all of them.
  Map<String, Map<String, List<_SessionRecord>>> _groupByDateAndExercise(
    List<_SessionRecord> records,
  ) {
    final result = <String, Map<String, List<_SessionRecord>>>{};
    for (final r in records) {
      result.putIfAbsent(_dateKey(r.start), () => {}).putIfAbsent(r.exerciseName, () => []).add(r);
    }
    return result;
  }

  void _showMonth(int monthDelta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + monthDelta);
    });
  }

  void _selectDate(DateTime date) {
    setState(() => _selectedDate = date);
  }

  void _showExerciseSessions(String exerciseName, List<_SessionRecord> sessions) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ExerciseSessionsSheet(
        exerciseName: exerciseName,
        date: _selectedDate,
        sessions: sessions,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColorsEnhanced.offWhite,
      appBar: AppBar(
        backgroundColor: AppColorsEnhanced.offWhite,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColorsEnhanced.darkText),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Workout History',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColorsEnhanced.darkText,
          ),
        ),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _historyFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final records = _buildSessionRecords(snapshot.data ?? []);
          final byDate = _groupByDateAndExercise(records);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildMonthHeader(),
                const SizedBox(height: 12),
                _buildWeekdayHeader(),
                const SizedBox(height: 4),
                _buildCalendarGrid(byDate),
                const SizedBox(height: 24),
                _buildAnalysisPanel(byDate[_dateKey(_selectedDate)] ?? const {}),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildMonthHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left, color: AppColorsEnhanced.darkText),
          onPressed: () => _showMonth(-1),
        ),
        Text(
          DateFormat('MMMM y').format(_visibleMonth),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColorsEnhanced.darkText),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right, color: AppColorsEnhanced.darkText),
          onPressed: () => _showMonth(1),
        ),
      ],
    );
  }

  Widget _buildWeekdayHeader() {
    const labels = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    return Row(
      children: [
        for (final label in labels)
          Expanded(
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColorsEnhanced.darkText.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCalendarGrid(Map<String, Map<String, List<_SessionRecord>>> byDate) {
    final todayOnly = _dateOnly(DateTime.now());
    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    // DateTime.weekday: Monday=1..Sunday=7. Header above starts on Sunday,
    // so Sunday needs 0 leading blanks, Monday 1, ... Saturday 6.
    final leadingBlanks = firstOfMonth.weekday % 7;
    final totalCells = leadingBlanks + daysInMonth;
    final rows = (totalCells / 7).ceil();

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows * 7,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        childAspectRatio: 1,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemBuilder: (context, index) {
        final dayNumber = index - leadingBlanks + 1;
        if (dayNumber < 1 || dayNumber > daysInMonth) return const SizedBox.shrink();

        final cellDate = DateTime(_visibleMonth.year, _visibleMonth.month, dayNumber);
        final isFuture = cellDate.isAfter(todayOnly);
        final isToday = cellDate == todayOnly;
        final isSelected = cellDate == _selectedDate;
        final dayRecords = byDate[_dateKey(cellDate)];
        final hasRecord = dayRecords != null && dayRecords.isNotEmpty;

        return _CalendarDayCell(
          dayNumber: dayNumber,
          isFuture: isFuture,
          isToday: isToday,
          isSelected: isSelected,
          hasRecord: hasRecord,
          onTap: isFuture ? null : () => _selectDate(cellDate),
        );
      },
    );
  }

  Widget _buildAnalysisPanel(Map<String, List<_SessionRecord>> dayRecords) {
    final isToday = _selectedDate == _dateOnly(DateTime.now());
    final dateLabel = isToday ? 'Today' : DateFormat('EEEE, MMMM d, y').format(_selectedDate);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'WORKOUT ANALYSIS',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: AppColorsEnhanced.darkText.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            dateLabel,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColorsEnhanced.darkText),
          ),
          for (final category in _exercisesByCategory.entries) ...[
            const SizedBox(height: 18),
            Text(
              category.key,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColorsEnhanced.primaryRed),
            ),
            const SizedBox(height: 10),
            for (final exerciseName in category.value) ...[
              _buildExerciseRow(exerciseName, dayRecords[exerciseName]),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildExerciseRow(String exerciseName, List<_SessionRecord>? sessions) {
    // The row's compact summary reflects the most recent session; tapping
    // opens every session logged for this exercise/day (see
    // _showExerciseSessions), most recent first.
    final latest = (sessions == null || sessions.isEmpty) ? null : sessions.last;
    final formPercent = latest?.formPercent?.toStringAsFixed(0);
    final readiness = latest?.readinessScore?.toStringAsFixed(0);
    final hasData = latest != null;

    return GestureDetector(
      onTap: hasData
          ? () => _showExerciseSessions(exerciseName, sessions!.reversed.toList())
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColorsEnhanced.offWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                exerciseName,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColorsEnhanced.darkText),
              ),
            ),
            if (!hasData)
              Text(
                'No Data',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColorsEnhanced.darkText.withValues(alpha: 0.4)),
              )
            else ...[
              Text(
                'Form: ${formPercent ?? '—'}%  ·  Readiness: ${readiness ?? '—'}%'
                '${sessions!.length > 1 ? '  ·  ${sessions.length} sessions' : ''}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColorsEnhanced.primaryRed),
              ),
              Icon(Icons.chevron_right, size: 18, color: AppColorsEnhanced.darkText.withValues(alpha: 0.4)),
            ],
          ],
        ),
      ),
    );
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.dayNumber,
    required this.isFuture,
    required this.isToday,
    required this.isSelected,
    required this.hasRecord,
    required this.onTap,
  });

  final int dayNumber;
  final bool isFuture;
  final bool isToday;
  final bool isSelected;
  final bool hasRecord;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = isFuture
        ? AppColorsEnhanced.darkText.withValues(alpha: 0.3)
        : isSelected
            ? Colors.white
            : AppColorsEnhanced.darkText;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isSelected
              ? AppColorsEnhanced.primaryRed
              : isFuture
                  ? AppColorsEnhanced.borderGrey.withValues(alpha: 0.15)
                  : Colors.white,
          border: isToday && !isSelected ? Border.all(color: AppColorsEnhanced.primaryRed, width: 1.5) : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              '$dayNumber',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textColor),
            ),
            if (hasRecord)
              Positioned(
                bottom: 6,
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? Colors.white : AppColorsEnhanced.primaryRed,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Scrollable popup listing every session logged for one exercise on one
/// day, most recent first - lets the user tell apart multiple sessions of
/// the same exercise performed the same day via each one's start/end time.
class _ExerciseSessionsSheet extends StatelessWidget {
  const _ExerciseSessionsSheet({
    required this.exerciseName,
    required this.date,
    required this.sessions,
  });

  final String exerciseName;
  final DateTime date;
  final List<_SessionRecord> sessions;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColorsEnhanced.borderGrey,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exerciseName,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColorsEnhanced.darkText),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DateFormat('EEEE, MMMM d, y').format(date),
                      style: TextStyle(fontSize: 13, color: AppColorsEnhanced.darkText.withValues(alpha: 0.6)),
                    ),
                    if (sessions.length > 1) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${sessions.length} sessions this day - scroll to see them all',
                        style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColorsEnhanced.darkText.withValues(alpha: 0.5)),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: sessions.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 16),
                  itemBuilder: (context, index) => _buildSessionCard(sessions[index]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSessionCard(_SessionRecord session) {
    final timeFormat = DateFormat('h:mm a');
    final timeRange = session.end != null
        ? '${timeFormat.format(session.start)} – ${timeFormat.format(session.end!)}'
        : '${timeFormat.format(session.start)} – in progress';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColorsEnhanced.offWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule, size: 16, color: AppColorsEnhanced.darkText.withValues(alpha: 0.5)),
              const SizedBox(width: 6),
              Text(
                timeRange,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColorsEnhanced.darkText),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _buildStat('Form Score', session.formPercent, '%')),
              Expanded(child: _buildStat('Readiness', session.readinessScore, '%')),
              Expanded(child: _buildStat('MVC', session.mvc, '')),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'AI GENERAL REVIEW',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: AppColorsEnhanced.darkText.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.4)),
            ),
            child: Text(
              'Placeholder - AI-generated performance verdict for this session '
              'isn\'t available yet. Once wired up, this will summarize form, '
              'readiness, and effort trends for this specific session.',
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColorsEnhanced.darkText.withValues(alpha: 0.6), height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStat(String label, double? value, String suffix) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(fontSize: 9, letterSpacing: 0.5, fontWeight: FontWeight.w700, color: AppColorsEnhanced.darkText.withValues(alpha: 0.5)),
        ),
        const SizedBox(height: 2),
        Text(
          value == null ? '—' : '${value.toStringAsFixed(0)}$suffix',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColorsEnhanced.primaryRed),
        ),
      ],
    );
  }
}
