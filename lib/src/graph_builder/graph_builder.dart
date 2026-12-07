// ignore_for_file: non_constant_identifier_names

import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'package:force_graph/src/graph_builder/data.dart';
import 'package:force_graph/src/graph_builder/distance.dart';
import 'package:force_graph/src/graph_builder/spring_embedder.dart';
import 'package:isolate_manager/isolate_manager.dart';

import 'package:material_ui/material_ui.dart';
import 'package:force_graph/force_graph.dart';

/// Lays out nodes by solving a system of distance constraints: each edge
/// specifies a target distance (derived from `similarity`) and nodes are
/// placed iteratively so that connected pairs end up at that distance.
///
/// Runs in a background isolate. Best suited for small/medium graphs where
/// precise edge lengths matter more than organic force-directed shapes.
class DistanceGraphBuilder extends ForceDirectedGraphBuilder {
  late double _tolerance;

  /// Convergence tolerance for the distance solver. Must be > 0.
  double get tolerance => _tolerance;

  set tolerance(double value) {
    assert(value > 0);
    _tolerance = value;
    parametersChanged();
  }

  /// Creates a [DistanceGraphBuilder].
  ///
  /// [minDistance]/[maxDistance] bound the rest length derived from edge
  /// similarity; [tolerance] controls solver convergence.
  DistanceGraphBuilder({
    super.minDistance,
    super.maxDistance,
    double tolerance = 1e-3,

    super.debugLogs,
  }) {
    this.tolerance = tolerance;
  }

  @override
  IsolateManager createIsolate() {
    return IsolateManager.createCustom(
      performDistanceLayoutIsolate,
      isDebug: debugLogs,
      converter: (value) {
        if (value is ImType) {
          return value.unwrap;
        }
        return value;
      },
      workerName:
          'assets/packages/force_graph/web/performDistanceLayoutIsolate',
    );
  }

  @override
  Future<void> $_performLayout(
    Iterable<ForceGraphNodeDataMap> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
    Map<String, Point<double>>? positionsToPreserve,
  ]) async {
    final inputData = <String, dynamic>{
      'nodes': nodes,
      'tolerance': tolerance,
      'minDistance': minDistance,
      if (positionsToPreserve != null)
        'positionsToPreserve': _jsonifyPoints(positionsToPreserve),
    };

    final Map result = await isolate.compute(
      ImMap.wrap(inputData),
      callback: (value) {
        if (value is Map) {
          if (value.containsKey('final')) {
            return true;
          }
          final progress = value['progress'];
          if (progress != null) {
            progressCallback?.call(progress);
            return false;
          }
        }
        return false;
      },
    );
    _positions.addAll(_dartifyPoints(result['positions']));
  }
}

/// Lays out nodes with a Fruchterman–Reingold-style force simulation:
/// repulsion between all pairs, attraction along edges, cooled over
/// [iterations] steps.
///
/// This is the default builder used by [ForceGraphController]. Runs in a
/// background isolate; [repulsion]/[attraction] scale the force strengths
/// (pass `null` for the tuned defaults).
class SpringEmbedderGraphBuilder extends ForceDirectedGraphBuilder {
  late int _iterations;
  double? _repulsion;
  double? _attraction;
  late int _correctionIterations;
  late double _correctionFactor;

  /// Number of simulation iterations performed by the isolate.
  int get iterations => _iterations;

  /// Repulsion strength multiplier, or `null` for the default.
  double? get repulsion => _repulsion;

  /// Attraction strength multiplier, or `null` for the default.
  double? get attraction => _attraction;

  /// Number of post-layout passes that nudge nodes toward their ideal edge
  /// distances.
  int get correctionIterations => _correctionIterations;

  /// How aggressively each correction pass moves nodes (0–1ish).
  double get correctionFactor => _correctionFactor;

  set iterations(int value) {
    assert(value > 0, 'iterations > 0');
    _iterations = value;
    parametersChanged();
  }

  set repulsion(double? value) {
    if (value != null) {
      assert(value > 0, 'repulsion > 0');
      assert(
        _attraction == null || value > _attraction!,
        'repulsion must be greater than attraction',
      );
    }
    _repulsion = value;
    parametersChanged();
  }

  set attraction(double? value) {
    if (value != null) {
      assert(value > 0, 'attraction > 0');
      assert(
        _repulsion == null || value < _repulsion!,
        'attraction must be less than repulsion',
      );
    }
    _attraction = value;
    parametersChanged();
  }

