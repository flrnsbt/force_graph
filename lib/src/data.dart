import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:force_graph/src/controller.dart'
    show ForceGraphNode, ForceGraphEdge;
import 'package:forge2d/forge2d.dart';

/// Signature for custom node rendering.
///
/// Return `true` if the painter handled drawing the node. Return `false` to
/// fall back to the default painter based on the node's [GraphComponentStyle].
typedef NodePainter =
    bool Function(
      Canvas canvas,
      ForceGraphNode node,
      Offset position,
      BuildContext context,
    );

/// Signature for custom edge rendering.
///
/// Return `true` if the painter handled drawing the edge. Return `false` to
/// fall back to the default painter based on the edge's [GraphComponentStyle].
typedef EdgePainter =
    bool Function(Canvas canvas, ForceGraphEdge edge, BuildContext context);

/// Controls when node text labels should be rendered on the graph canvas.
enum NodeLabelVisibility {
  /// Labels are always rendered for all nodes.
  always,

  /// Labels are rendered only when the node is hovered or selected.
  hoveredOrSelected,

  /// Labels are rendered only when the node is selected.
  selectedOnly,

  /// Labels are never rendered on the canvas.
  never,
}

/// Immutable description of a single node in the graph.
///
/// Nodes are the vertices of the graph. Each node has a unique [iD], a display
/// [title], a [radius] in world units, and a list of outgoing [edges].
/// Prefer [ForceGraphNodeData.from] for construction.
class ForceGraphNodeData {
  /// Unique identifier of the node. Used to reference the node in edges,
  /// selection APIs, and lookups.
  final String iD;

  /// Outgoing edges declared on this node. An edge should typically be
  /// declared on only one of its endpoints; duplicates are ignored.
  final List<ForceGraphEdgeData> edges;

  /// Visual style applied to the node in light and dark themes.
  final GraphComponentStyle style;

  /// Human readable label shown in tooltips and (optionally) on the canvas.
  final String title;

  /// Arbitrary user payload, accessible via [ForceGraphNode.data].
  final Object? data;

  /// Node radius in world units.
  final double radius;

  /// Whether the node can be removed via [ForceGraphController.removeNode].
  final bool removable;

  /// Whether the node is pinned in place (static physics body).
  final bool pinned;

  /// Overrides [ForceGraphController.nodeLabelVisibility] for this node when
  /// non-null.
  final bool? showLabel;

  /// Optional text style for the node's canvas label.
  final TextStyle? labelStyle;

  /// Overrides the controller's border animation setting for this node.
  final bool? animateBorder;

  /// When true, the border animation only runs while the node is selected.
  final bool? animateBorderOnlyIfSelected;

  /// Duration of a single border animation cycle for this node.
  final Duration? animateBorderDuration;

  /// Optional custom painter for this node.
  final NodePainter? customPainter;

  const ForceGraphNodeData(
    this.iD,
    this.edges,
    this.style,
    this.title,
    this.data,
    this.radius,
    this.removable,
    this.animateBorder,
    this.animateBorderOnlyIfSelected,
    this.animateBorderDuration,
    this.customPainter, {
    this.pinned = false,
    this.showLabel,
    this.labelStyle,
  });

  /// Creates a node with the given properties.
  ///
  /// [edges] is copied, so later mutations of the passed list do not affect
  /// this node.
  factory ForceGraphNodeData.from({
    required String id,
    List<ForceGraphEdgeData> edges = const [],
    GraphComponentStyle style = GraphComponentStyle.none,
    String title = '',
    Object? data,
    double radius = 18.0,
    bool removable = true,
    bool pinned = false,
    bool? showLabel,
    TextStyle? labelStyle,
    bool? animateBorder,
    bool? animateBorderOnlyIfSelected,
    Duration? animateBorderDuration,
    NodePainter? customPainter,
  }) {
    return ForceGraphNodeData(
      id,
      List<ForceGraphEdgeData>.from(edges),
      style,
      title,
      data,
      radius,
      removable,
      animateBorder,
      animateBorderOnlyIfSelected,
      animateBorderDuration,
      customPainter,
      pinned: pinned,
      showLabel: showLabel,
      labelStyle: labelStyle,
    );
  }

