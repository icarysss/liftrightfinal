import 'package:flutter/material.dart';
import '../../models/post_workout_stats_data.dart';
import 'form_success_widget.dart';
import 'muscle_strain_widget.dart';
import 'slate_palette.dart';
import 'stats_overview_widget.dart';

/// Which of the three post-workout stats views is currently visible.
/// Local, in-widget navigation only - deliberately not wired to
/// Navigator/named routes, so this module can be dropped into any screen
/// (e.g. shown right after a set finishes) without touching the app's
/// existing routing.
enum ViewState { overview, form, strain }

/// Self-contained "Post-Workout History & Stats" module. Owns nothing
/// about live sensor state - it only renders whatever [data] it's given
/// (default: [PostWorkoutStatsData.mock]) and switches between its three
/// child views with local setState(), so embedding it anywhere (e.g. after
/// ActiveWorkoutScreen's "Finish Set" flow) can't affect the BLE stream,
/// rep detectors, or any other global state.
class PostWorkoutStatsScreen extends StatefulWidget {
  const PostWorkoutStatsScreen({super.key, this.data});

  /// Defaults to mock data so this screen can be previewed/dropped in
  /// before a real stats data source exists.
  final PostWorkoutStatsData? data;

  @override
  State<PostWorkoutStatsScreen> createState() => _PostWorkoutStatsScreenState();
}

class _PostWorkoutStatsScreenState extends State<PostWorkoutStatsScreen> {
  ViewState _viewState = ViewState.overview;
  late final PostWorkoutStatsData _data = widget.data ?? PostWorkoutStatsData.mock();

  void _showOverview() => setState(() => _viewState = ViewState.overview);
  void _showForm() => setState(() => _viewState = ViewState.form);
  void _showStrain() => setState(() => _viewState = ViewState.strain);

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;

    return Container(
      color: SlatePalette.background(isDarkMode),
      child: SafeArea(
        child: switch (_viewState) {
          ViewState.overview => StatsOverviewWidget(
              data: _data,
              onViewForm: _showForm,
              onViewStrain: _showStrain,
            ),
          ViewState.form => FormSuccessWidget(
              stats: _data.formStats,
              onBack: _showOverview,
            ),
          ViewState.strain => MuscleStrainWidget(
              stats: _data.strainStats,
              onBack: _showOverview,
            ),
        },
      ),
    );
  }
}