  set correctionIterations(int value) {
    _correctionIterations = value;
    parametersChanged();
  }

  set correctionFactor(double value) {
    assert(value > 0, 'correctionFactor > 0');
    _correctionFactor = value;
    parametersChanged();
  }

  /// Creates a [SpringEmbedderGraphBuilder].
  ///
  /// [iterations] is the number of force-simulation steps (default 800).
  /// [repulsion] must be greater than [attraction] when both are set.
  /// [correctionIterations]/[correctionFactor] enable a post-pass that
  /// improves edge-length accuracy at some cost to the organic layout.
  SpringEmbedderGraphBuilder({
    int iterations = 800,
    double? repulsion,
    double? attraction,
    int correctionIterations = 0,
    double correctionFactor = 0.01,
    super.debugLogs,
    super.maxDistance,
    super.minDistance,
  }) {
    this.iterations = iterations;
    this.repulsion = repulsion;
    this.attraction = attraction;
    this.correctionIterations = correctionIterations;
    this.correctionFactor = correctionFactor;
  }

  @override
  IsolateManager createIsolate() {
    return IsolateManager.createCustom(
      performSpringEmbedderLayoutIsolate,
      isDebug: debugLogs,
      converter: (value) {
        if (value is ImType) {
          return value.unwrap;
        }
        return value;
      },
      workerName:
          'assets/packages/force_graph/web/performSpringEmbedderLayoutIsolate',
    );
  }

  @override
  Future<void> $_performLayout(
    Iterable<ForceGraphNodeDataMap> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
    Map<String, Point<double>>? positionsToPreserve,
  ]) async {
    final inputData = <String, dynamic>{
      'nodes': nodes,
      'width': size.width,
      'height': size.height,
      'iterations': iterations,
      'repulsion': repulsion ?? -1,
      'attraction': attraction ?? -1,
      'correctionIterations': correctionIterations,
      'correctionFactor': correctionFactor,
      if (positionsToPreserve != null)
        'positionsToPreserve': _jsonifyPoints(positionsToPreserve),
    };

    final Map result = await isolate.compute(
      ImMap.wrap(inputData),
      callback: (value) {
        if (value is Map) {
          if (value.containsKey('final')) {
            return true;
          }
          final progress = value['progress'];
          if (progress is num) {
            progressCallback?.call(progress.toInt());
            return false;
          }
        }
        return false;
      },
    );
    _positions.addAll(_dartifyPoints(result['positions']));
  }

  @override
  int? get totalStep => iterations + correctionIterations;
}

/// Arranges nodes into horizontal levels sorted by connectivity (most
/// connected nodes on top), with a slight vertical zigzag for readability.
///
/// This is a static layered layout — edges influence ordering only through
/// node degree, not through force simulation.
class HierarchicalGraphBuilder extends ForceDirectedGraphBuilder {
  /// Horizontal spacing between nodes in the same level.
  final double horizontalSpacing;

  /// Vertical spacing between hierarchy levels.
  final double verticalSpacing;

  /// Reserved for future use; levels are currently sized automatically as
  /// `round(sqrt(nodeCount))`.
  final int? maxNodesPerLevel;

  HierarchicalGraphBuilder({
    this.horizontalSpacing = 100,
    this.verticalSpacing = 100,
    this.maxNodesPerLevel,
    super.debugLogs,
    super.minDistance,
    super.maxDistance,
  });