  /// Returns a deep copy of this node, including copies of its edges.
  /// The [data] payload is shared by reference.
  ForceGraphNodeData deepCopy() {
    return ForceGraphNodeData(
      iD,
      edges.map((e) => e.deepCopy()).toList(),
      style,
      title,
      data,
      radius,
      removable,
      animateBorder,
      animateBorderOnlyIfSelected,
      animateBorderDuration,
      customPainter,
      pinned: pinned,
      showLabel: showLabel,
      labelStyle: labelStyle,
    );
  }

  ForceGraphNodeData copyWith({
    String? iD,
    List<ForceGraphEdgeData>? edges,
    GraphComponentStyle? style,
    String? title,
    Object? data,
    double? radius,
    bool? removable,
    bool? pinned,
    bool? showLabel,
    TextStyle? labelStyle,
    bool? animateBorder,
    bool? animateBorderOnlyIfSelected,
    Duration? animateBorderDuration,
    NodePainter? customPainter,
  }) => ForceGraphNodeData(
    iD ?? this.iD,
    edges ?? this.edges,
    style ?? this.style,
    title ?? this.title,
    data ?? this.data,
    radius ?? this.radius,
    removable ?? this.removable,
    animateBorder ?? this.animateBorder,
    animateBorderOnlyIfSelected ?? this.animateBorderOnlyIfSelected,
    animateBorderDuration ?? this.animateBorderDuration,
    customPainter ?? this.customPainter,
    pinned: pinned ?? this.pinned,
    showLabel: showLabel ?? this.showLabel,
    labelStyle: labelStyle ?? this.labelStyle,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ForceGraphNodeData && iD == other.iD;

  @override
  int get hashCode => iD.hashCode;

  @override
  String toString() {
    return 'ForceGraphNodeData(id: $iD, edges: $edges, style: $style, title: $title, data: $data, radius: $radius, removable: $removable, pinned: $pinned, showLabel: $showLabel, animateBorder: $animateBorder, animateBorderOnlyIfSelected: $animateBorderOnlyIfSelected, animateBorderDuration: $animateBorderDuration, customPainter: $customPainter)';
  }

  /// Removes all edges with the given edge [iD] from [edges].
  void removeEdge(int iD) {
    if (edges.isEmpty) return;
    edges.removeWhere((edge) => edge.iD == iD);
  }
}

/// Immutable description of a single edge in the graph.
///
/// An edge connects [source] to [target]. [similarity] (0.0–1.0) controls the
/// rest length produced by the layout: higher similarity means the nodes are
/// placed closer together. [weight] controls the rendered line thickness.
/// Prefer [ForceGraphEdgeData.from] for construction.
///
/// Edge identity is derived from the unordered node pair via [getID], so
/// declaring the same pair twice (in either direction) results in a single
/// edge.
class ForceGraphEdgeData {
  /// ID of the source node. Must match a [ForceGraphNodeData.iD].
  final String source;

  /// ID of the target node. Must match a [ForceGraphNodeData.iD].
  final String target;

  /// Similarity between the two nodes in the range 0.0 (dissimilar, placed
  /// far apart) to 1.0 (identical, placed close together).
  final double similarity;

  /// Visual weight of the edge. Used for stroke width when
  /// [ForceGraphController.uniformEdgeWeight] is disabled.
  final double weight;

  /// Arbitrary user payload attached to the edge.
  final Object? data;

  /// Visual style applied to the edge in light and dark themes.
  final GraphComponentStyle style;

  /// Whether the edge is rendered with a directional arrow pointing from
  /// [source] to [target].
  final bool directed;

  /// Optional text label rendered at the midpoint of the edge.
  final String? label;

  /// Optional text style for [label].
  final TextStyle? labelStyle;

  /// Optional custom painter for this edge.
  final EdgePainter? customPainter;

  const ForceGraphEdgeData(
    this.source,
    this.target,
    this.similarity,
    this.weight,
    this.style, [
    this.data,
    this.directed = false,
    this.label,
    this.labelStyle,
    this.customPainter,
  ]);

