import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../theme/app_colors_enhanced.dart';
import '../services/auth_service.dart';
import '../services/ai_service.dart';
import '../database_helper.dart';

class ProgressTrackingScreen extends StatefulWidget {
  const ProgressTrackingScreen({super.key});

  @override
  State<ProgressTrackingScreen> createState() => _ProgressTrackingScreenState();
}

class _ProgressTrackingScreenState extends State<ProgressTrackingScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late Future<List<Map<String, dynamic>>> _workoutHistoryFuture;
  late Future<List<Map<String, dynamic>>> _personalRecordsFuture;

  String? _aiRecommendation;
  bool _isLoadingRecommendation = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadData();
    _loadInitialRecommendation();
  }

  void _loadData() {
    final authService = context.read<AuthService>();
    final userId = authService.currentUserId ?? 1;

    final dbHelper = DatabaseHelper();
    _workoutHistoryFuture = dbHelper.getUserStats(userId, limit: 100);
    _personalRecordsFuture = dbHelper.getUserPersonalRecords(userId);
  }

  Future<void> _loadInitialRecommendation() async {
    try {
      final authService = context.read<AuthService>();
      final aiService = context.read<AiService>();

      if (mounted) {
        setState(() => _isLoadingRecommendation = true);
      }

      final recommendation = await aiService.generatePersonalizedRecommendation(
        authService.currentUser,
        goal: 'balanced',
      );

      if (mounted) {
        setState(() {
          _aiRecommendation = recommendation;
          _isLoadingRecommendation = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingRecommendation = false);
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode
        ? const Color(0xFF121212)
        : AppColorsEnhanced.offWhite;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Progress Analytics',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColorsEnhanced.primaryRed,
          labelColor: AppColorsEnhanced.primaryRed,
          unselectedLabelColor: textColor.withValues(alpha: 0.5),
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
          tabs: const [
            Tab(text: 'Volume'),
            Tab(text: 'Strength'),
            Tab(text: 'Trends'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildVolumeTab(textColor),
          _buildStrengthTab(textColor),
          _buildTrendsTab(textColor),
        ],
      ),
    );
  }

  Widget _buildVolumeTab(Color textColor) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _workoutHistoryFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final data = snapshot.data ?? [];
        if (data.isEmpty) {
          return _buildEmptyState('No workout data yet', textColor);
        }

        // Prepare data for volume chart (total weight lifted per session)
        final volumeData = data
            .asMap()
            .entries
            .map((e) => FlSpot(
                  e.key.toDouble(),
                  ((e.value['weight_kg'] as num?)?.toDouble() ?? 0.0) *
                      ((e.value['reps_completed'] as num?)?.toDouble() ?? 1.0),
                ))
            .toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAiRecommendationCard(textColor),
              const SizedBox(height: 24),
              _buildChartCard(
                title: 'Total Volume Lifted',
                subtitle: 'Weight × Reps progression',
                chart: _buildLineChart(volumeData, 'kg', textColor),
                textColor: textColor,
              ),
              const SizedBox(height: 24),
              _buildStatsGrid(data, textColor),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStrengthTab(Color textColor) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _personalRecordsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final records = snapshot.data ?? [];
        if (records.isEmpty) {
          return _buildEmptyState('No personal records yet', textColor);
        }

        // Prepare data for strength chart
        final strengthData = records
            .asMap()
            .entries
            .map((e) => FlSpot(
                  e.key.toDouble(),
                  (e.value['max_weight'] as num?)?.toDouble() ?? 0.0,
                ))
            .toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAiRecommendationCard(textColor),
              const SizedBox(height: 24),
              _buildChartCard(
                title: 'Personal Records',
                subtitle: 'Maximum weight progression',
                chart: _buildLineChart(strengthData, 'kg', textColor),
                textColor: textColor,
              ),
              const SizedBox(height: 24),
              _buildPersonalRecordsTable(records, textColor),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTrendsTab(Color textColor) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _workoutHistoryFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final data = snapshot.data ?? [];
        if (data.isEmpty) {
          return _buildEmptyState('No trend data available', textColor);
        }

        // Prepare bar chart data for weekly summary
        final weeklyData = _aggregateWeeklyData(data);

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAiRecommendationCard(textColor),
              const SizedBox(height: 24),
              _buildChartCard(
                title: 'Weekly Workout Frequency',
                subtitle: 'Sessions per week',
                chart: _buildBarChart(weeklyData, textColor),
                textColor: textColor,
              ),
              const SizedBox(height: 24),
              _buildTrendSummary(data, textColor),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLineChart(
    List<FlSpot> spots,
    String unit,
    Color textColor,
  ) {
    if (spots.isEmpty) {
      return Center(
        child: Text(
          'No data available',
          style: TextStyle(color: textColor.withValues(alpha: 0.5)),
        ),
      );
    }

    final maxY = (spots.map((e) => e.y).reduce((a, b) => a > b ? a : b) * 1.2);

    return SizedBox(
      height: 300,
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: true,
            horizontalInterval: maxY / 4,
            verticalInterval: 1,
            getDrawingHorizontalLine: (value) => FlLine(
              color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
              strokeWidth: 1,
            ),
            getDrawingVerticalLine: (value) => FlLine(
              color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.2),
              strokeWidth: 1,
            ),
          ),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                getTitlesWidget: (value, meta) => Text(
                  value.toInt().toString(),
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.6),
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (value, meta) => Text(
                  '${value.toInt()} $unit',
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.6),
                    fontSize: 11,
                  ),
                ),
              ),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
          ),
          borderData: FlBorderData(
            show: true,
            border: Border(
              bottom: BorderSide(
                color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
                width: 1,
              ),
              left: BorderSide(
                color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              color: AppColorsEnhanced.primaryRed,
              barWidth: 3,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, barData, index) =>
                    FlDotCirclePainter(
                  radius: 4,
                  color: AppColorsEnhanced.primaryRed,
                  strokeWidth: 2,
                  strokeColor: Colors.white,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.1),
              ),
            ),
          ],
          maxY: maxY,
        ),
      ),
    );
  }

  Widget _buildBarChart(List<BarChartGroupData> barGroups, Color textColor) {
    if (barGroups.isEmpty) {
      return Center(
        child: Text(
          'No data available',
          style: TextStyle(color: textColor.withValues(alpha: 0.5)),
        ),
      );
    }

    return SizedBox(
      height: 300,
      child: BarChart(
        BarChartData(
          barGroups: barGroups,
          gridData: FlGridData(
            show: true,
            horizontalInterval: 1,
            getDrawingHorizontalLine: (value) => FlLine(
              color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.2),
              strokeWidth: 1,
            ),
          ),
          titlesData: FlTitlesData(
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (value, meta) {
                  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
                  final index = value.toInt();
                  return Text(
                    index < days.length ? days[index] : '',
                    style: TextStyle(
                      color: textColor.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (value, meta) => Text(
                  value.toInt().toString(),
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.6),
                    fontSize: 11,
                  ),
                ),
              ),
            ),
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
          ),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              tooltipBgColor: AppColorsEnhanced.primaryRed.withValues(alpha: 0.8),
            ),
          ),
        ),
      ),
    );
  }

  List<BarChartGroupData> _aggregateWeeklyData(
    List<Map<String, dynamic>> data,
  ) {
    final weeklyCount = List<int>.filled(7, 0);

    for (final entry in data) {
      try {
        final dateStr = entry['start_time'] as String?;
        if (dateStr != null) {
          final date = DateTime.parse(dateStr);
          final weekday = date.weekday - 1; // 0 = Monday
          if (weekday >= 0 && weekday < 7) {
            weeklyCount[weekday]++;
          }
        }
      } catch (e) {
        debugPrint('Error parsing date: $e');
      }
    }

    return List.generate(
      7,
      (index) => BarChartGroupData(
        x: index,
        barRods: [
          BarChartRodData(
            toY: weeklyCount[index].toDouble(),
            color: AppColorsEnhanced.primaryRed,
            width: 16,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }

  Widget _buildChartCard({
    required String title,
    required String subtitle,
    required Widget chart,
    required Color textColor,
  }) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              color: textColor.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 20),
          chart,
        ],
      ),
    );
  }

  Widget _buildStatsGrid(List<Map<String, dynamic>> data, Color textColor) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    final totalSessions = data.length;
    final totalVolume = data.fold<double>(
      0,
      (sum, entry) =>
          sum +
          ((entry['weight_kg'] as num?)?.toDouble() ?? 0.0) *
              ((entry['reps_completed'] as num?)?.toDouble() ?? 1.0),
    );
    final avgWeight = data.isEmpty
        ? 0.0
        : data.fold<double>(0, (sum, entry) => sum + ((entry['weight_kg'] as num?)?.toDouble() ?? 0.0)) /
            data.length;

    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      children: [
        _buildStatCard(
          'Total Sessions',
          totalSessions.toString(),
          Icons.fitness_center,
          cardColor,
          textColor,
        ),
        _buildStatCard(
          'Total Volume',
          '${totalVolume.toStringAsFixed(0)} kg',
          Icons.trending_up,
          cardColor,
          textColor,
        ),
        _buildStatCard(
          'Avg Weight',
          '${avgWeight.toStringAsFixed(1)} kg',
          Icons.scale,
          cardColor,
          textColor,
        ),
      ],
    );
  }

  Widget _buildStatCard(
    String label,
    String value,
    IconData icon,
    Color cardColor,
    Color textColor,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: AppColorsEnhanced.primaryRed, size: 24),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: textColor.withValues(alpha: 0.6),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalRecordsTable(
    List<Map<String, dynamic>> records,
    Color textColor,
  ) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your Personal Records',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 16),
          ...records.take(5).map((record) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            record['exercise_name'] ?? 'Unknown',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                            ),
                          ),
                          Text(
                            'PR: ${(record['max_weight'] as num?)?.toStringAsFixed(1) ?? '0'} kg',
                            style: TextStyle(
                              fontSize: 12,
                              color: textColor.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${(record['max_weight'] as num?)?.toStringAsFixed(1) ?? '0'} kg',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColorsEnhanced.primaryRed,
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildTrendSummary(
    List<Map<String, dynamic>> data,
    Color textColor,
  ) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    final recentData = data.take(10).toList();
    final trend = recentData.length > 1
        ? ((recentData.first['weight_kg'] as num?)?.toDouble() ?? 0.0) >
                ((recentData.last['weight_kg'] as num?)?.toDouble() ?? 0.0)
            ? '📈 Improving'
            : '📉 Needs work'
        : 'Keep tracking';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColorsEnhanced.accentBlue.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.trending_up,
                color: AppColorsEnhanced.accentBlue,
                size: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Overall Trend',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    Text(
                      trend,
                      style: TextStyle(
                        fontSize: 13,
                        color: textColor.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAiRecommendationCard(Color textColor) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColorsEnhanced.accentBlue.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColorsEnhanced.accentBlue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.lightbulb_outline,
                  color: AppColorsEnhanced.accentBlue,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'AI Insight',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_isLoadingRecommendation)
            const SizedBox(
              height: 40,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_aiRecommendation != null)
            Text(
              _aiRecommendation!,
              style: TextStyle(
                fontSize: 13,
                color: textColor,
                height: 1.5,
              ),
            )
          else
            Text(
              'Keep pushing! 💪',
              style: TextStyle(
                fontSize: 13,
                color: textColor.withValues(alpha: 0.6),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String message, Color textColor) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.analytics_outlined,
            size: 64,
            color: textColor.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: TextStyle(
              fontSize: 16,
              color: textColor.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}