  @override
  Future<void> $_performLayout(
    Iterable<ForceGraphNodeDataMap> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
    Map<String, Point<double>>? positionsToPreserve,
  ]) async {
    // Convert list to ForceGraphNodeData-like map (id + edges)
    final nodeList = nodes.toList();

    // Compute total degree (both outgoing and incoming) of each node.
    final degreeMap = <String, int>{for (final node in nodeList) node.id: 0};
    for (final node in nodeList) {
      for (final edge in node.edges) {
        if (degreeMap.containsKey(edge.source)) {
          degreeMap[edge.source] = degreeMap[edge.source]! + 1;
        }
        if (edge.target != edge.source && degreeMap.containsKey(edge.target)) {
          degreeMap[edge.target] = degreeMap[edge.target]! + 1;
        }
      }
    }

    // Sort nodes by degree descending (most connected first)
    nodeList.sort(
      (a, b) => (degreeMap[b['id']] ?? 0).compareTo(degreeMap[a['id']] ?? 0),
    );

    // Determine number of levels
    int totalNodes = nodeList.length;
    if (totalNodes == 0) {
      _positions.clear();
      progressCallback?.call(100);
      return;
    }
    int levelCount = max(1, sqrt(totalNodes).round());

    // Assign nodes to levels (top-heavy)
    final levels = <int, List<Map>>{};
    for (int i = 0; i < totalNodes; i++) {
      int level = min(levelCount - 1, (i / (totalNodes / levelCount)).floor());
      levels.putIfAbsent(level, () => []).add(nodeList[i]);
    }

    // Layout parameters
    double startY = size.height / 2 - (levels.length - 1) * verticalSpacing / 2;

    _positions.clear();
    int processed = 0;
    final double verticalVariation =
        verticalSpacing * 0.05; // how strong the zigzag is

    // Assign positions
    for (int l = 0; l < levels.length; l++) {
      final nodesAtLevel = levels[l]!;
      final levelY = startY + l * verticalSpacing;
      final levelWidth = (nodesAtLevel.length - 1) * horizontalSpacing;
      final startX = size.width / 2 - levelWidth / 2;

      for (int i = 0; i < nodesAtLevel.length; i++) {
        final node = nodesAtLevel[i];
        final x = startX + i * horizontalSpacing;
        // Alternate above and below the baseline
        final isEven = i.isEven;
        final y = levelY + (isEven ? -verticalVariation : verticalVariation);

        _positions[node['id']] = Point(x, y);
        processed++;
        progressCallback?.call(((processed / totalNodes) * 100).round());
      }
    }

    // Final progress signal
    progressCallback?.call(100);
  }
}

/// Places nodes evenly on a circle centered in the canvas. Graphs with more
/// than 24 nodes use two concentric rings (inner ring gets ~35% of nodes).
class CircularGraphBuilder extends ForceDirectedGraphBuilder {
  /// Radius of the circle in screen coordinates. If null, computed from canvas size.
  final double? radius;

  CircularGraphBuilder({
    this.radius,
    super.debugLogs,
    super.minDistance,
    super.maxDistance,
  });

  @override
  Future<void> $_performLayout(
    Iterable<ForceGraphNodeDataMap> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
    Map<String, Point<double>>? positionsToPreserve,
  ]) async {
    final nodeList = nodes.toList();
    final totalNodes = nodeList.length;
    if (totalNodes == 0) return;

    final center = Point<double>(size.width / 2, size.height / 2);
    final baseRadius = radius ?? (min(size.width, size.height) * 0.35);

    _positions.clear();

    if (totalNodes <= 24) {
      for (int i = 0; i < totalNodes; i++) {
        final angle = (2 * pi * i) / totalNodes - (pi / 2);
        final x = center.x + baseRadius * cos(angle);
        final y = center.y + baseRadius * sin(angle);
        _positions[nodeList[i]['id'] as String] = Point(x, y);
        progressCallback?.call(((i + 1) / totalNodes * 100).round());
      }
    } else {
      final innerCount = (totalNodes * 0.35).round();
      final outerCount = totalNodes - innerCount;
      final innerRadius = baseRadius * 0.55;
      final outerRadius = baseRadius;

      for (int i = 0; i < innerCount; i++) {
        final angle = (2 * pi * i) / innerCount - (pi / 2);
        final x = center.x + innerRadius * cos(angle);
        final y = center.y + innerRadius * sin(angle);
        _positions[nodeList[i]['id'] as String] = Point(x, y);
        progressCallback?.call(((i + 1) / totalNodes * 100).round());
      }

      for (int i = 0; i < outerCount; i++) {
        final angle = (2 * pi * i) / outerCount - (pi / 2);
        final x = center.x + outerRadius * cos(angle);
        final y = center.y + outerRadius * sin(angle);
        _positions[nodeList[innerCount + i]['id'] as String] = Point(x, y);
        progressCallback?.call(
          ((innerCount + i + 1) / totalNodes * 100).round(),
        );
      }
    }

    progressCallback?.call(100);
  }
}

Map<String, Map<String, double>> _jsonifyPoints(
  Map<String, Point<double>> points,
) {
  final result = <String, Map<String, double>>{};
  for (final e in points.entries) {
    final iD = e.key;
    final value = e.value;
    result[iD] = value.toMap();
  }
  return result;
}

Map<String, Point<double>> _dartifyPoints(Map points) {
  final result = <String, Point<double>>{};
  for (final e in points.entries) {
    final iD = e.key as String;
    final value = e.value as Map;
    result[iD] = Point(value['x'], value['y']);
  }
  return result;
}