  /// Creates an edge between [source] and [target].
  factory ForceGraphEdgeData.from({
    required String source,
    required String target,
    required double similarity,
    Object? data,
    double weight = 1.0,
    GraphComponentStyle style = GraphComponentStyle.none,
    bool directed = false,
    String? label,
    TextStyle? labelStyle,
    EdgePainter? customPainter,
  }) {
    return ForceGraphEdgeData(
      source,
      target,
      similarity,
      weight,
      style,
      data,
      directed,
      label,
      labelStyle,
      customPainter,
    );
  }

  ForceGraphEdgeData deepCopy() {
    return ForceGraphEdgeData(
      source,
      target,
      similarity,
      weight,
      style,
      data,
      directed,
      label,
      labelStyle,
      customPainter,
    );
  }

  /// Returns a copy of this edge with the given fields replaced.
  ForceGraphEdgeData copyWith({
    String? source,
    String? target,
    double? similarity,
    double? weight,
    Object? data,
    GraphComponentStyle? style,
    bool? directed,
    String? label,
    TextStyle? labelStyle,
    EdgePainter? customPainter,
  }) {
    return ForceGraphEdgeData(
      source ?? this.source,
      target ?? this.target,
      similarity ?? this.similarity,
      weight ?? this.weight,
      style ?? this.style,
      data ?? this.data,
      directed ?? this.directed,
      label ?? this.label,
      labelStyle ?? this.labelStyle,
      customPainter ?? this.customPainter,
    );
  }

  /// Computes the stable identity of an edge from its endpoint IDs.
  ///
  /// The result is symmetric: `getID('a', 'b') == getID('b', 'a')`.
  static int getID(String source, String target) {
    if (source.compareTo(target) <= 0) {
      return Object.hash(source, target);
    }
    return Object.hash(target, source);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ForceGraphEdgeData &&
          ((source == other.source && target == other.target) ||
              (source == other.target && target == other.source));

  int get iD => getID(source, target);

  @override
  int get hashCode => iD;

  @override
  String toString() {
    return 'ForceGraphEdgeData(source: $source, target: $target, similarity: $similarity, weight: $weight, style: $style, data: $data, directed: $directed, label: $label)';
  }
}

/// Visual styling for a graph component (node or edge), with separate
/// variants for light and dark themes.
class GraphComponentStyle {
  /// Style used when the app brightness is [Brightness.light].
  final GraphComponentStyleElement light;

  /// Style used when the app brightness is [Brightness.dark].
  final GraphComponentStyleElement dark;
  const GraphComponentStyle({
    this.light = const GraphComponentStyleElement(),
    this.dark = const GraphComponentStyleElement(),
  });

  factory GraphComponentStyle.from({
    Color? color,
    Color? selectedColor,
    Color? selectedColorBorder,
    Color? colorBorder,
    double? selectedBorderWidth,
    double? borderWidth,
    bool borderWidthRatio = false,
    Color? hoverColor,
  }) {
    return GraphComponentStyle.fromGraphComponentStyleElement(
      GraphComponentStyleElement(
        color: color,
        selectedColor: selectedColor,
        selectedColorBorder: selectedColorBorder,
        colorBorder: colorBorder,
        borderWidthRatio: borderWidthRatio,
        selectedBorderWidth: selectedBorderWidth,
        borderWidth: borderWidth,
        hoverColor: hoverColor,
      ),
    );
  }

  /// Creates a style where both [light] and [dark] variants are [element].
  factory GraphComponentStyle.fromGraphComponentStyleElement(
    GraphComponentStyleElement element,
  ) {
    return GraphComponentStyle(light: element, dark: element);
  }

  /// A style with all fields unset; rendering falls back to defaults
  /// (blue nodes, black edges).
  static const none = GraphComponentStyle();

