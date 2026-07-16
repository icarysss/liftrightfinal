import 'dart:convert';
import 'dart:typed_data';

/// On-device Random Forest, loaded from the JSON exported by
/// `liftright_export_model.py`. Inference is plain tree traversal + averaging;
/// there is deliberately no native ML runtime (see that script's docstring).
///
/// This is a line-for-line port of `predict_from_json()` in
/// liftright_export_model.py. TWO details are correctness-critical and are NOT
/// stylistic choices:
///
///  1. FLOAT32 CAST. scikit-learn casts the feature vector to float32 before
///     comparing against the (float64) tree thresholds. Dart's `double` is
///     float64, so a naive port compares at full float64 precision and a value
///     sitting within float32 epsilon of a split goes down the OTHER branch.
///     Measured in the reference: 1 tree in 100 diverged, shifting the averaged
///     probability by exactly 1/100. [predictProba] float32-casts every feature
///     value up front (identical to numpy's
///     `np.asarray(x, float32).astype(float64)`), so every threshold comparison
///     sees the float32-rounded value.
///
///  2. FEATURE ORDER. [featureNames] is the model's own "features" array and is
///     THE contract for the order values must be supplied in. Never infer the
///     order from anywhere else - build the input with [vectorFrom].
class RandomForestModel {
  RandomForestModel._({
    required this.exercise,
    required this.error,
    required this.featureNames,
    required this.threshold,
    required List<_Tree> trees,
  }) : _trees = trees;

  /// e.g. "bicep" / "tricep".
  final String exercise;

  /// The error this forest detects, e.g. "elbowdrift" / "snapback".
  final String error;

  /// Feature order contract - values passed to [predictProba] MUST be in this
  /// order. Use [vectorFrom] to build the vector from a named feature map.
  final List<String> featureNames;

  /// Decision threshold on P(error); >= flags the error. Always 0.5 as exported.
  final double threshold;

  final List<_Tree> _trees;

  int get treeCount => _trees.length;

  factory RandomForestModel.fromJson(Map<String, dynamic> j) {
    final trees = (j['trees'] as List)
        .map((t) => _Tree.fromJson(t as Map<String, dynamic>))
        .toList(growable: false);
    return RandomForestModel._(
      exercise: j['exercise'] as String,
      error: j['error'] as String,
      featureNames: (j['features'] as List).cast<String>(),
      threshold: (j['threshold'] as num).toDouble(),
      trees: trees,
    );
  }

  factory RandomForestModel.parse(String jsonStr) =>
      RandomForestModel.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);

  // Scratch cell for the float32 round-trip (see class doc, point 1).
  static final Float32List _f32 = Float32List(1);

  static double _cast32(double v) {
    _f32[0] = v;
    return _f32[0];
  }

  /// Mean P(error) across the forest for feature vector [x], which MUST be in
  /// [featureNames] order. Mirrors `predict_from_json()` exactly, including the
  /// up-front float32 cast of the whole vector.
  double predictProba(List<double> x) {
    // sklearn: X is cast to float32 before traversal, thresholds stay float64.
    final xf = Float64List(x.length);
    for (var i = 0; i < x.length; i++) {
      xf[i] = _cast32(x[i]);
    }
    var total = 0.0;
    for (final tree in _trees) {
      var node = 0;
      while (tree.left[node] != -1) {
        // -1 => leaf
        node = xf[tree.feature[node]] <= tree.threshold[node]
            ? tree.left[node]
            : tree.right[node];
      }
      total += tree.p[node];
    }
    return total / _trees.length;
  }

  /// Whether [x] (in [featureNames] order) is flagged as the error.
  bool predictFlag(List<double> x) => predictProba(x) >= threshold;

  /// Build the [featureNames]-ordered vector from a name->value map. Throws if a
  /// required feature is missing, so a feature-name typo fails loudly rather
  /// than silently feeding the model a zero.
  List<double> vectorFrom(Map<String, double> named) {
    return [
      for (final f in featureNames)
        named[f] ??
            (throw ArgumentError('missing feature "$f" for $exercise/$error')),
    ];
  }
}

/// One decision tree: parallel arrays indexed by node id, exactly as exported
/// (`l`/`r`/`f`/`t`/`p`). Leaves have `l == -1`; `p` is P(class = error) there.
class _Tree {
  _Tree(this.left, this.right, this.feature, this.threshold, this.p);

  final Int32List left;
  final Int32List right;
  final Int32List feature;
  final Float64List threshold;
  final Float64List p;

  factory _Tree.fromJson(Map<String, dynamic> j) {
    Int32List ints(String k) =>
        Int32List.fromList((j[k] as List).map((e) => (e as num).toInt()).toList());
    Float64List dbls(String k) => Float64List.fromList(
        (j[k] as List).map((e) => (e as num).toDouble()).toList());
    return _Tree(ints('l'), ints('r'), ints('f'), dbls('t'), dbls('p'));
  }
}