/// Base class for graph layout algorithms.
///
/// A builder receives the raw [ForceGraphNodeData] list plus the canvas
/// [Size] (in screen pixels) and produces a `Map<ForceGraphNodeData,
/// Vector2>` of world-space positions via [getNodes]. Subclasses implement
/// [$_performLayout]; the heavy variants run inside an isolate managed by
/// [isolate].
///
/// Built-in implementations: [SpringEmbedderGraphBuilder] (default),
/// [DistanceGraphBuilder], [HierarchicalGraphBuilder],
/// [CircularGraphBuilder]. Subclass this to add custom layouts.
abstract class ForceDirectedGraphBuilder {
  final Map<String, Point<double>> _positions = {};

  /// All edges collected from the last layout input, in declaration order.
  /// Deduplicated by edge ID.
  final List<ForceGraphEdgeData> edges = [];
  final List<ForceGraphNodeData> _nodes = [];

  //TODO: implement
  bool ensureReady(double dt, ForceGraphController controller) => true;

  double? _minDistance;
  double? _maxDistance;

  /// Minimum rest distance (screen pixels) between connected nodes, derived
  /// from edge similarity. Set automatically from node radii when not
  /// provided explicitly.
  double get minDistance => _minDistance!;

  /// Maximum rest distance (screen pixels) between connected nodes.
  double get maxDistance => _maxDistance!;
  set minDistance(double value) {
    assert(value > 0);
    assert(_maxDistance == null || value < _maxDistance!);
    _minDistance = value;
    _hasExplicitMinDistance = true;
    parametersChanged();
  }

  set maxDistance(double value) {
    assert(_minDistance == null || value > _minDistance!);
    _maxDistance = value;
    _hasExplicitMaxDistance = true;
    parametersChanged();
  }

  /// Total number of progress steps the layout will report, or `null` when
  /// the builder does not support progress reporting.
  int? get totalStep => null;

  /// Whether to print isolate/layout debug logs.
  final bool debugLogs;

  Size? _size;

  bool _parametersChanged = false;

  void parametersChanged() {
    _parametersChanged = true;
  }

  bool _hasExplicitMinDistance;
  bool _hasExplicitMaxDistance;

  /// Creates a builder. [minDistance]/[maxDistance] optionally bound the
  /// edge rest lengths; when omitted they are derived automatically.
  ForceDirectedGraphBuilder({
    this.debugLogs = false,
    double? minDistance,
    double? maxDistance,
  }) : _hasExplicitMinDistance = minDistance != null,
       _hasExplicitMaxDistance = maxDistance != null {
    if (minDistance != null) {
      this.minDistance = minDistance;
    }

    if (maxDistance != null) {
      this.maxDistance = maxDistance;
    }
  }

  IsolateManager? _isolate;

  IsolateManager get isolate => _isolate ??= createIsolate();

  /// Whether [minDistance] was explicitly provided (and therefore survives
  /// [_clear]).
  bool get hasMinDistance => _minDistance != null;

  IsolateManager createIsolate() => throw UnimplementedError();

  /// Stops the layout isolate, if running.
  FutureOr<void> stop() async {
    await _isolate?.stop();
    _isolate = null;
  }