  /// Returns the style variant matching the current [Theme] brightness.
  GraphComponentStyleElement fromContext(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Returns a copy with the given variants replaced.
  GraphComponentStyle copyWith({
    GraphComponentStyleElement? light,
    GraphComponentStyleElement? dark,
  }) {
    return GraphComponentStyle(
      light: light ?? this.light,
      dark: dark ?? this.dark,
    );
  }

  /// Merges [element] into both the light and dark variants. Non-null fields
  /// of [element] take precedence.
  GraphComponentStyle merge(GraphComponentStyleElement element) {
    return copyWith(light: light.merge(element), dark: dark.merge(element));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphComponentStyle &&
          light == other.light &&
          dark == other.dark;

  @override
  int get hashCode => light.hashCode ^ dark.hashCode;
}

/// A single resolved style variant (no light/dark split).
///
/// All fields are optional; unset fields fall back to the renderer's
/// defaults. See [GraphComponentStyle] for theme-aware styling.
class GraphComponentStyleElement {
  /// Fill color of the component.
  final Color? color;

  /// Fill color used while the component is selected.
  final Color? selectedColor;

  /// Border color used while the component is selected.
  final Color? selectedColorBorder;

  /// Border color in the normal (unselected) state.
  final Color? colorBorder;

  /// Border width used while the component is selected. Falls back to
  /// [borderWidth] when null.
  final double? selectedBorderWidth;

  /// Border width in world units, or as a fraction of the node radius when
  /// [borderWidthRatio] is true.
  final double? borderWidth;

  /// When true, [borderWidth] is interpreted as a ratio of the node radius
  /// instead of an absolute world-unit/pixel value.
  final bool borderWidthRatio;

  /// Fill color used while the component is hovered.
  final Color? hoverColor;
  const GraphComponentStyleElement({
    this.color,
    this.selectedColor,
    this.selectedColorBorder,
    this.borderWidthRatio = false,
    this.colorBorder,
    this.hoverColor,
    this.selectedBorderWidth,
    this.borderWidth,
  });

  /// Creates an element with [color] as the fill and a translucent version
  /// of it as the border color.
  ///
  /// Note: [selectedColor], [selectedColorBorder], [hoverColor] and
  /// [selectedBorderWidth] are forwarded to the resulting element.
  factory GraphComponentStyleElement.default_(
    Color color, {
    double borderOpacity = 0.25,
    double borderWidth = 1,
    Color? selectedColor,
    Color? selectedColorBorder,
    Color? colorBorder,
    Color? hoverColor,
    bool borderWidthRatio = false,
    double? selectedBorderWidth,
  }) {
    return GraphComponentStyleElement(
      color: color,
      colorBorder: colorBorder ?? color.withValues(alpha: borderOpacity),
      borderWidth: borderWidth,
      borderWidthRatio: borderWidthRatio,
      selectedColor: selectedColor,
      selectedColorBorder: selectedColorBorder,
      hoverColor: hoverColor,
      selectedBorderWidth: selectedBorderWidth,
    );
  }

  /// Merges [element] into this element; non-null fields of [element] take
  /// precedence, except [borderWidthRatio] which is always taken from
  /// [element].
  GraphComponentStyleElement merge(GraphComponentStyleElement element) {
    return copyWith(
      color: element.color,
      selectedColor: element.selectedColor,
      borderWidthRatio: element.borderWidthRatio,
      selectedColorBorder: element.selectedColorBorder,
      colorBorder: element.colorBorder,
      selectedBorderWidth: element.selectedBorderWidth,
      hoverColor: element.hoverColor,
      borderWidth: element.borderWidth,
    );
  }

  /// Returns a copy of this element with the given fields replaced.
  GraphComponentStyleElement copyWith({
    Color? color,
    Color? selectedColor,
    Color? selectedColorBorder,
    Color? colorBorder,
    double? selectedBorderWidth,
    bool? borderWidthRatio,
    double? borderWidth,
    Color? hoverColor,
  }) {
    return GraphComponentStyleElement(
      color: color ?? this.color,
      borderWidthRatio: borderWidthRatio ?? this.borderWidthRatio,
      selectedColor: selectedColor ?? this.selectedColor,
      selectedColorBorder: selectedColorBorder ?? this.selectedColorBorder,
      colorBorder: colorBorder ?? this.colorBorder,
      borderWidth: borderWidth ?? this.borderWidth,
      selectedBorderWidth: selectedBorderWidth ?? this.selectedBorderWidth,
      hoverColor: hoverColor ?? this.hoverColor,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphComponentStyleElement &&
          color == other.color &&
          borderWidthRatio == other.borderWidthRatio &&
          selectedColor == other.selectedColor &&
          selectedColorBorder == other.selectedColorBorder &&
          colorBorder == other.colorBorder &&
          borderWidth == other.borderWidth &&
          selectedBorderWidth == other.selectedBorderWidth &&
          hoverColor == other.hoverColor;

  @override
  int get hashCode =>
      color.hashCode ^
      borderWidthRatio.hashCode ^
      selectedColor.hashCode ^
      selectedColorBorder.hashCode ^
      colorBorder.hashCode ^
      selectedBorderWidth.hashCode ^
      borderWidth.hashCode ^
      hoverColor.hashCode;
}

/// A generic value animator used internally for viewport pan/zoom and node
/// animations.
///
/// Created via [AnimateElement.bounded] (fixed [Duration]) or
/// [AnimateElement.unbounded] (custom progress/done callbacks), or the
/// [AnimateElement.fromNum]/[AnimateElement.fromVector2] conveniences.
/// Drive it by calling [update] once per frame with the frame delta `dt` in
/// seconds.
class AnimateElement<T extends Object> {
  /// The final value the animation moves towards.
  final T target;

  /// The value the animation started from.
  final T start;
  final Curve? _curve;

  final bool bounded;

  final void Function(T target, bool cancelled)? _onDone;

  /// Advances the animation by [dt] seconds and invokes the update callback.
  /// No-op once the animation has completed.
  void update(double dt, T value) {
    if (completed) return;
    _elapsedSec += dt;
    double rawProgress = _progressGetter(value, target, _elapsedSec);
    if (bounded) {
      rawProgress = rawProgress.clamp(0.0, 1.0);
    }
    _progress = rawProgress;
    _onUpdate(progress, start, target);
    if (_isDone(value, target, rawProgress)) {
      _onDone?.call(target, false);
      _completed = true;
      _completer.complete();
    }
  }

  final bool Function(T value, T target, double progress) _isDone;

  final void Function(double progress, T start, T target) _onUpdate;

  double _elapsedSec = 0;

  bool _completed = false;

  /// Whether the animation has finished (or been cancelled).
  bool get completed => _completed;

  final double Function(T value, T target, double elapsedSec) _progressGetter;

  double _progress = 0;

  /// Current linear progress in `[0, 1]` for bounded animations; may exceed
  /// that range for unbounded ones. The configured [Curve] is applied.
  double get progress {
    if (_curve != null) {
      return _curve.transform(_progress);
    }
    return _progress;
  }

  final Completer<void> _completer = Completer<void>();

  /// Completes when the animation finishes. A cancellation is swallowed;
  /// use [onDoneOrCancelled] to observe cancellations.
  Future<void> get onDone async {
    try {
      await onDoneOrCancelled;
    } catch (e) {
      if (e != 'Cancelled') {
        rethrow;
      }
    }
  }

  /// Completes when the animation finishes or is cancelled (with an error).
  Future<void> get onDoneOrCancelled => _completer.future;

  AnimateElement(
    this.bounded,
    this.target,
    this._curve,
    this.start,
    this._onUpdate,
    this._isDone,
    this._progressGetter, [
    this._onDone,
  ]);

  /// Creates a bounded animation over [duration]. [progress] goes from 0 to 1
  /// and [onUpdate] receives interpolated values between [start] and [target].
  factory AnimateElement.bounded(
    T target,
    T start, {
    required void Function(double progress, T start, T target) onUpdate,

    required Duration duration,
    void Function(T target, bool cancelled)? onDone,
    Curve curve = Curves.linear,
  }) {
    return AnimateElement(
      true,
      target,
      curve,
      start,
      onUpdate,
      (_, __, progress) => progress >= 1,
      (_, __, elapsedSec) => _defaultDurationProgress(duration, elapsedSec),
      onDone,
    );
  }

  /// Creates an unbounded animation driven by custom [progressGetter] and
  /// [isDone] callbacks.
  factory AnimateElement.unbounded(
    T target,
    T start, {
    required void Function(double progress, T start, T target) onUpdate,
    required double Function(T value, T target, double elapsedSec)
    progressGetter,
    required bool Function(T value, T target) isDone,
    void Function(T target, bool cancelled)? onDone,
  }) {
    return AnimateElement(
      false,
      target,
      null,
      start,
      onUpdate,
      (value, target, _) => isDone(value, target),
      progressGetter,
      onDone,
    );
  }

  /// Convenience constructor animating a [num] value. When [duration] is
  /// null the animation is unbounded and progresses by
  /// `elapsed * unboundedProgressFactor` until the value reaches [target].
  static AnimateElement<double> fromNum<T extends num>(
    T target,
    T start, {
    required void Function(double newValue) onUpdate,
    Duration? duration,
    double unboundedProgressFactor = 1.0,
    void Function(double target, bool cancelled)? onDone,
    Curve curve = Curves.linear,
  }) {
    void $onUpdate(double progress, double start, double target) {
      final newValue = start + (target - start) * progress;
      onUpdate(newValue);
    }

    void $onDone(double value, bool cancelled) {
      if (!cancelled) {
        onUpdate(value);
      }
      onDone?.call(value, cancelled);
    }

    if (duration != null) {
      return AnimateElement<double>.bounded(
        target.toDouble(),
        start.toDouble(),
        duration: duration,
        curve: curve,
        onUpdate: $onUpdate,
        onDone: $onDone,
      );
    }
    return AnimateElement<double>.unbounded(
      target.toDouble(),
      start.toDouble(),
      onUpdate: $onUpdate,
      isDone: (current, target) {
        final delta = target - start;
        if (delta == 0) return true;
        return delta > 0 ? current >= target : current <= target;
      },
      onDone: $onDone,

      progressGetter: (_, __, elapsed) {
        return elapsed * unboundedProgressFactor;
      },
    );
  }

  static double _defaultDurationProgress(Duration target, double elapsedSec) {
    final totalSec = target.inMicroseconds / Duration.microsecondsPerSecond;
    if (totalSec <= 0) return 1.0;
    return elapsedSec / totalSec;
  }

  /// Convenience constructor animating a [Vector2] value. When [duration] is
  /// null the animation is unbounded and completes once the current value
  /// passes [target] along the start→target direction.
  static AnimateElement<Vector2> fromVector2(
    Vector2 target,
    Vector2 start, {
    required void Function(Vector2 newValue) onUpdate,
    double unboundedProgressFactor = 1.0,

    Duration? duration,
    void Function(Vector2 target, bool cancelled)? onDone,
    Curve curve = Curves.linear,
  }) {
    void $onUpdate(double progress, Vector2 start, Vector2 target) {
      final newValue = start + (target - start) * progress;

      onUpdate(newValue);
    }

    void $onDone(Vector2 value, bool cancelled) {
      if (!cancelled) {
        onUpdate(value);
      }
      onDone?.call(value, cancelled);
    }

    if (duration != null) {
      return AnimateElement<Vector2>.bounded(
        target,
        start,
        curve: curve,
        duration: duration,
        onUpdate: $onUpdate,
        onDone: $onDone,
      );
    }

    return AnimateElement<Vector2>.unbounded(
      target,
      start,
      onUpdate: $onUpdate,
      onDone: $onDone,

      progressGetter: (_, __, elapsed) {
        return elapsed * unboundedProgressFactor;
      },
      isDone: (current, target) {
        final ab = target - start;
        final abLengthSquared = ab.length2;
        if (abLengthSquared == 0) return true;
        final ac = current - start;
        return ac.dot(ab) >= abLengthSquared;
      },
    );
  }

  /// Cancels the animation, invoking [onDone] with `cancelled: true` and
  /// completing [onDoneOrCancelled] with an error. Returns false if the
  /// animation already completed.
  bool cancel() {
    if (_completed) return false;
    _completed = true;
    _onDone?.call(target, true);
    _completer.completeError('Cancelled');
    return true;
  }
}
