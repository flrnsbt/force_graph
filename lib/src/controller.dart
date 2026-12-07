// ignore_for_file: non_constant_identifier_names

import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:force_graph/src/data.dart';
import 'package:force_graph/src/extension.dart';
import 'package:force_graph/src/graph_builder/graph_builder.dart';
import 'package:forge2d/forge2d.dart';

/// Controls a [ForceGraphWidget]'s physics world, layout, selection, hover
/// state, and viewport.
///
/// Create one per graph, pass [nodes] for the initial data set, then either
/// let the default [SpringEmbedderGraphBuilder] compute positions or supply
/// a custom [graphBuilder] (e.g. [CircularGraphBuilder],
/// [HierarchicalGraphBuilder], [DistanceGraphBuilder]).
///
/// The controller is a [ChangeNotifier]; the widget listens to it and
/// repaints every simulation step. Use [loadDataFrom] to replace the data,
/// [addNode]/[addEdge] for incremental updates, and the selection/hover
/// listener registries for callbacks.
class ForceGraphController extends ChangeNotifier {
  /// Controls pan/zoom of the graph viewport. See [ViewportController].
  final ViewportController viewportController;

  final List<ForceGraphNodeData> _rawData = [];

  bool _enableNodesAutoMove;

  /// Whether experimental auto-move (random drift impulses) is enabled.
  bool get enableNodesAutoMove => _enableNodesAutoMove;

  set enableNodesAutoMove(bool value) {
    if (_enableNodesAutoMove != value) {
      _enableNodesAutoMove = value;
      for (final node in _nodes.values) {
        node.enableAutoMove = value;
      }
      notifyListeners();
    }
  }

  final bool animateBorders;
  final bool animateBorderOnlyIfSelected;
  final Duration animateBordersDuration;

  final bool enableAutoCenterOnNodeSelection;

  final bool staticNodes;

  final bool uniformEdgeWeight;

  final bool enableSelection;

  final bool disableHoverOnHiddenComponents;

  final Duration hoverEnterDebounceDuration;
  final Duration hoverExitDebounceDuration;

  final double? nodeMinimumSpacing;

  final double? nodeDragMaxForce;
  final double nodeDragDamping;

  final LinkedHashSet<String> _selectedNodeIds = LinkedHashSet();

  final double jointDamping;
  final double jointFrequency;

  final bool removeNodeCascade;

  double _nodeLinearDamping = 3.5;

  double get nodeLinearDamping => _nodeLinearDamping;

  set nodeLinearDamping(double value) {
    if (_nodeLinearDamping != value) {
      _nodeLinearDamping = value;
      for (final node in _nodes.values) {
        node.body.linearDamping = value;
      }
    }
  }

  NodeLabelVisibility nodeLabelVisibility;

  /// Creates a controller.
  ///
  /// [nodes] is the initial data set. Layout and viewport parameters
  /// ([scale], [minZoom], [maxZoom], [initialZoom]) tune the initial view;
  /// [graphBuilder] selects the layout algorithm (defaults to
  /// [SpringEmbedderGraphBuilder]).
  ///
  /// Interaction flags: [enableSelection] (tap/drag selection),
  /// [staticNodes] (all nodes pinned), [enableNodesAutoMove] (experimental
  /// drift), [uniformEdgeWeight] (ignore per-edge weight when drawing),
  /// [removeNodeCascade] (remove orphaned neighbors recursively).
  ///
  /// Appearance: [nodeLabelVisibility], [edgeHighlightColor],
  /// [nodeHiddenOpacity]/[edgeHiddenOpacity] (dimmed alpha when another
  /// node is selected), [animateBorders]/[animateBorderOnlyIfSelected]/
  /// [animateBordersDuration] (animated selection rings).
  ///
  /// Physics: [nodeLinearDamping], [nodeDragDamping], [nodeDragMaxForce],
  /// [nodeMinimumSpacing] (extra collision radius), [jointDamping],
  /// [jointFrequency] (spring stiffness of edges).
  ForceGraphController({
    bool graphBuilderDebugLogs = kDebugMode,
    this.enableSelection = true,
    this.animateBorders = false,
    this.animateBorderOnlyIfSelected = false,
    this.animateBordersDuration = const Duration(milliseconds: 5000),
    double nodeLinearDamping = 3.5,
    this.nodeDragMaxForce,
    this.staticNodes = false,
    this.nodeDragDamping = 1,
    this.nodeMinimumSpacing = 0,
    this.removeNodeCascade = true,
    List<ForceGraphNodeData> nodes = const [],
    bool enableNodesAutoMove = false, // experimental
    this.maxSelection = 1,
    this.jointDamping = 1,
    this.jointFrequency = 1,
    this.uniformEdgeWeight = false,
    ForceDirectedGraphBuilder? graphBuilder,
    this.enableAutoCenterOnNodeSelection = true,
    Color? edgeHighlightColor,
    this.edgeHightlightColor,
    this.edgeHiddenOpacity,
    this.nodeHiddenOpacity,
    this.disableHoverOnHiddenComponents = true,
    this.nodeLabelVisibility = NodeLabelVisibility.hoveredOrSelected,
    this.hoverEnterDebounceDuration = const Duration(milliseconds: 10),
    this.hoverExitDebounceDuration = const Duration(milliseconds: 200),
    double scale = 10,
    double minZoom = 0.1,
    double maxZoom = 2,
    double? initialZoom,
  }) : _edgeHighlightColor = edgeHighlightColor ?? edgeHightlightColor,
       _enableNodesAutoMove = enableNodesAutoMove,
       viewportController = ViewportController(
         zoom: initialZoom,
         scale: scale,
         minZoom: minZoom,
         maxZoom: maxZoom,
       ),
       _nodeLinearDamping = nodeLinearDamping,
       _graphBuilder =
           graphBuilder ??
           SpringEmbedderGraphBuilder(
             debugLogs: graphBuilderDebugLogs,
             iterations: 800,
             repulsion: 10,
             attraction: 0.1,
           ) {
    world.destroyListener = _DestroyListener(this);
    // world.setContactListener(_ContactListener(this));
    if (nodes.isNotEmpty) {
      _rawData.addAll(nodes);
    }
  }

  /// Maximum number of simultaneously selectable nodes. `null` for
  /// unlimited. Defaults to 1.
  int? maxSelection = 1;

  /// Re-centers the viewport on the graph's bounding box.
  ///
  /// When [adjustZoom] is true the zoom is also fitted so the whole graph
  /// occupies ~85% of the canvas.
  void recenter([bool adjustZoom = true]) {
    double minX = double.maxFinite;
    double minY = double.maxFinite;
    double maxX = -double.maxFinite;
    double maxY = -double.maxFinite;
    for (final node in _nodes.values) {
      final pos =
          node.position.toOffset() *
          viewportController.zoom *
          viewportController.scale;
      minX = min(minX, pos.dx);
      minY = min(minY, pos.dy);
      maxX = max(maxX, pos.dx);
      maxY = max(maxY, pos.dy);
    }

    if (minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite) {
      final rect = Rect.fromLTRB(minX, minY, maxX, maxY);
      final shift = viewportController.screenCenter - rect.center;
      viewportController.setPan(shift);

      if (adjustZoom && (rect.width > 0 || rect.height > 0)) {
        final currentCanvasSize = viewportController.screenSize * 0.85;

        final double m;
        if (rect.width > 0 && rect.height > 0) {
          m = min(
            currentCanvasSize.width / rect.width,
            currentCanvasSize.height / rect.height,
          );
        } else if (rect.width > 0) {
          m = currentCanvasSize.width / rect.width;
        } else {
          m = currentCanvasSize.height / rect.height;
        }
        if (m.isFinite && m > 0) {
          viewportController.multiplyZoom(m, animationDuration: Duration.zero);
        }
      }
    }
  }