  Future<void> $_performLayout(
    Iterable<ForceGraphNodeDataMap> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
    Map<String, Point<double>>? positionsToPreserve,
  ]);

  double _calculateMaxDistance(
    double minDistance,
    int nodeCount,
    double width,
    double height,
  ) {
    double baseDistance = minDistance * (1 + 0.5 * sqrt(max(1, nodeCount)));
    double maxAllowed = min(width, height) * 0.45;
    return max(minDistance * 2.0, min(baseDistance, maxAllowed));
  }

  void _ensureDistanceBounds(Iterable<ForceGraphNodeData> nodes, Size size) {
    if (_minDistance == null) {
      double maxRadius = 16.0;
      for (final n in nodes) {
        if (n.radius > maxRadius) maxRadius = n.radius;
      }
      double autoMin = max(85.0, maxRadius * 3.5);
      if (_maxDistance != null && autoMin >= _maxDistance!) {
        autoMin = max(1.0, _maxDistance! * 0.5);
      }
      _minDistance = autoMin;
    }
    _maxDistance ??= _calculateMaxDistance(
      minDistance,
      nodes.length,
      size.width,
      size.height,
    );
  }

  /// Computes positions for [nodes] on a canvas of [size].
  ///
  /// [progressCallback] receives step indices (0..totalStep) as the layout
  /// advances. Any previously computed positions are discarded.
  Future<void> performLayout(
    Iterable<ForceGraphNodeData> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
  ]) async {
    try {
      _clear();
      _nodes.addAll(nodes);
      _ensureDistanceBounds(nodes, size);

      await $_performLayout(_nodesToMap(nodes), size, progressCallback);
      _size = size;
      _parametersChanged = false;
    } catch (e) {
      debugPrint('Error during layout: $e');
      rethrow;
    } finally {
      await stop();
    }
  }

  /// Incrementally lays out additional [nodes], preserving the positions of
  /// nodes from previous calls when the canvas size and parameters are
  /// unchanged. Falls back to a full [performLayout] otherwise.
  Future<void> loadMore(
    Iterable<ForceGraphNodeData> nodes,
    Size size, [
    ValueChanged<int>? progressCallback,
  ]) async {
    if (nodes.isEmpty) {
      return;
    }
    if (_size != size) {
      _parametersChanged = true;
    }
    if (_parametersChanged) {
      // Relayout everything so edges between existing and new nodes are kept.
      return performLayout([..._nodes, ...nodes], size, progressCallback);
    }
    final positionsToPreserve = Map.of(_positions);
    _positions.clear();
    edges.clear();
    _nodes.addAll(nodes);
    _ensureDistanceBounds(_nodes, size);
    try {
      await $_performLayout(
        _nodesToMap(_nodes),
        size,
        progressCallback,
        positionsToPreserve,
      );
      _size = size;
    } finally {
      await stop();
    }
  }

  void _clear() {
    _positions.clear();
    edges.clear();
    _nodes.clear();
    if (!_hasExplicitMinDistance) {
      _minDistance = null;
    }
    if (!_hasExplicitMaxDistance) {
      _maxDistance = null;
    }
  }

  /// Returns the computed positions keyed by their [ForceGraphNodeData].
  /// Nodes missing a computed position get a deterministic pseudo-random
  /// position near the canvas center.
  Map<ForceGraphNodeData, Vector2> getNodes() {
    final result = <ForceGraphNodeData, Vector2>{};
    final rand = Random(42);
    final fallbackCenter = Point<double>(
      (_size?.width ?? 600) / 2,
      (_size?.height ?? 600) / 2,
    );
    for (final node in _nodes) {
      var position = _positions[node.iD];
      if (position == null) {
        final angle = rand.nextDouble() * 2 * pi;
        final r =
            (hasMinDistance ? minDistance : 1.0) *
            (2.0 + rand.nextDouble() * 2.0);
        position = Point(
          fallbackCenter.x + r * cos(angle),
          fallbackCenter.y + r * sin(angle),
        );
        _positions[node.iD] = position;
      }
      result[node] = position.toVector2();
    }
    return UnmodifiableMapView(result);
  }

  // double _similarityToDistance(double sim) {
  //   sim = sim.clamp(0.0, 1.0);
  //   final distance =
  //       minDistance + (maxDistance - minDistance) * pow(1.0 - sim, 2.0);
  //   return distance;
  // }

  double _similarityToDistance(double sim) {
    sim = sim.clamp(0.0, 1.0);
    const double logBase = 5.0;
    final normalized = 1.0 - (log(1.0 + sim * (logBase - 1.0)) / log(logBase));
    return minDistance + (maxDistance - minDistance) * normalized;
  }

  ForceGraphEdgeDataMap _edgeToMap(ForceGraphEdgeData edge) {
    return {
      'source': edge.source,
      'target': edge.target,
      'distance': _similarityToDistance(edge.similarity),
    };
  }

  List<ForceGraphNodeDataMap> _nodesToMap(Iterable<ForceGraphNodeData> nodes) {
    final nodesJSON = <Map>[];
    final seenEdgeIDs = <int>{};
    for (final node in nodes) {
      final edgesJSON = <Map>[];
      for (final edge in node.edges) {
        // Deduplicate edges: the same pair may be declared on multiple nodes
        // or in both directions, which would otherwise create duplicate
        // physics joints and double-counted attraction forces.
        if (seenEdgeIDs.add(edge.iD)) {
          edges.add(edge);
          edgesJSON.add(_edgeToMap(edge));
        }
      }
      nodesJSON.add({'id': node.iD, 'radius': node.radius, 'edges': edgesJSON});
    }
    return nodesJSON;
  }
}

extension on Point<double> {
  Vector2 toVector2() {
    return Vector2(x, y);
  }
}
