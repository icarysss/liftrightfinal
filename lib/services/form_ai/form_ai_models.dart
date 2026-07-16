import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'rf_forest.dart';
import 'tier1_rules.dart' show FormExercise;

/// Loads and caches the shipping tier-2 Random Forests from bundled assets.
///
/// Only bicep and tricep have a deployable model. squat/fastdescent was
/// explicitly rejected (37% false-alarm) and is NOT bundled; squat and RDL run
/// tier-1 (ROM) rules only. Keeping the squat model out of the asset list is
/// what makes squat/fastdescent structurally unreachable at runtime.
class FormAiModels {
  FormAiModels._();

  /// App-wide shared cache - the forests are immutable once parsed, so every
  /// workout screen can reuse the same loaded instance instead of re-parsing
  /// the JSON each time.
  static final FormAiModels instance = FormAiModels._();

  /// Asset paths (registered in pubspec.yaml). Exported by
  /// `python liftright_export_model.py`.
  static const Map<FormExercise, String> _assets = {
    FormExercise.bicep: 'flutter_assets/model_bicep_elbowdrift.json',
    FormExercise.tricep: 'flutter_assets/model_tricep_snapback.json',
  };

  final Map<FormExercise, RandomForestModel> _models = {};
  bool _loaded = false;

  /// Load once (idempotent). Safe to call before every set; a failed load of
  /// one model is logged and simply leaves that exercise tier-1 only, rather
  /// than throwing and breaking the whole workout screen.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    for (final entry in _assets.entries) {
      try {
        final jsonStr = await rootBundle.loadString(entry.value);
        _models[entry.key] = RandomForestModel.parse(jsonStr);
      } catch (e) {
        debugPrint('[FormAI] failed to load ${entry.value}: $e '
            '(${entry.key.name} will run tier-1 only)');
      }
    }
    _loaded = true;
  }

  /// The tier-2 model for [exercise], or null if none ships (squat/rdl) or the
  /// asset failed to load.
  RandomForestModel? forExercise(FormExercise exercise) => _models[exercise];

  bool get isLoaded => _loaded;
}