  void _onSizeSet() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _init();
    });
  }

  Ticker? _ticker;

  Body? _ground;

  Ticker get ticker => _ticker!;

  Body get ground {
    if (_ground == null) {
      final bodyDef = BodyDef()..type = BodyType.static;
      _ground = world.createBody(bodyDef);
    }
    return _ground!;
  }

  void initWorld(TickerProvider vsync) {
    disposeTicker();
    _elapsedMicros = 0;

    scheduleMicrotask(() {
      if (_disposed) return;
      if (vsync is State && !(vsync as State).mounted) return;

      final newTicker = vsync.createTicker(_stepWorld);
      _ticker = newTicker;

      if (isReady) {
        _startTicker();
      }
    });
  }

  void _startTicker() {
    if (_ticker != null && !_ticker!.isActive) {
      _ticker!.start();
    }
  }

  int _elapsedMicros = 0;
  bool _disposed = false;
  int _initGeneration = 0;

  bool _isReady = false;

  /// Whether the initial data has been loaded and the graph is interactive.
  bool get isReady => _isReady;

  bool _isLoading = false;

  /// Whether a layout/load is currently in progress.
  bool get isLoading => _isLoading;

  void _isReadyCallback() {
    recenter();
  }

  void _stepWorld(Duration elapsed) {
    if (_disposed || !viewportController.hasSize) return;

    final newElapsed = elapsed.inMicroseconds;
    final rawDt =
        (newElapsed - _elapsedMicros) / Duration.microsecondsPerSecond;
    _elapsedMicros = newElapsed;
    // Guard against negative dt on ticker restart or large spikes after pause.
    final dt = rawDt <= 0 ? (1.0 / 60.0) : min(rawDt, 0.1);

    world.stepDt(dt);
    viewportController.update(dt);
    for (final node in _nodes.values) {
      node.update(dt, newElapsed);
    }

    if (!_isReady) {
      if (_graphBuilder.ensureReady(dt, this)) {
        _isReady = true;
        _isReadyCallback();
        notifyListeners();
      }
    } else {
      notifyListeners();
    }
  }

  void clearNodeForces() {
    for (final node in _nodes.values) {
      node.body.clearForces();
    }
  }

  void stopNodesAutoMove() {
    _enableNodesAutoMove = false;
    for (final node in _nodes.values) {
      node.enableAutoMove = false;
    }
    notifyListeners();
  }

  /// Selects [nodeID] and, unless [animateToCenter] is false, animates the
  /// viewport so the node moves to the screen center.
  void selectNode(String nodeID, {bool animateToCenter = true}) {
    final node = getNode(nodeID);
    node.selected = true;
    if (animateToCenter) {
      node._animateCenter();
    }
  }

  /// Pans the viewport so [nodeID] is centered and optionally zooms to
  /// [zoom] (defaults to the midpoint of the zoom range). Zoom only
  /// increases unless [force] is true.
  Future<void> zoomOnNode(
    String nodeID, {
    double? zoom,
    bool force = false,
    Curve curve = Curves.linear,

    Duration? animationDuration,
  }) async {
    zoom ??= (viewportController.maxZoom + viewportController.minZoom) / 2;
    final node = getNode(nodeID);
    final pos =
        node.position.toOffset() *
        viewportController.zoom *
        viewportController.scale;
    final shift = viewportController.screenCenter - pos;
    viewportController.setPan(shift);
    if (zoom > viewportController.zoom || force) {
      await viewportController.applyZoom(
        zoom,
        force: force,
        curve: curve,
        animationDuration: animationDuration,
      );
    }
  }

  /// Deselects [nodeID].
  void unselectNode(String nodeID) {
    final node = getNode(nodeID);
    node.selected = false;
  }

  /// Toggles the selection state of [nodeID], animating to center when the
  /// node becomes selected (unless [animateToCenterOnSelect] is false).
  void toggleSelectNode(String nodeID, {bool animateToCenterOnSelect = true}) {
    final node = getNode(nodeID);
    node.selected = !node.selected;
    if (animateToCenterOnSelect && node.selected) {
      node._animateCenter();
    }
  }

  /// Selects every node in [nodeIDs] without animating.
  void selectNodes(Iterable<String> nodeIDs) {
    for (final nodeID in nodeIDs) {
      selectNode(nodeID, animateToCenter: false);
    }
  }

  /// Toggles the selection state of every node in [nodeIDs] without
  /// animating.
  void toggleSelectNodes(Iterable<String> nodeIDs) {
    for (final nodeID in nodeIDs) {
      toggleSelectNode(nodeID, animateToCenterOnSelect: false);
    }
  }

  /// Deselects every node in [nodeIDs].
  void unselectNodes(Iterable<String> nodeIDs) {
    for (final nodeID in nodeIDs) {
      final node = getNode(nodeID);
      node.selected = false;
    }
  }

  /// Selects every node in the graph.
  void selectAllNodes() {
    for (final node in _nodes.values) {
      node.selected = true;
    }
  }

  /// Deselects every node in the graph.
  void unselectAllNodes() {
    for (final node in _nodes.values) {
      node.selected = false;
    }
  }

  /// Animates the viewport so [nodeID] moves to the screen center.
  void focusNode(String nodeID) {
    final node = getNode(nodeID);
    node._animateCenter();
  }

  /// Returns the node with [nodeID]. Throws if no such node exists; use
  /// [getNodeOrNull] for a nullable variant.
  ForceGraphNode getNode(String nodeID) {
    final node = getNodeOrNull(nodeID);
    if (node == null) {
      throw 'Node $nodeID not found';
    }
    return node;
  }

  /// Returns the node with [nodeID], or `null` if it does not exist.
  ForceGraphNode? getNodeOrNull(String nodeID) {
    return _nodes[nodeID];
  }

  /// Removes [nodeID] and its edges from the graph.
  ///
  /// When [removeNodeCascade] is enabled (the default), neighboring nodes
  /// left without any edges are removed recursively. Otherwise, each
  /// orphaned neighbor is re-connected to its closest remaining neighbor
  /// with a new edge whose similarity is the product of the two removed
  /// edges' similarities.
  ///
  /// Returns the IDs of all removed nodes. Throws if the node does not
  /// exist or is not [ForceGraphNodeData.removable].
  Set<String> removeNode(String nodeID) {
    final node = _nodes[nodeID];
    if (node == null) {
      throw 'Node $nodeID not found';
    }

    if (!node.data.removable) {
      throw 'Node $nodeID is not removable';
    }
    final removedNodeIDs = <String>{};

    final body = node.body;
    if (_mouseJoint != null && _mouseJoint!.bodyB == body) {
      stopDragging();
    }

    final connectedNodes = <ForceGraphNode>{};
    final edges = <int, ForceGraphEdgeData>{};
    for (final joint in List.of(node.body.joints)) {
      final otherBody = joint.otherBody(body);
      final otherUserData = otherBody.userData;
      if (otherUserData is! ForceGraphNodeData) continue;
      final otherNode = _nodes[otherUserData.iD];
      if (otherNode == null) continue;
      connectedNodes.add(otherNode);
      final int edgeID = ForceGraphEdgeData.getID(nodeID, otherUserData.iD);
      final existingEdge = _joints[edgeID];
      if (existingEdge != null) {
        edges[edgeID] = existingEdge.data;
      }
    }

    if ($_hoveredNodeID == nodeID) {
      hoverNode(null, programatical: true);
    }
    if ($_hoveredEdgeID != null && edges.containsKey($_hoveredEdgeID)) {
      hoverEdge(null, programatical: true);
    }

    _nodes.remove(nodeID);
    _removeRawNodeData(nodeID);

    world.destroyBody(body);
    if (node.selected) {
      node.selected = false;
    }
    removedNodeIDs.add(nodeID);

    final connectableNodes = [
      for (final neighbor in connectedNodes)
        if (neighbor.body.joints.isNotEmpty) neighbor,
    ];

    for (final neighbor in connectedNodes) {
      if (!_nodes.containsKey(neighbor.iD) || neighbor.body.joints.isNotEmpty) {
        continue;
      }
      if (removeNodeCascade) {
        if (neighbor.data.removable) {
          removedNodeIDs.addAll(removeNode(neighbor.iD));
        }
      } else {
        final oldEdge = edges[ForceGraphEdgeData.getID(nodeID, neighbor.iD)];
        final closestNode = _getClosestNode(neighbor, connectableNodes);
        if (closestNode != null && oldEdge != null) {
          final jointDef = DistanceJointDef()
            ..initialize(
              neighbor.body,
              closestNode.body,
              neighbor.body.position,
              closestNode.position,
            )
            ..frequencyHz = jointFrequency
            ..dampingRatio = jointDamping;
          final oldClosestNodeEdge =
              edges[ForceGraphEdgeData.getID(nodeID, closestNode.iD)];
          final double similarity = oldClosestNodeEdge != null
              ? oldEdge.similarity * oldClosestNodeEdge.similarity
              : oldEdge.similarity;
          final weight = oldClosestNodeEdge != null
              ? min(oldEdge.weight, oldClosestNodeEdge.weight)
              : oldEdge.weight;
          final data = oldEdge.copyWith(
            source: neighbor.iD,
            target: closestNode.iD,
            similarity: similarity,
            weight: weight,
          );
          jointDef.userData = data;
          final joint = DistanceJoint(jointDef);
          final edge = ForceGraphEdge(joint, data, this);
          _joints[data.iD] = edge;
          world.createJoint(joint);
          _appendEdgeToNodeData(neighbor, data);
        } else if (neighbor.data.removable) {
          if ($_hoveredNodeID == neighbor.iD) {
            hoverNode(null, programatical: true);
          }
          _nodes.remove(neighbor.iD);
          _removeRawNodeData(neighbor.iD);
          try {
            world.destroyBody(neighbor.body);
          } catch (_) {}
          if (neighbor.selected) {
            neighbor.selected = false;
          }
          removedNodeIDs.add(neighbor.iD);
        }
      }
    }

    notifyListeners();
    return removedNodeIDs;
  }

  void _removeRawNodeData(String nodeID) {
    _rawData.removeWhere((n) => n.iD == nodeID);
    for (int i = 0; i < _rawData.length; i++) {
      final n = _rawData[i];
      if (n.edges.any((e) => e.source == nodeID || e.target == nodeID)) {
        final filtered = n.edges
            .where((e) => e.source != nodeID && e.target != nodeID)
            .toList();
        _rawData[i] = n.copyWith(edges: filtered);
      }
    }
  }

  void _appendEdgeToNodeData(
    ForceGraphNode nodeA,
    ForceGraphEdgeData edgeData,
  ) {
    final edgeID = edgeData.iD;
    if (!nodeA.data.edges.any((e) => e.iD == edgeID)) {
      try {
        nodeA.data.edges.add(edgeData);
      } on UnsupportedError {
        nodeA.body.userData = nodeA.data.copyWith(
          edges: [...nodeA.data.edges, edgeData],
        );
      }
    }
    final rawIdx = _rawData.indexWhere((n) => n.iD == edgeData.source);
    if (rawIdx != -1) {
      final rawNode = _rawData[rawIdx];
      if (!rawNode.edges.any((e) => e.iD == edgeID)) {
        try {
          rawNode.edges.add(edgeData);
        } on UnsupportedError {
          _rawData[rawIdx] = rawNode.copyWith(
            edges: [...rawNode.edges, edgeData],
          );
        }
      }
    }
  }

  ForceGraphNode? _getClosestNode(
    ForceGraphNode node,
    Iterable<ForceGraphNode> connectedNodes,
  ) {
    double minDist = double.maxFinite;
    ForceGraphNode? closestBody;
    for (final otherNode in connectedNodes) {
      if (otherNode == node) continue;
      final dist = node.position.distanceTo(otherNode.position);
      if (dist < minDist) {
        minDist = dist;
        closestBody = otherNode;
      }
    }
    return closestBody;
  }

  Future<void> _init({bool notifyReadyStatusChange = true}) async {
    if (_disposed) return;
    final generation = ++_initGeneration;
    final currentCompleter = _completer;
    try {
      clear();
      _error = null;
      _ticker?.stop();
      _elapsedMicros = 0;
      _loadingProgressStep = 0;
      _loadingTotalStep = _graphBuilder.totalStep;

      if (_rawData.isNotEmpty) {
        final data = <ForceGraphNodeData>[];
        for (final d in _rawData) {
          data.add(d.deepCopy());
        }
        _isReady = false;
        _isLoading = true;
        if (notifyReadyStatusChange) {
          notifyListeners();
        }
        final processedNodes = await _performLayout(data);
        if (_disposed || generation != _initGeneration) return;
        await _loadData(processedNodes);
        if (_disposed || generation != _initGeneration) return;
        _startTicker();
      } else {
        _isReady = true;
        _startTicker();
      }
      if (currentCompleter != null && !currentCompleter.isCompleted) {
        currentCompleter.complete();
      }
    } catch (e) {
      if (_disposed || generation != _initGeneration) return;
      _error = e;
      if (currentCompleter != null && !currentCompleter.isCompleted) {
        currentCompleter.completeError(e);
      }
    } finally {
      if (!_disposed && generation == _initGeneration) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// The error that occurred during the last [loadDataFrom]/layout, if any.
  Object? _error;
  Object? get error => _error;

  int _loadingProgressStep = 0;

  /// Last completed layout step reported by the graph builder.
  int get loadingProgressStep => _loadingProgressStep;

  int? _loadingTotalStep = 0;

  /// Total number of layout steps reported by the graph builder, or `null`
  /// when the builder does not report progress.
  int? get loadingTotalStep => _loadingTotalStep;

  /// Fractional loading progress in `[0, 1]`, or `null` when the builder
  /// does not report progress.
  double? get loadingProgress {
    if (_loadingTotalStep == null) return null;
    return _loadingProgressStep / _loadingTotalStep!;
  }

  /// Re-runs the layout with the current data and builder.
  Future<void> reload() {
    if (!viewportController.hasSize) {
      return Future.value();
    }
    return _init();
  }

  ForceGraphNode? findBodyAt(Vector2? worldPoint, {double? touchTolerance}) {
    if (worldPoint == null) return null;
    ForceGraphNode? bestNode;
    double bestDist = double.maxFinite;
    final zoomScale = viewportController.scale * viewportController.zoom;
    final tolerance =
        touchTolerance ?? (zoomScale > 0 ? (12.0 / zoomScale) : 4.0);

    for (final node in _nodes.values) {
      final fixture = node.body.fixtures.firstOrNull;
      if (fixture != null && fixture.testPoint(worldPoint)) {
        return node;
      }
      final dist = (node.position - worldPoint).length;
      if (dist <= node.radius + tolerance && dist < bestDist) {
        bestDist = dist;
        bestNode = node;
      }
    }
    return bestNode;
  }

  ForceGraphEdge? findJointAt(Vector2? mouseWorldPosition) {
    if (mouseWorldPosition == null) return null;
    final zoomScale = viewportController.scale * viewportController.zoom;
    final thickness = zoomScale > 0 ? (7.5 / zoomScale) : 7.5;
    for (final j in joints) {
      final anchorA = j.joint.anchorA;
      final anchorB = j.joint.anchorB;

      final start = anchorA;
      final end = anchorB;

      if (_pointNearLine(mouseWorldPosition, start, end, thickness)) {
        return j;
      }
    }
    return null;
  }

  bool _pointNearLine(Vector2 p, Vector2 a, Vector2 b, double maxDist) {
    final ap = p - a;
    final ab = b - a;
    final abLen = ab.length;
    if (abLen <= 0) return false;
    final proj = ap.dot(ab) / abLen;
    if (proj < 0 || proj > abLen) return false;

    final nearest = a + ab.normalized() * proj;
    final dist = (p - nearest).length;
    return dist <= maxDist;
  }

  /// The underlying Forge2D physics world. Advanced users can attach custom
  /// bodies, joints or listeners.
  final World world = World(Vector2.zero());

  final Map<String, ForceGraphNode> _nodes = {};
  final Map<int, ForceGraphEdge> _joints = {};

  /// All nodes currently in the graph.
  UnmodifiableListView<ForceGraphNode> get nodes =>
      UnmodifiableListView(_nodes.values);

  /// All edges (physics joints) currently in the graph.
  UnmodifiableListView<ForceGraphEdge> get joints =>
      UnmodifiableListView(_joints.values);

  void clearSelection() {
    for (final node in _nodes.values) {
      node.selected = false;
    }
  }

  final __onTaps = <void Function(ForceGraphNode)>[];

  final __onSelectionChangeds = <void Function(List<ForceGraphNode>)>[];

  final __onHovereds =
      <void Function(ForceGraphNode? node, bool programatical)>[];

  final __onNodeSecondaryTaps = <void Function(ForceGraphNode, Offset)>[];
  final __onSecondaryTaps = <void Function(Offset)>[];

  void _onHover(ForceGraphNode? node, bool programatical) {
    for (final f in List.of(__onHovereds)) {
      f(node, programatical);
    }
  }

  void _onTap(ForceGraphNode node) {
    for (final f in List.of(__onTaps)) {
      f(node);
    }
  }

  void _onNodeSecondaryTap(ForceGraphNode node, Offset screenPos) {
    for (final f in List.of(__onNodeSecondaryTaps)) {
      f(node, screenPos);
    }
  }

  void _onSecondaryTap(Offset screenPos) {
    for (final f in List.of(__onSecondaryTaps)) {
      f(screenPos);
    }
  }

  void _onSelectionChanged() {
    final s = _nodes.values.where((node) => node.selected).toList();
    for (final f in List.of(__onSelectionChangeds)) {
      f(s);
    }
  }

  void _recalculateHighlights() {
    if (_selectedNodeIds.isNotEmpty) {
      // set all to hidden
      for (final node in _nodes.values) {
        node._opacity = nodeHiddenOpacity ?? 0.8;
      }
      // set selected and linked to 1
      Set<String> toHighlight = Set.from(_selectedNodeIds);
      for (final selectedId in _selectedNodeIds) {
        for (final joint in _joints.values) {
          final edge = joint.data;
          if (edge.source == selectedId) {
            toHighlight.add(edge.target);
          } else if (edge.target == selectedId) {
            toHighlight.add(edge.source);
          }
        }
      }
      for (final highlightId in toHighlight) {
        _nodes[highlightId]?._opacity = 1;
      }
    } else {
      // no selection, all to 1
      for (final node in _nodes.values) {
        node._opacity = 1;
      }
    }
  }

  /// Registers [onHover], invoked when the hovered node or edge changes.
  /// [programatical] is true when the change came from an API call rather
  /// than the pointer.
  void addOnHoverListener(
    void Function(ForceGraphNode? node, bool programatical) onHover,
  ) {
    __onHovereds.add(onHover);
  }

  /// Registers [onSecondaryTap], invoked on right-click/tap on empty canvas.
  /// The argument is the tap position in screen coordinates.
  void addOnSecondaryTapListener(void Function(Offset offset) onSecondaryTap) {
    __onSecondaryTaps.add(onSecondaryTap);
  }

  /// Removes a listener previously registered with
  /// [addOnSecondaryTapListener].
  void removeOnSecondaryTapListener(
    void Function(Offset offset) onSecondaryTap,
  ) {
    __onSecondaryTaps.remove(onSecondaryTap);
  }

  /// Registers [onSecondaryTap], invoked on right-click/tap on a node. The
  /// arguments are the node and the tap position in screen coordinates.
  void addNodeOnSecondaryTapListener(
    void Function(ForceGraphNode, Offset) onSecondaryTap,
  ) {
    __onNodeSecondaryTaps.add(onSecondaryTap);
  }

  /// Removes a listener previously registered with
  /// [addNodeOnSecondaryTapListener].
  void removeNodeOnSecondaryTapListener(
    void Function(ForceGraphNode, Offset) onSecondaryTap,
  ) {
    __onNodeSecondaryTaps.remove(onSecondaryTap);
  }

  /// Removes a listener previously registered with [addOnHoverListener].
  void removeOnHoverListener(
    void Function(ForceGraphNode? node, bool programatical) onHover,
  ) {
    __onHovereds.remove(onHover);
  }

  /// Registers [onSelectionChanged], invoked with the full list of selected
  /// nodes whenever the selection changes.
  void addOnSelectionChangedListener(
    void Function(List<ForceGraphNode>) onSelectionChanged,
  ) {
    __onSelectionChangeds.add(onSelectionChanged);
  }

  /// Removes a listener previously registered with
  /// [addOnSelectionChangedListener].
  void removeOnSelectionChangedListener(
    void Function(List<ForceGraphNode>) onSelectionChanged,
  ) {
    __onSelectionChangeds.remove(onSelectionChanged);
  }

  /// Registers [onTap], invoked when a node is tapped.
  void addOnTapListener(void Function(ForceGraphNode) onTap) {
    __onTaps.add(onTap);
  }

  /// Removes a listener previously registered with [addOnTapListener].
  void removeOnTapListener(void Function(ForceGraphNode) onTap) {
    __onTaps.remove(onTap);
  }

  /// Clears all node/edge data, selection and hover state and notifies
  /// listeners. Listener registrations are kept; see [dispose] to remove
  /// them.
  void clear({bool notify = true}) {
    _hoverDebounceTimer?.cancel();
    _isHovering = false;
    $_hoveredNodeID = null;
    $_hoveredEdgeID = null;
    stopDragging();
    stopSelecting();
    for (final node in _nodes.values) {
      try {
        world.destroyBody(node.body);
      } catch (_) {}
    }
    _selectedNodeIds.clear();
    _joints.clear();
    _nodes.clear();
    if (notify) {
      _onHover(null, true);
      _onSelectionChanged();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _initGeneration++;
    if (_completer != null && !_completer!.isCompleted) {
      _completer!.complete();
      _completer = null;
    }
    disposeTicker();
    _scheduleAutoMove?.cancel();
    _hoverDebounceTimer?.cancel();
    _graphBuilder.stop();
    clear(notify: false);
    __onTaps.clear();
    __onSelectionChangeds.clear();
    __onHovereds.clear();
    __onNodeSecondaryTaps.clear();
    __onSecondaryTaps.clear();
    super.dispose();
  }

  Completer<void>? _completer;

  /// Replaces the graph data and re-runs the layout.
  ///
  /// The returned future completes when the new layout has been computed and
  /// all nodes/edges have been created. Pass [graphBuilder] to switch layout
  /// algorithms for this load.
  Future<void> loadDataFrom(
    List<ForceGraphNodeData> nodes, {
    bool notifyReadyStatusChange = true,
    ForceDirectedGraphBuilder? graphBuilder,
  }) {
    if (graphBuilder != null && _graphBuilder != graphBuilder) {
      _graphBuilder.stop();
      _graphBuilder = graphBuilder;
    }
    _rawData.clear();
    _rawData.addAll(nodes);
    if (_completer != null && !_completer!.isCompleted) {
      _completer!.complete();
    }
    final completer = Completer<void>();
    _completer = completer;
    if (viewportController.hasSize) {
      _init(notifyReadyStatusChange: notifyReadyStatusChange);
    }
    return completer.future.whenComplete(() {
      if (identical(_completer, completer)) {
        _completer = null;
      }
    });
  }

  ForceDirectedGraphBuilder _graphBuilder;

  /// The layout algorithm used to compute node positions. Setting a new
  /// builder triggers a full [reload].
  ForceDirectedGraphBuilder get graphBuilder => _graphBuilder;

  set graphBuilder(ForceDirectedGraphBuilder value) {
    if (_graphBuilder != value) {
      _graphBuilder.stop();
      _graphBuilder = value;
      reload();
    }
  }

  /// Opacity applied to nodes not connected to the current selection.
  /// `null` defaults to 0.8.
  double? nodeHiddenOpacity;

  /// Opacity multiplier applied to edges not connected to the current
  /// selection. `null` defaults to 0.5.
  double? edgeHiddenOpacity;

  Color? _edgeHighlightColor;

  /// Color used for edges connected to the current selection. Falls back to
  /// [edgeHightlightColor] (legacy spelling) when unset.
  Color? get edgeHighlightColor => _edgeHighlightColor ?? edgeHightlightColor;

  set edgeHighlightColor(Color? value) {
    _edgeHighlightColor = value;
    edgeHightlightColor = value;
    notifyListeners();
  }

  /// Legacy spelling of [edgeHighlightColor], kept for backwards
  /// compatibility. Setting [edgeHighlightColor] also updates this field.
  Color? edgeHightlightColor;

  /// Dynamically adds [nodeData] to the graph without re-running the full
  /// layout. The node is placed at [position] (world coordinates), or at the
  /// current viewport center when omitted. Edges referencing already-loaded
  /// nodes are created immediately; pass `select: true` to select it.
  ///
  /// The node is also appended to the raw data, so it survives [reload].
  /// Throws [ArgumentError] if a node with the same ID already exists.
  ForceGraphNode addNode(
    ForceGraphNodeData nodeData, {
    Vector2? position,
    bool select = false,
  }) {
    if (_nodes.containsKey(nodeData.iD)) {
      throw ArgumentError('Node with ID "${nodeData.iD}" already exists.');
    }
    _rawData.add(nodeData);
    final pos =
        position ??
        (viewportController.hasSize
            ? viewportController.screenToWorld(viewportController.screenCenter)
            : Vector2.zero());

    final node = ForceGraphNode._fromForceGraphNodeData(
      nodeData,
      this,
      position: pos,
      linearDamping: nodeLinearDamping,
      enableNodesAutoMove: enableNodesAutoMove,
    );
    _nodes[nodeData.iD] = node;

    if (nodeMinimumSpacing != null && nodeMinimumSpacing! > 0) {
      node.body.createFixtureFromShape(
        CircleShape(radius: node.radius + nodeMinimumSpacing!),
      );
    }

    for (final edgeData in nodeData.edges) {
      if (_nodes.containsKey(edgeData.target)) {
        try {
          addEdge(edgeData);
        } catch (_) {}
      }
    }

    if (select) {
      selectNode(node.iD);
    }
    notifyListeners();
    return node;
  }

  /// Dynamically adds an edge between two existing nodes.
  ///
  /// Returns `null` for self-loops or when either endpoint is missing.
  /// Returns the existing edge when one already connects the pair.
  ForceGraphEdge? addEdge(ForceGraphEdgeData edgeData) {
    if (edgeData.source == edgeData.target) return null;
    final nodeA = _nodes[edgeData.source];
    final nodeB = _nodes[edgeData.target];
    if (nodeA == null || nodeB == null) return null;

    final edgeID = edgeData.iD;
    if (_joints.containsKey(edgeID)) return _joints[edgeID];

    final jointDef = DistanceJointDef()
      ..initialize(nodeA.body, nodeB.body, nodeA.position, nodeB.position)
      ..frequencyHz = jointFrequency
      ..dampingRatio = jointDamping;
    jointDef.userData = edgeData;

    final joint = DistanceJoint(jointDef);
    final edge = ForceGraphEdge(joint, edgeData, this);
    _joints[edgeID] = edge;
    world.createJoint(joint);

    _appendEdgeToNodeData(nodeA, edgeData);
    notifyListeners();
    return edge;
  }

  /// Searches nodes matching the [query] string by id or title.
  List<ForceGraphNode> searchNodes(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    return _nodes.values.where((node) {
      if (node.iD.toLowerCase().contains(q)) return true;
      if (node.data.title.toLowerCase().contains(q)) return true;
      final dataStr = node.data.data?.toString().toLowerCase();
      if (dataStr != null && dataStr.contains(q)) return true;
      return false;
    }).toList();
  }

  /// Highlights specified nodes and dims all other nodes.
  void highlightNodes(Iterable<String> nodeIDs) {
    final ids = nodeIDs.toSet();
    if (ids.isEmpty) {
      resetHighlights();
      return;
    }
    for (final node in _nodes.values) {
      node._opacity = ids.contains(node.iD) ? 1.0 : (nodeHiddenOpacity ?? 0.2);
    }
    notifyListeners();
  }

  /// Resets opacity of all nodes to normal or selection highlights.
  void resetHighlights() {
    _recalculateHighlights();
    notifyListeners();
  }

  /// Nodes currently selected, in selection order.
  List<ForceGraphNode> get selectedNodes {
    return [for (final id in _selectedNodeIds) _nodes[id]!];
  }

  Future<Map<ForceGraphNodeData, Vector2>> _performLayout(
    List<ForceGraphNodeData> nodes,
  ) async {
    await _graphBuilder.performLayout(nodes, viewportController.screenSize, (
      progress,
    ) {
      _loadingProgressStep = progress;
      notifyListeners();
    });
    return _graphBuilder.getNodes();
  }

  Future<void> _loadData(Map<ForceGraphNodeData, Vector2> nodes) async {
    for (final e in nodes.entries) {
      final body = ForceGraphNode._fromForceGraphNodeData(
        e.key,
        this,
        position: e.value,
        linearDamping: nodeLinearDamping,
        enableNodesAutoMove: enableNodesAutoMove,
      );
      _nodes[e.key.iD] = body;
    }
    double minSpacing = double.infinity;
    for (final edge in _graphBuilder.edges) {
      try {
        if (edge.source == edge.target) {
          continue;
        }
        final (nodeA, nodeB) = _getBodyPair(edge);

        final edgeID = edge.iD;
        if (_joints.containsKey(edgeID)) continue;

        final jointDef = DistanceJointDef()
          ..initialize(nodeA, nodeB, nodeA.position, nodeB.position)
          ..frequencyHz = jointFrequency
          ..dampingRatio = jointDamping;

        jointDef.userData = edge;
        final e = ForceGraphEdge(DistanceJoint(jointDef), edge, this);
        _joints[edgeID] = e;

        minSpacing = min(minSpacing, e.joint.distance);
        world.createJoint(e.joint);
      } catch (e) {
        debugPrint('Error creating joint for edge $edge: $e');
      }
    }
    if (nodeMinimumSpacing != 0) {
      if (nodeMinimumSpacing != null && nodeMinimumSpacing! > 0) {
        for (final node in _nodes.values) {
          node.body.createFixtureFromShape(
            CircleShape(radius: node.radius + nodeMinimumSpacing!),
          );
        }
      } else if (nodeMinimumSpacing == null &&
          minSpacing.isFinite &&
          minSpacing > 0) {
        final shape = CircleShape(radius: minSpacing / 2);
        for (final node in _nodes.values) {
          node.body.createFixtureFromShape(shape);
        }
      }
    }
  }

  (Body nodeA, Body nodeB) _getBodyPair(ForceGraphEdgeData edge) {
    final nodeA = _nodes[edge.source]!;
    final nodeB = _nodes[edge.target]!;
    return (nodeA.body, nodeB.body);
  }

  void updateCanvasSize(Size size) {
    final hadSize = viewportController.hasSize;
    final setSize = viewportController.updateCanvasSize(size);
    if (!hadSize && setSize) {
      _onSizeSet();
    }
  }

  void startNodesAutoMove() {
    _enableNodesAutoMove = true;
    for (final node in _nodes.values) {
      node.enableAutoMove = true;
    }
    notifyListeners();
  }

  void stop() {
    _ticker?.stop(canceled: true);
  }

  void disposeTicker() {
    try {
      final t = _ticker;
      _ticker = null;

      if (t != null) {
        t.dispose();
      }
    } catch (_) {}
  }

  bool _isDraggingNode = false;
  Vector2? _selectionStart;
  Vector2? _selectionEnd;
  Offset? _hoverPosition;
  Offset? get hoverPosition => _hoverPosition;
  bool get isDraggingNode => _isDraggingNode;
  bool get isSelecting => _selectionStart != null;
  bool get isPanning {
    if (panningMode) return true;
    return _controlKeyPressed;
  }

  bool _panningMode = false;

  bool get panningMode => _panningMode;

  void setPanningMode() {
    if (_panningMode != true) {
      _panningMode = true;
      notifyListeners();
    }
  }

  void setClickingMode() {
    if (_panningMode != false) {
      _panningMode = false;
      notifyListeners();
    }
  }

  bool get _controlKeyPressed => defaultTargetPlatform == TargetPlatform.macOS
      ? HardwareKeyboard.instance.isMetaPressed
      : HardwareKeyboard.instance.isControlPressed;

  MouseJoint? _mouseJoint;

  Rect? get worldSelectionRect {
    if (_selectionStart != null && _selectionEnd != null) {
      return Rect.fromPoints(
        _selectionStart!.toOffset(),
        _selectionEnd!.toOffset(),
      );
    }
    return null;
  }

  Rect? get screenSelectionRect {
    if (_selectionStart != null && _selectionEnd != null) {
      return Rect.fromPoints(
        viewportController.worldToScreen(_selectionStart!),
        viewportController.worldToScreen(_selectionEnd!),
      );
    }
    return null;
  }

  void startSelecting(Vector2 worldTouch) {
    if (!enableSelection) {
      return;
    }
    stopSelecting();
    _selectionStart = worldTouch;
    _selectionEnd = _selectionStart;
  }

  void stopSelecting() {
    _selectionStart = null;
    _selectionEnd = null;
  }

  bool _draggedBodyWasStatic = false;
  double? _scaleStartZoom;

  void startDragging(Body body, Vector2 targetWorld) {
    stopDragging();
    _isDraggingNode = true;
    _draggedBodyWasStatic = body.bodyType == BodyType.static;
    if (_draggedBodyWasStatic) {
      body.setType(BodyType.dynamic);
    }
    final mouseJointDef = MouseJointDef()
      ..bodyA = ground
      ..bodyB = body
      ..target.setFrom(targetWorld)
      ..frequencyHz = 25.0
      ..dampingRatio = nodeDragDamping
      ..maxForce = nodeDragMaxForce ?? max(5000.0, body.mass * 50000.0);
    _mouseJoint = MouseJoint(mouseJointDef);
    world.createJoint(_mouseJoint!);
  }

  void stopDragging() {
    _isDraggingNode = false;
    if (_mouseJoint != null) {
      final body = _mouseJoint!.bodyB;
      world.destroyJoint(_mouseJoint!);
      _mouseJoint = null;
      if (_draggedBodyWasStatic) {
        body.setType(BodyType.static);
        _draggedBodyWasStatic = false;
      }
    }
  }

  String? $_hoveredNodeID;

  /// The node currently under the pointer (or set programmatically), if any.
  ForceGraphNode? get hoveredNode => _nodes[$_hoveredNodeID];

  /// Whether the pointer is currently over a node or an edge.
  bool get isHovering => $_hoveredNodeID != null || $_hoveredEdgeID != null;

  /// Whether the pointer is over a node.
  bool get isHoveringNode => $_hoveredNodeID != null;

  /// Whether the pointer is over an edge.
  bool get isHoveringEdge => $_hoveredEdgeID != null;

  /// Whether the current hover was caused by the pointer rather than a
  /// programmatic [hoverNode]/[hoverEdge] call.
  bool get isPhysicallyHoveringNode => isHoveringNode && !_programaticalHover;

  bool _programaticalHover = false;

  Timer? _hoverDebounceTimer;

  bool _isHovering = false;

  bool get canAutoMove =>
      isHovering && !isDraggingNode && !isPanning && !isSelecting;

  /// Programmatically sets the hovered node.
  ///
  /// Pass `null` to clear the node hover. Returns `false` when the hover
  /// state did not change or [nodeID] does not exist.
  bool hoverNode(
    String? nodeID, {
    bool animateToCenter = false,
    bool programatical = true,
  }) {
    if (nodeID != $_hoveredNodeID) {
      final previousNodeId = $_hoveredNodeID;
      if (nodeID != null) {
        final node = _nodes[nodeID];
        if (node == null) {
          return false;
        }
        if (previousNodeId != null) {
          _nodes[previousNodeId]?._hovered = false;
        }
        $_hoveredNodeID = nodeID;
        _programaticalHover = programatical;
        node._hovered = true;
        _onHover(node, programatical);
        if (animateToCenter) {
          node._animateCenter();
        }
      } else {
        if (previousNodeId != null) {
          _nodes[previousNodeId]?._hovered = false;
        }
        $_hoveredNodeID = null;
        _programaticalHover = programatical;
        _onHover(null, programatical);
      }
      notifyListeners();
      return true;
    }
    return false;
  }

  int? $_hoveredEdgeID;

  /// The edge currently under the pointer (or set programmatically), if any.
  ForceGraphEdge? get hoveredEdge => _joints[$_hoveredEdgeID];

  /// Programmatically sets the hovered edge. Pass `null` to clear.
  /// Returns `false` when the hover state did not change.
  bool hoverEdge(int? edgeID, {bool programatical = true}) {
    if (edgeID != $_hoveredEdgeID) {
      if ($_hoveredEdgeID != null) {
        final edge = _joints[$_hoveredEdgeID];
        if (edge != null) {
          edge.hovered = false;
        }
      }
      if (edgeID != null) {
        final edge = _joints[edgeID];
        if (edge != null) {
          edge.hovered = true;
        }
      }
      _programaticalHover = programatical;
      $_hoveredEdgeID = edgeID;
      notifyListeners();
      return true;
    }
    return false;
  }

  void _updateAutoMoveStatus() {
    if (!enableNodesAutoMove) {
      return;
    }
    if (canAutoMove) {
      _scheduleAutoMove = Timer(const Duration(milliseconds: 500), () {
        startNodesAutoMove();
      });
    } else {
      _scheduleAutoMove?.cancel();
      stopNodesAutoMove();
    }
  }

  Timer? _scheduleAutoMove;

  /// Pauses the physics ticker without disposing it. Resume with [resume].
  void pause() {
    if (_ticker?.isTicking == true) {
      _ticker?.muted = true;
    }
  }

  /// Resumes the physics ticker after [pause].
  void resume() {
    if (_ticker?.muted == true) {
      _ticker?.muted = false;
    }
  }
}

extension on Joint {
  double get distance {
    final p1 = bodyA.position;
    final p2 = bodyB.position;
    return p1.distanceTo(p2);
  }
}

extension ForceGraphControllerControlsExtension on ForceGraphController {
  void onScaleStart(ScaleStartDetails details) {
    _scheduleAutoMove?.cancel();
    stopSelecting();
    _scaleStartZoom = viewportController.zoom;
    final worldTouch = viewportController.screenToWorld(
      details.localFocalPoint,
    );
    final node = findBodyAt(worldTouch);

    if (node != null) {
      startDragging(node.body, worldTouch);
    } else if (!isPanning && !isHoveringNode) {
      startSelecting(worldTouch);
    }
    _updateAutoMoveStatus();
  }

  void onPointerSignal(PointerSignalEvent event) {
    _scheduleAutoMove?.cancel();
    if (event is PointerScrollEvent) {
      if (_controlKeyPressed) {
        viewportController.addPan(-event.scrollDelta);
      } else {
        final dy = event.scrollDelta.dy;
        if (dy > 0) {
          viewportController.zoomOut(
            focalPoint: event.localPosition,
            animationDuration: Duration.zero,
          );
        } else {
          viewportController.zoomIn(
            focalPoint: event.localPosition,
            animationDuration: Duration.zero,
          );
        }
      }
    }
    _updateAutoMoveStatus();
  }

  KeyEventResult onKeyEvent(FocusNode _, KeyEvent event) {
    final ctrlPressed = _controlKeyPressed;
    const factor = 10.0;
    switch (event.physicalKey) {
      case PhysicalKeyboardKey.arrowUp:
        if (ctrlPressed) {
          viewportController.zoomIn();
        } else {
          viewportController.moveBy(Offset(0, factor));
        }
        return KeyEventResult.handled;
      case PhysicalKeyboardKey.arrowDown:
        if (ctrlPressed) {
          viewportController.zoomOut();
        } else {
          viewportController.moveBy(Offset(0, -factor));
        }
        return KeyEventResult.handled;
      case PhysicalKeyboardKey.arrowLeft:
        viewportController.moveBy(Offset(factor, 0));
        return KeyEventResult.handled;
      case PhysicalKeyboardKey.arrowRight:
        viewportController.moveBy(Offset(-factor, 0));
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void onTapUp(TapUpDetails details) {
    if (!enableSelection) {
      return;
    }
    final screenPos = details.localPosition;
    final worldPos = viewportController.screenToWorld(screenPos);
    final node = findBodyAt(worldPos);
    if (node != null) {
      // Support shift+click for multi-selection
      if (HardwareKeyboard.instance.isShiftPressed) {
        // Toggle this node without clearing others
        node.selected = !node.selected;
      } else {
        // Single click: select only this node
        if (!node.selected) {
          clearSelection();
        }
        node.onTap();
      }
    } else {
      clearSelection();
    }
  }

  void onSecondaryTapUp(TapUpDetails details) {
    final screenPos = details.localPosition;
    final worldPos = viewportController.screenToWorld(screenPos);
    final node = findBodyAt(worldPos);
    if (node != null) {
      node.onSecondaryTap(screenPos);
    } else {
      _onSecondaryTap(screenPos);
    }
  }

  void updateHover(Offset? position) {
    _scheduleAutoMove?.cancel();
    _hoverDebounceTimer?.cancel();

    Vector2? worldPos;
    if (position != null) {
      worldPos = viewportController.screenToWorld(position);
    }

    final node = findBodyAt(worldPos);
    final joint = node == null ? findJointAt(worldPos) : null;

    final willBeHovering =
        (node != null && (!disableHoverOnHiddenComponents || node.opaque)) ||
        (joint != null && (!disableHoverOnHiddenComponents || !joint.hidden));

    final isEntering = !_isHovering && willBeHovering;
    final isExiting = _isHovering && !willBeHovering;

    final debounceDuration = isEntering
        ? hoverEnterDebounceDuration
        : isExiting
        ? hoverExitDebounceDuration
        : hoverEnterDebounceDuration; // fallback

    _hoverDebounceTimer = Timer(debounceDuration, () {
      if (node != null && (!disableHoverOnHiddenComponents || node.opaque)) {
        hoverNode(node.iD, programatical: false);
        hoverEdge(null, programatical: false);
        _isHovering = true;
      } else if (joint != null &&
          (!disableHoverOnHiddenComponents || !joint.hidden)) {
        hoverNode(null, programatical: false);
        hoverEdge(joint.data.iD, programatical: false);
        _isHovering = true;
      } else {
        hoverNode(null, programatical: false);
        hoverEdge(null, programatical: false);
        _isHovering = false;
      }
      _updateAutoMoveStatus();
      _hoverPosition = position;
      _hoverDebounceTimer = null;
    });
  }

  void onScaleUpdate(ScaleUpdateDetails details) {
    _scheduleAutoMove?.cancel();

    if (details.pointerCount >= 2 &&
        _scaleStartZoom != null &&
        (details.scale - 1.0).abs() > 0.001) {
      stopSelecting();
      stopDragging();
      viewportController.applyZoom(
        _scaleStartZoom! * details.scale,
        focalPoint: details.localFocalPoint,
        animationDuration: Duration.zero,
      );
      if (details.focalPointDelta != Offset.zero) {
        viewportController.addPan(details.focalPointDelta);
      }
      return;
    }

    if (isSelecting) {
      final selectionEnd = viewportController.screenToWorld(
        details.localFocalPoint,
      );
      _selectionEnd = selectionEnd;
      if (!viewportController.screenRect.contains(
        details.localFocalPoint + details.focalPointDelta,
      )) {
        viewportController.addPan(-details.focalPointDelta);
      }
      return;
    }

    if (_mouseJoint != null) {
      _isDraggingNode = true;
      final worldTarget = viewportController.screenToWorld(
        details.localFocalPoint,
      );
      _mouseJoint?.setTarget(worldTarget);
    } else if (isPanning) {
      _isDraggingNode = false;
      stopSelecting();
      viewportController.addPan(details.focalPointDelta);
    }
  }

  void onScaleEnd(ScaleEndDetails details) {
    _scheduleAutoMove?.cancel();
    _scaleStartZoom = null;

    if (_mouseJoint != null || isDraggingNode) {
      stopDragging();
    }
    if (isSelecting) {
      // Select all nodes within the selection rectangle
      final rect = worldSelectionRect;
      if (rect != null) {
        final nodesInRect = <String>[];
        for (final node in _nodes.values) {
          final pos = node.position;
          if (rect.contains(pos.toOffset())) {
            nodesInRect.add(node.iD);
          }
        }
        if (nodesInRect.isNotEmpty) {
          // If shift is held, add to existing selection; otherwise replace
          if (HardwareKeyboard.instance.isShiftPressed) {
            for (final id in nodesInRect) {
              _nodes[id]?.selected = true;
            }
          } else {
            clearSelection();
            selectNodes(nodesInRect);
          }
        }
      }
      stopSelecting();
    }
    _isDraggingNode = false;
    _updateAutoMoveStatus();
  }
}

/// Pan/zoom state and animated transitions for the graph viewport.
///
/// World coordinates are converted to screen coordinates via
/// `screen = world * scale * zoom + panOffset`. Access through
/// [ForceGraphController.viewportController]; most users only need the
/// convenience methods ([zoomIn]/[zoomOut]/[applyZoom]/[animateToPan]).
class ViewportController {
  /// Current zoom multiplier, clamped to [minZoom]–[maxZoom] unless
  /// `force` is used.
  double zoom;

  /// Screen-space pan offset applied after scaling.
  Offset panOffset;

  final double scale;

  void update(double dt) {
    if (_zoomAnimateElement != null) {
      _zoomAnimateElement!.update(dt, zoom);
    }
    if (_panAnimateElement != null) {
      _panAnimateElement!.update(dt, panOffset.toVector2());
    }
  }

  final double initialZoom;

  ViewportController({
    double? zoom,
    this.maxZoom = 2,
    this.minZoom = 0.1,
    this.panOffset = Offset.zero,
    this.scale = 10.0,
  }) : initialZoom = zoom ?? minZoom,
       zoom = zoom ?? minZoom;

  /// The canvas size in screen pixels, or `null` before the first layout.
  Size? _screenSize;

  /// The canvas size in screen pixels. Only valid after
  /// [updateCanvasSize] has been called (i.e. once the widget has laid out).
  Size get screenSize => _screenSize!;

  /// The visible world-space rectangle.
  Size get worldSize => screenToWorldSize(screenSize);

  /// Whether the canvas size has been set.
  bool get hasSize => _screenSize != null;

  /// The canvas center in screen coordinates.
  Offset get screenCenter => screenSize.center(Offset.zero);

  /// The visible world-space bounds as a [Rect].
  Rect get worldRect {
    final topLeft = screenToWorld(Offset.zero);
    final bottomRight = screenToWorld(
      Offset(screenSize.width, screenSize.height),
    );
    return Rect.fromLTRB(topLeft.x, topLeft.y, bottomRight.x, bottomRight.y);
  }

  Rect get screenRect {
    final topLeft = Offset.zero;
    final bottomRight = Offset(screenSize.width, screenSize.height);
    return Rect.fromLTRB(
      topLeft.dx,
      topLeft.dy,
      bottomRight.dx,
      bottomRight.dy,
    );
  }

  bool updateCanvasSize(Size size) {
    if (_screenSize != size) {
      _screenSize = size;
      return true;
    }
    return false;
  }

  /// Converts a screen-space point to world coordinates.
  Vector2 screenToWorld(Offset screen) {
    return Vector2(
      (screen.dx - panOffset.dx) / (scale * zoom),
      (screen.dy - panOffset.dy) / (scale * zoom),
    );
  }

  /// Converts a world-space size to screen pixels.
  Size worldToScreenSize(Size size) {
    return Size(size.width * scale * zoom, size.height * scale * zoom);
  }

  /// Converts a screen-pixel size to world units.
  Size screenToWorldSize(Size size) {
    return Size(size.width / (scale * zoom), size.height / (scale * zoom));
  }

  /// Converts a world-space point to screen coordinates.
  Offset worldToScreen(Vector2 world) {
    return Offset(
      world.x * scale * zoom + panOffset.dx,
      world.y * scale * zoom + panOffset.dy,
    );
  }

  /// Minimum allowed zoom level.
  final double minZoom;

  /// Maximum allowed zoom level.
  final double maxZoom;

  /// Multiplies the current zoom by [scaleDelta] and animates to the result.
  /// Equivalent to [applyZoom] with `zoom * scaleDelta`.
  Future<void> multiplyZoom(
    double scaleDelta, {
    Offset? focalPoint,
    double unboundedProgressFactor = 0.5,
    Duration? animationDuration = const Duration(milliseconds: 500),
  }) {
    return applyZoom(
      zoom * scaleDelta,
      focalPoint: focalPoint,
      animationDuration: animationDuration,
      unboundedProgressFactor: unboundedProgressFactor,
    );
  }

  /// Animates the zoom to [zoom], keeping [focalPoint] (screen coordinates,
  /// defaults to the canvas center) stationary.
  ///
  /// The zoom is clamped to [minZoom]–[maxZoom] unless [force] is true.
  /// Pass `animationDuration: Duration.zero` for an instant jump; `null`
  /// produces an unbounded (distance-based) animation.
  Future<void> applyZoom(
    double zoom, {
    Offset? focalPoint,
    double unboundedProgressFactor = 0.5,
    Duration? animationDuration = const Duration(milliseconds: 500),
    Curve curve = Curves.linear,
    bool force = false,
  }) async {
    if (!force) {
      zoom = zoom.clamp(minZoom, maxZoom);
    }
    if (zoom == this.zoom) {
      _panAnimateElement?.cancel();
      _zoomAnimateElement?.cancel();
      return;
    }
    focalPoint ??= screenCenter;
    final scale = zoom / this.zoom;
    final Offset newPanOffset = focalPoint - (focalPoint - panOffset) * scale;
    if (animationDuration == null || animationDuration > Duration.zero) {
      await Future.wait([
        animateToPan(
          newPanOffset,
          animationDuration: animationDuration,
          curve: curve,
          unboundedProgressFactor: unboundedProgressFactor,
        ),
        animateZoomTo(
          zoom,
          animationDuration: animationDuration,
          curve: curve,
          unboundedProgressFactor: unboundedProgressFactor,
          force: force,
        ),
      ]);
    } else {
      _panAnimateElement?.cancel();
      _panAnimateElement = null;
      _zoomAnimateElement?.cancel();
      _zoomAnimateElement = null;
      panOffset = newPanOffset;
      this.zoom = zoom;
    }
  }

  /// Adds [delta] (screen pixels) to the pan offset, moving the viewport.
  void addPan(Offset delta) {
    _panAnimateElement?.cancel();
    _panAnimateElement = null;
    panOffset += delta;
  }

  /// Sets the pan offset directly (screen pixels).
  void setPan(Offset offset) {
    _panAnimateElement?.cancel();
    _panAnimateElement = null;
    panOffset = offset;
  }

  /// Resets zoom to the initial value and pan to zero.
  void reset() {
    cancelAnimations();
    zoom = initialZoom;
    panOffset = Offset.zero;
  }

  AnimateElement<double>? _zoomAnimateElement;

  /// Animates the zoom towards [zoom]. See [applyZoom] for details;
  /// [unboundedProgressFactor] controls the speed of duration-less
  /// animations.
  Future<void> animateZoomTo(
    double zoom, {
    Duration? animationDuration = const Duration(milliseconds: 500),
    Curve curve = Curves.linear,
    double unboundedProgressFactor = 0.5,
    bool force = false,
  }) async {
    if (!force) {
      zoom = zoom.clamp(minZoom, maxZoom);
    }
    _zoomAnimateElement?.cancel();
    _zoomAnimateElement = AnimateElement.fromNum(
      zoom,
      this.zoom,
      duration: animationDuration,
      curve: curve,
      onUpdate: (newValue) {
        this.zoom = newValue;
      },
      unboundedProgressFactor: unboundedProgressFactor,
      onDone: (target, cancelled) {
        _zoomAnimateElement = null;
      },
    );
    await _zoomAnimateElement!.onDone;
  }

  AnimateElement<Vector2>? _panAnimateElement;

  /// Animates the pan offset towards [target] (screen pixels).
  Future<void> animateToPan(
    Offset target, {
    Duration? animationDuration = const Duration(milliseconds: 500),
    Curve curve = Curves.linear,
    double unboundedProgressFactor = 0.5,
  }) async {
    _panAnimateElement?.cancel();
    _panAnimateElement = AnimateElement.fromVector2(
      target.toVector2(),
      panOffset.toVector2(),
      duration: animationDuration,
      curve: curve,
      unboundedProgressFactor: unboundedProgressFactor,
      onUpdate: (newValue) {
        panOffset = newValue.toOffset();
      },
      onDone: (target, cancelled) {
        _panAnimateElement = null;
      },
    );
    await _panAnimateElement!.onDone;
  }

  /// Increases zoom by [factor] (default 10%) around [focalPoint].
  void zoomIn({
    double factor = .1,
    Offset? focalPoint,

    Duration? animationDuration = const Duration(milliseconds: 100),
  }) {
    multiplyZoom(
      1 + factor,
      focalPoint: focalPoint,
      animationDuration: animationDuration,
    );
  }

  /// Decreases zoom by [factor] (default 10%) around [focalPoint].
  void zoomOut({
    double factor = .1,
    Offset? focalPoint,

    Duration? animationDuration = const Duration(milliseconds: 100),
  }) {
    multiplyZoom(
      (1 - factor).clamp(0.01, 1.0),
      focalPoint: focalPoint,
      animationDuration: animationDuration,
    );
  }

  /// Pans the viewport by [offset] screen pixels. Animates when
  /// [animateDuration] is non-zero.
  void moveBy(Offset offset, [Duration? animateDuration = Duration.zero]) {
    offset = offset + panOffset;
    if (animateDuration == null || animateDuration > Duration.zero) {
      animateToPan(offset, animationDuration: animateDuration);
    } else {
      panOffset = offset;
    }
  }

  /// Cancels any in-flight zoom/pan animations.
  void cancelAnimations() {
    _zoomAnimateElement?.cancel();
    _panAnimateElement?.cancel();
    _zoomAnimateElement = null;
    _panAnimateElement = null;
  }
}

/// A rendered edge in the graph, backed by a Forge2D [DistanceJoint].
class ForceGraphEdge {
  /// The physics joint connecting the two endpoint bodies.
  final Joint joint;

  /// The immutable edge data (endpoints, similarity, style, label, ...).
  final ForceGraphEdgeData data;
  final ForceGraphController _controller;

  /// Whether the pointer is currently over this edge.
  bool hovered = false;

  /// Whether the edge is connected to the current node selection and should
  /// be highlighted.
  bool get highlight {
    final selectedNodeIDs = _controller._selectedNodeIds;
    return selectedNodeIDs.contains(data.source) ||
        selectedNodeIDs.contains(data.target);
  }

  /// Whether the edge should be dimmed because a selection exists and
  /// neither endpoint is selected.
  bool get hidden {
    return _controller._selectedNodeIds.isNotEmpty && !highlight;
  }

  ForceGraphEdge(this.joint, this.data, this._controller);

  /// Draws the edge line (and arrow/label when configured) onto [canvas].
  /// The canvas is expected to already be transformed into world space.
  void draw(Canvas canvas, BuildContext context) {
    if (data.customPainter != null &&
        data.customPainter!(canvas, this, context)) {
      return;
    }

    final style = data.style.fromContext(context);
    final p1 = joint.bodyA.position.toOffset();
    final p2 = joint.bodyB.position.toOffset();
    final paint = Paint();
    if (style.color != null) {
      paint.color = style.color!;
    }
    double pixelWeight = _controller.uniformEdgeWeight ? 1.8 : data.weight;

    if (hidden) {
      paint.color = paint.color.withValues(
        alpha: paint.color.a * (_controller.edgeHiddenOpacity ?? 0.5),
      );
    } else {
      if (highlight) {
        paint.color =
            style.selectedColor ??
            _controller.edgeHighlightColor ??
            Colors.purpleAccent;
        pixelWeight *= 1.6;
      } else if (hovered) {
        paint.color = style.hoverColor ?? Colors.red;
        pixelWeight *= 1.6;
      }
    }

    final zoomScale =
        _controller.viewportController.scale *
        _controller.viewportController.zoom;
    final double strokeWidthWorld = (zoomScale > 0)
        ? (max(1.0, pixelWeight) / zoomScale)
        : pixelWeight;

    paint.strokeWidth = strokeWidthWorld;
    canvas.drawLine(p1, p2, paint);

    // Draw directed arrow if enabled
    if (data.directed) {
      final delta = p2 - p1;
      final dist = delta.distance;
      if (dist > 0.01) {
        final dir = delta / dist;
        final normal = Offset(-dir.dy, dir.dx);
        final targetNode = _controller.getNodeOrNull(data.target);
        final targetRadius = targetNode?.data.radius ?? 18.0;

        final effectiveZoom = zoomScale > 0 ? zoomScale : 1.0;
        final arrowLength =
            (11.0 * (highlight || hovered ? 1.3 : 1.0)) / effectiveZoom;
        final arrowWidth =
            (6.5 * (highlight || hovered ? 1.3 : 1.0)) / effectiveZoom;
        final tip = p2 - dir * (targetRadius + 2.0 / effectiveZoom);
        final base = tip - dir * arrowLength;
        final left = base + normal * arrowWidth;
        final right = base - normal * arrowWidth;

        final arrowPath = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(left.dx, left.dy)
          ..lineTo(right.dx, right.dy)
          ..close();

        final arrowPaint = Paint()
          ..color = paint.color
          ..style = PaintingStyle.fill;
        canvas.drawPath(arrowPath, arrowPaint);
      }
    }

    // Draw edge label if provided
    if (data.label != null && data.label!.isNotEmpty && !hidden) {
      final mid = (p1 + p2) / 2;
      final effectiveZoom = zoomScale > 0 ? zoomScale : 1.0;
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;

      final labelStyle =
          data.labelStyle ??
          TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.white70 : Colors.black87,
          );

      final tp = TextPainter(
        text: TextSpan(text: data.label, style: labelStyle),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();

      canvas.save();
      canvas.translate(mid.dx, mid.dy);
      canvas.scale(1.0 / effectiveZoom, 1.0 / effectiveZoom);

      final bgRect = Rect.fromCenter(
        center: Offset.zero,
        width: tp.width + 6,
        height: tp.height + 2,
      );
      final bgPaint = Paint()
        ..color = (isDark ? Colors.black87 : Colors.white).withValues(
          alpha: 0.85,
        )
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(bgRect, const Radius.circular(3)),
        bgPaint,
      );

      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
  }
}

/// A rendered node in the graph, backed by a Forge2D [Body].
class ForceGraphNode {
  /// The physics body of the node.
  final Body body;

  final ForceGraphController _controller;

  /// World-space position of the node.
  Vector2 get position => body.position;

  /// The immutable node data (id, title, radius, style, ...).
  ForceGraphNodeData get data => body.userData as ForceGraphNodeData;

  /// Node radius in world units.
  double get radius => data.radius;

  set position(Vector2 pos) => body.setTransform(pos, body.angle);

  /// Unique identifier of the node (same as [ForceGraphNodeData.iD]).
  String get iD => data.iD;

  /// Creates a node wrapper around an existing physics [body].
  ForceGraphNode(this.body, this._controller, this.enableAutoMove);

  static final _mass = MassData()..mass = 0.15;

  /// Whether the node is pinned in place (its body is static).
  bool get isPinned => body.bodyType == BodyType.static;

  /// Pins or unpins the node by switching its body between static and
  /// dynamic.
  void setPinned(bool pinned) {
    body.setType(pinned ? BodyType.static : BodyType.dynamic);
  }

  /// Toggles the pinned state.
  void togglePinned() {
    setPinned(!isPinned);
  }

  static ForceGraphNode _fromForceGraphNodeData(
    ForceGraphNodeData node,
    ForceGraphController controller, {
    required Vector2 position,
    double linearDamping = 3,
    bool enableNodesAutoMove = false,
  }) {
    if (position.isInfinite || position.isNaN) {
      throw 'Invalid position for node ${node.iD}: $position';
    }
    final world = controller.world;
    final isStatic = controller.staticNodes || node.pinned;
    final nodeDef = BodyDef(
      type: isStatic ? BodyType.static : BodyType.dynamic,
      position: position,
    );

    nodeDef.userData = node;

    final body = world.createBody(nodeDef);

    body.createFixtureFromShape(CircleShape(radius: node.radius));

    // body.setMassData(MassData()..mass = .1 * node.edges.length);
    body.setMassData(_mass);
    body.linearDamping = linearDamping;
    body.angularDamping = 100000;
    return ForceGraphNode(body, controller, enableNodesAutoMove);
  }

  NodeTapResult Function()? __onTap;

  /// Sets a custom tap handler invoked by [onTap] before the controller's
  /// own tap listeners. Return a [NodeTapResult] to control follow-up
  /// behavior (e.g. focus the camera).
  void setOnTap(NodeTapResult Function()? onTap) {
    __onTap = onTap;
  }

  void onTap() {
    NodeTapResult? result;
    if (__onTap != null) {
      result = __onTap!();
    }
    _controller._onTap(this);
    selected = !selected;
    if (selected && result == NodeTapResult.focus) {
      _animateCenter();
    }
  }

  bool _hovered = false;

  /// Whether the node is currently hovered by the pointer.
  bool get hovered => _hovered;

  /// Whether the node is currently selected.
  bool get selected => _controller._selectedNodeIds.contains(iD);

  void _animateCenter() {
    if (!_controller.enableAutoCenterOnNodeSelection) {
      return;
    }
    final viewport = _controller.viewportController;

    final t =
        _controller.viewportController.screenCenter -
        (position * viewport.zoom * viewport.scale).toOffset();

    _controller.viewportController.animateToPan(t);
  }

  set selected(bool value) {
    if (selected != value) {
      if (value) {
        _controller._selectedNodeIds.add(iD);
        final selectionCount = _controller._selectedNodeIds.length;
        if (_controller.maxSelection != null &&
            selectionCount > _controller.maxSelection!) {
          _controller._selectedNodeIds.remove(iD);
          return;
        }
      } else {
        _controller._selectedNodeIds.remove(iD);
      }
      _controller._recalculateHighlights();
      _controller._onSelectionChanged();
    }
  }

  Paint? _paint;

  /// The fill color most recently used to draw this node, or `null` before
  /// the first frame.
  Color? get currentColor => _paint?.color;

  /// Computes the node's paint color and (possibly hover-enlarged) radius
  /// for the current theme and interaction state, without drawing.
  DefaultNodePainter getDefaultNodePainter(BuildContext context) {
    final style = data.style.fromContext(context);
    final paint = Paint()..color = style.color ?? Colors.blue;

    final bool selected = this.selected;
    if (selected) {
      if (style.selectedColor != null) {
        paint.color = style.selectedColor!;
      }
    } else if (hovered) {
      if (style.hoverColor != null) {
        paint.color = style.hoverColor!;
      }
    }

    if (_opacity != 1) {
      paint.color = paint.color.withValues(alpha: paint.color.a * _opacity);
    }

    double radius = data.radius;

    if (hovered) {
      radius *= 1.25;
    }

    return (paint, radius);
  }

  /// Draws the node (fill, border, pin marker and label) onto [canvas].
  /// The canvas is expected to already be transformed into world space.
  void draw(Canvas canvas, BuildContext context) {
    final pos = position.toOffset();

    if (data.customPainter == null ||
        !data.customPainter!(canvas, this, pos, context)) {
      final style = data.style.fromContext(context);
      final (paint, radius) = getDefaultNodePainter(context);
      _paint = paint;

      final bool selected = this.selected;
      double borderWidth = style.borderWidth ?? 0;
      Color? borderColor = style.colorBorder;
      if (selected) {
        if (style.selectedBorderWidth != null) {
          borderWidth = style.selectedBorderWidth!;
        }
        if (style.selectedColorBorder != null) {
          borderColor = style.selectedColorBorder;
        }
      }
      if (borderWidth > 0) {
        final zoomScale =
            _controller.viewportController.scale *
            _controller.viewportController.zoom;
        final double strokeWidthWorld;
        if (style.borderWidthRatio) {
          strokeWidthWorld = borderWidth * radius;
        } else {
          // borderWidth is in screen pixels (e.g. 2.0 or 3.0), convert to world coords
          strokeWidthWorld = (zoomScale > 0)
              ? (borderWidth / zoomScale)
              : borderWidth;
        }
        // Cap strokeWidthWorld so it never dominates the node itself (max 25% of radius)
        final effectiveStrokeWidth = min(strokeWidthWorld, radius * 0.25);

        final animateBorder = data.animateBorder ?? _controller.animateBorders;
        final animateBorderOnlyIfSelected =
            data.animateBorderOnlyIfSelected ??
            _controller.animateBorderOnlyIfSelected;
        final newPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = effectiveStrokeWidth
          ..color = borderColor ?? Colors.transparent;

        double strokeRadius = radius + effectiveStrokeWidth / 2;

        if (animateBorder && (!animateBorderOnlyIfSelected || selected)) {
          final duration =
              (data.animateBorderDuration ?? _controller.animateBordersDuration)
                  .inMicroseconds;
          if (duration > 0) {
            double r = 2 * (_controller._elapsedMicros % duration) / duration;

            if (r > 1) {
              r = 2 - r;
            }

            strokeRadius =
                radius +
                (effectiveStrokeWidth / 2) +
                effectiveStrokeWidth * (r * 0.6 + 0.2);
          }
        }

        if (_opacity != 1) {
          newPaint.color = newPaint.color.withValues(
            alpha: newPaint.color.a * _opacity,
          );
        }

        canvas.drawCircle(pos, strokeRadius, newPaint);
      }

      canvas.drawCircle(pos, radius, paint);

      // Draw subtle pin indicator if node is pinned
      if (isPinned) {
        final pinPaint = Paint()
          ..color = Colors.amber
          ..style = PaintingStyle.fill;
        final pinBorder = Paint()
          ..color = Colors.black87
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5;
        final pinCenter = Offset(pos.dx + radius * 0.7, pos.dy - radius * 0.7);
        final pinRadius = max(3.0, radius * 0.25);
        canvas.drawCircle(pinCenter, pinRadius, pinPaint);
        canvas.drawCircle(pinCenter, pinRadius, pinBorder);
      }

      // Draw node text label if enabled
      final shouldDrawLabel =
          data.showLabel ??
          switch (_controller.nodeLabelVisibility) {
            NodeLabelVisibility.always => true,
            NodeLabelVisibility.hoveredOrSelected => hovered || selected,
            NodeLabelVisibility.selectedOnly => selected,
            NodeLabelVisibility.never => false,
          };

      if (shouldDrawLabel && data.title.isNotEmpty) {
        _drawLabel(canvas, context, pos, radius);
      }
    }
  }

  void _drawLabel(
    Canvas canvas,
    BuildContext context,
    Offset pos,
    double radius,
  ) {
    final title = data.title;
    if (title.isEmpty) return;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final zoomScale =
        _controller.viewportController.scale *
        _controller.viewportController.zoom;
    final effectiveZoom = zoomScale > 0 ? zoomScale : 1.0;

    final defaultTextColor = isDark ? Colors.white : const Color(0xFF1E293B);
    final effectiveStyle =
        (data.labelStyle ??
                TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: defaultTextColor,
                ))
            .copyWith(
              color: (data.labelStyle?.color ?? defaultTextColor).withValues(
                alpha:
                    (data.labelStyle?.color?.a ?? defaultTextColor.a) *
                    _opacity,
              ),
            );

    final span = TextSpan(text: title, style: effectiveStyle);
    final tp = TextPainter(
      text: span,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(pos.dx, pos.dy + radius + (3.0 / effectiveZoom));
    canvas.scale(1.0 / effectiveZoom, 1.0 / effectiveZoom);

    final bgRect = Rect.fromCenter(
      center: Offset(0, tp.height / 2),
      width: tp.width + 10,
      height: tp.height + 4,
    );

    final bgPaint = Paint()
      ..color = (isDark ? Colors.black87 : Colors.white).withValues(
        alpha: (selected ? 0.95 : 0.8) * _opacity,
      )
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color =
          (selected
                  ? (theme.colorScheme.primary)
                  : (isDark ? Colors.white24 : Colors.black12))
              .withValues(alpha: _opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 1.5 : 0.8;

    final rrect = RRect.fromRectAndRadius(bgRect, const Radius.circular(4));
    canvas.drawRRect(rrect, bgPaint);
    canvas.drawRRect(rrect, borderPaint);

    tp.paint(canvas, Offset(-tp.width / 2, 0));
    canvas.restore();
  }

  @override
  bool operator ==(Object other) => other is ForceGraphNode && other.iD == iD;

  @override
  int get hashCode => iD.hashCode;

  /// Whether experimental auto-move (random drift impulses) is enabled for
  /// this node. Controlled globally via
  /// [ForceGraphController.enableNodesAutoMove].
  bool enableAutoMove = false;

  _ForceDirection _r = _ForceDirection.getRandom();

  int _i = 0;

  int get _j => _r.index;
  int _direction = 1;

  bool get colliding => body.contacts.isNotEmpty;

  void update(double dt, int totalMicros) {
    if (enableAutoMove) {
      _handleAutoMove(dt, totalMicros);
    }
  }

  Vector2 _velocity = Vector2.zero();

  void _handleAutoMove(double dt, int totalMicros) {
    void updateVelocity(_ForceDirection direction) {
      _r = _ForceDirection.getAt(_j + _direction);
      final direction = _getDirection(_r);
      final velocity = Vector2(
        _forceStrength.x * direction.x,
        _forceStrength.y * direction.y,
      );
      _velocity = velocity;
    }

    final i = totalMicros / Duration.microsecondsPerSecond ~/ 5;
    if (i > _i) {
      _i = i;
      if (_j == 0) {
        _direction = 1;
      } else if (_j == 3) {
        _direction = -1;
      }
      updateVelocity(_r);
    }
    body.applyLinearImpulse(_velocity);
  }

  static final Vector2 _forceStrength = Vector2(0.01, .01);

  double _opacity = 1;

  /// The result of a node's opacity for the current frame: `1` when fully
  /// visible, lower when dimmed by selection highlighting.
  double get opacity => _opacity;

  /// Whether the node is fully opaque (not dimmed).
  bool get opaque => _opacity >= 1;

  /// Whether the node's velocity exceeds [tolerance] (world units/sec).
  bool moving([double tolerance = 0.1]) {
    final velocity = body.linearVelocity;
    final vX = velocity.x.abs();
    final vY = velocity.y.abs();
    return vX > tolerance || vY > tolerance;
  }

  Vector2 _getDirection(_ForceDirection direction) {
    switch (direction) {
      case _ForceDirection.up:
        return Vector2(0, -1);
      case _ForceDirection.down:
        return Vector2(0, 1);
      case _ForceDirection.left:
        return Vector2(-1, 0);
      case _ForceDirection.right:
        return Vector2(1, 0);
    }
  }

  void onSecondaryTap(Offset screenPos) {
    if (hovered) {
      _hovered = false;
    }
    _controller._onNodeSecondaryTap(this, screenPos);
  }
}

typedef DefaultNodePainter = (Paint painter, double radius);

enum _ForceDirection {
  up,
  down,
  left,
  right;

  static _ForceDirection getRandom() => values[Random().nextInt(values.length)];

  static _ForceDirection getAt(int i) => values[i % values.length];
}

/// Result codes a node's custom tap handler can return from
/// [ForceGraphNode.setOnTap].
enum NodeTapResult {
  /// Focus the camera on the tapped node.
  focus,

  /// Perform no additional action.
  none,
}

class _DestroyListener implements DestroyListener {
  final ForceGraphController controller;

  _DestroyListener(this.controller);
  @override
  void onDestroyFixture(Fixture fixture) {}

  @override
  void onDestroyJoint(Joint joint) {
    final bodyAUserData = joint.bodyA.userData;
    final bodyBUserData = joint.bodyB.userData;
    if (bodyAUserData is ForceGraphNodeData &&
        bodyBUserData is ForceGraphNodeData) {
      final bodyAID = bodyAUserData.iD;
      final bodyBID = bodyBUserData.iD;
      final iD = ForceGraphEdgeData.getID(bodyAID, bodyBID);
      controller._joints.remove(iD);
      controller._nodes[bodyAID]?.data.removeEdge(iD);
      controller._nodes[bodyBID]?.data.removeEdge(iD);
    }
  }
}

// class _ContactListener extends ContactListener {
//   final ForceGraphController controller;

//   _ContactListener(this.controller);
//   @override
//   void beginContact(Contact contact) {
//     final a = (contact.fixtureA.body.userData as ForceGraphNodeData).id;
//     final b = (contact.fixtureB.body.userData as ForceGraphNodeData).id;
//     controller._collidingNodes.add(a);
//     controller._collidingNodes.add(b);
//   }

//   @override
//   void endContact(Contact contact) {
//     final a = (contact.fixtureA.body.userData as ForceGraphNodeData).id;
//     final b = (contact.fixtureB.body.userData as ForceGraphNodeData).id;
//     controller._collidingNodes.remove(a);
//     controller._collidingNodes.remove(b);
//   }
// }
