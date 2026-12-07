import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:force_graph/src/controller.dart';
import 'package:force_graph/src/ui/control_bar.dart';
import 'package:force_graph/src/ui/tooltip.dart';
import 'package:forge2d/forge2d.dart';

/// The interactive force-directed graph widget.
///
/// Renders the [controller]'s physics world: drag nodes to move them,
/// drag on empty space to box-select, scroll to zoom, pan with two fingers
/// or Ctrl/Cmd+drag, and right-click for context menus/edge tooltips.
///
/// All data flows through [controller]; the widget is stateless with respect
/// to graph content and only manages overlay UI (tooltips, control bar,
/// selection rectangle, loading/error states).
class ForceGraphWidget extends StatefulWidget {
  /// Creates a [ForceGraphWidget].
  ///
  /// [controller] is required. [nodeTooltipBuilder]/[edgeTooltipBuilder]
  /// render hover tooltips; [contextMenuBuilder]/[nodeContextMenuBuilder]
  /// render secondary-tap (right-click) menus; [customControlBarBuilder]
  /// replaces the built-in [ControlBar]; [loadingBuilder]/[errorBuilder]
  /// customize the loading and error overlays.
  const ForceGraphWidget({
    super.key,
    required this.controller,
    this.showControlBar = true,
    this.controlBarSpacing = const EdgeInsets.all(8),
    this.controlBarAlignment,
    this.controlBarDirection,
    this.nodeTooltipBuilder,
    this.edgeTooltipBuilder,
    this.nodeTooltipSpacing = 15,
    this.offsetCorrection,
    this.edgeTooltipSpacing = 20,
    this.customControlBarBuilder,
    this.focusNode,
    this.contextMenuBuilder,
    this.nodeContextMenuBuilder,
    this.defaultControlBarForegroundColor,
    this.defaultControlBarBackgroundColor,
    this.onSelectionChanged,
    this.onSecondaryTappedNode,
    this.defaultControlBarAutoHide,
    this.defaultControlBarOpacityChangesEnabled = true,
    this.selectionOverlayColor,
    Widget Function(BuildContext context, Object error)? errorBuilder,
    this.loadingBuilder = _kDefaultLoadingBuilder,
  }) : errorBuilder = errorBuilder ?? _kDefaultErrorBuilder;

  /// Fill color of the box-selection rectangle overlay.
  final Color? selectionOverlayColor;

  /// The graph controller driving physics, layout, selection and viewport.
  final ForceGraphController controller;

  /// Whether to show the built-in zoom/pan/recenter control bar.
  final bool showControlBar;

  /// Builds the context menu shown on secondary tap over empty canvas.
  /// [position] is in screen coordinates; call [dismiss] to close the menu.
  final Widget Function(
    BuildContext context,
    ForceGraphController controller,
    Offset position,
    VoidCallback dismiss,
  )?
  contextMenuBuilder;

  /// Builds the context menu shown on secondary tap over a node.
  final Widget Function(
    BuildContext context,
    ForceGraphController controller,
    ForceGraphNode node,
    Offset position,
    VoidCallback dismiss,
  )?
  nodeContextMenuBuilder;

  /// Builds the tooltip shown when hovering a node.
  final Widget Function(BuildContext context, ForceGraphNode node)?
  nodeTooltipBuilder;

  /// Transforms a tooltip anchor position before display (e.g. to offset
  /// for device insets).
  final Offset Function(Offset position)? offsetCorrection;

  /// Builds the tooltip shown when hovering an edge.
  final Widget Function(BuildContext context, ForceGraphEdge edge)?
  edgeTooltipBuilder;

  /// Replaces the built-in [ControlBar] with a custom widget.
  final Widget Function(BuildContext context, ForceGraphController controller)?
  customControlBarBuilder;

  /// Vertical distance between a node and its tooltip.
  final double nodeTooltipSpacing;

  /// Vertical distance between the pointer and an edge tooltip.
  final double edgeTooltipSpacing;

  /// Optional [FocusNode] for keyboard control (arrow keys pan, Ctrl/Cmd +
  /// arrows zoom). Created internally when omitted.
  final FocusNode? focusNode;

  /// Called with the list of selected nodes whenever the selection changes.
  final void Function(List<ForceGraphNode>)? onSelectionChanged;

  /// Called on secondary tap over a node, in addition to
  /// [nodeContextMenuBuilder].
  final void Function(ForceGraphNode, Offset)? onSecondaryTappedNode;

  /// Builds the loading overlay. Receives the current progress step, total
  /// steps and fractional progress (any may be `null`).
  final Widget Function(
    BuildContext context,
    int? progressStep,
    int? total,
    double? progress,
  )?
  loadingBuilder;

  /// Axis of the control bar. Defaults to horizontal on tall screens and
  /// vertical on wide screens.
  final Axis? controlBarDirection;

  /// Alignment of the control bar within the widget.
  final Alignment? controlBarAlignment;

  /// Padding around the control bar.
  final EdgeInsets controlBarSpacing;

  /// Background color of the control bar.
  final Color? defaultControlBarBackgroundColor;

  /// Foreground (icon) color of the control bar.
  final Color? defaultControlBarForegroundColor;

  /// Whether the control bar slides out of view when idle. Defaults to true
  /// on small screens.
  final bool? defaultControlBarAutoHide;

  /// Whether the control bar dims when the pointer leaves it.
  final bool defaultControlBarOpacityChangesEnabled;

  /// Builds the error overlay shown when [ForceGraphController.error] is
  /// non-null after a failed load.
  final Widget Function(BuildContext context, Object error) errorBuilder;

  static Widget _kDefaultLoadingBuilder(
    BuildContext context,
    int? progressStep,
    int? total,
    double? progress,
  ) => SafeArea(
    child: Column(
      children: [
        if (progress == null || progress.isFinite)
          LinearProgressIndicator(value: progress),
        Expanded(child: Center(child: Text('Loading...'))),
      ],
    ),
  );

  static Widget _kDefaultErrorBuilder(BuildContext context, Object error) =>
      Center(child: Text(error.toString()));

  @override
  State<ForceGraphWidget> createState() => _GraphPhysicsViewState();
}

class _GraphPhysicsViewState extends State<ForceGraphWidget>
    with SingleTickerProviderStateMixin {
  World get world => widget.controller.world;

  ViewportController get viewportController =>
      widget.controller.viewportController;

  Body get ground => widget.controller.ground;

  late final _focusNode = widget.focusNode ?? FocusNode();

  bool _overTooltip = false;
  Timer? _exitHoverTimer;

  void _handleMainAreaExit() {
    _exitHoverTimer?.cancel();
    _exitHoverTimer = Timer(const Duration(milliseconds: 50), () {
      if (mounted && !_overTooltip) {
        widget.controller.updateHover(null);
      }
    });
  }

  void _cancelExitTimer() {
    _exitHoverTimer?.cancel();
    _exitHoverTimer = null;
  }

  @override
  void initState() {
    super.initState();
    widget.controller.initWorld(this);
    _focusNode.onKeyEvent = widget.controller.onKeyEvent;
    widget.controller.addListener(_refreshUI);
    _ensureFocus();
    if (widget.onSelectionChanged != null) {
      widget.controller.addOnSelectionChangedListener(
        widget.onSelectionChanged!,
      );
    }

    widget.controller.addNodeOnSecondaryTapListener(_onNodeSecondaryTap);
    widget.controller.addOnSecondaryTapListener(_onSecondaryTap);
  }

  @override
  void didUpdateWidget(ForceGraphWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_refreshUI);
      oldWidget.controller.removeNodeOnSecondaryTapListener(
        _onNodeSecondaryTap,
      );
      oldWidget.controller.removeOnSecondaryTapListener(_onSecondaryTap);
      if (oldWidget.onSelectionChanged != null) {
        oldWidget.controller.removeOnSelectionChangedListener(
          oldWidget.onSelectionChanged!,
        );
      }
      oldWidget.controller.stop();
      oldWidget.controller.disposeTicker();

      _secondaryTapPosition = null;
      _secondaryTappedNode = null;

      widget.controller.initWorld(this);
      _focusNode.onKeyEvent = widget.controller.onKeyEvent;
      widget.controller.addListener(_refreshUI);
      widget.controller.addNodeOnSecondaryTapListener(_onNodeSecondaryTap);
      widget.controller.addOnSecondaryTapListener(_onSecondaryTap);
      if (widget.onSelectionChanged != null) {
        widget.controller.addOnSelectionChangedListener(
          widget.onSelectionChanged!,
        );
      }
      if (oldWidget.controller.viewportController.hasSize) {
        widget.controller.updateCanvasSize(
          oldWidget.controller.viewportController.screenSize,
        );
      }
      _ensureFocus();
      if (mounted) setState(() {});
    }
  }

  void _ensureFocus() {
    if (mounted && !_focusNode.hasFocus) {
      _focusNode.requestFocus();
    }
  }

  Offset? _secondaryTapPosition;
  ForceGraphNode? _secondaryTappedNode;

  void _onNodeSecondaryTap(ForceGraphNode node, Offset screenPos) {
    widget.onSecondaryTappedNode?.call(node, screenPos);
    if (widget.nodeContextMenuBuilder != null) {
      if (_secondaryTapPosition != screenPos || _secondaryTappedNode != node) {
        _secondaryTapPosition = screenPos;
        _secondaryTappedNode = node;
        if (mounted) setState(() {});
      }
    }
  }

  void _onSecondaryTap(Offset offset) {
    if (widget.contextMenuBuilder != null) {
      if (_secondaryTapPosition != offset || _secondaryTappedNode != null) {
        _secondaryTapPosition = offset;
        _secondaryTappedNode = null;
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  void _refreshUI() {
    if (mounted) {
      setState(() {});
    }
  }

  MouseCursor getCursor() {
    if (widget.controller.isSelecting) {
      return SystemMouseCursors.click;
    }
    if (widget.controller.isPanning) {
      return SystemMouseCursors.move;
    }
    if (widget.controller.isDraggingNode) {
      return SystemMouseCursors.grabbing;
    }
    if (widget.controller.isPhysicallyHoveringNode) {
      return SystemMouseCursors.grab;
    }
    return SystemMouseCursors.basic;
  }

  @override
  Widget build(BuildContext context) {
    final bool isReady = widget.controller.isReady;
    final error = widget.controller.error;
    final bool hasError = error != null;
    final nodes = widget.controller.nodes;
    final joints = widget.controller.joints;
    Widget child = ClipRect(
      child: CustomPaint(
        foregroundPainter: GraphForegroundPainter(
          widget.controller.screenSelectionRect,
          widget.selectionOverlayColor,
        ),
        painter: GraphPainter(
          nodes,
          joints,
          (size) {
            widget.controller.updateCanvasSize(size);
          },
          (canvas) {
            canvas.translate(
              viewportController.panOffset.dx,
              viewportController.panOffset.dy,
            );
            final zoomScale =
                viewportController.scale * viewportController.zoom;
            canvas.scale(zoomScale, zoomScale);
          },
          context,
        ),
      ),
    );
    final bool isLoading = widget.controller.isLoading;
    final bool enableInput = isReady;

    child = Focus(
      focusNode: _focusNode,
      autofocus: true,

      child: MouseRegion(
        cursor: getCursor(),
        onExit: (event) {
          if (enableInput) _handleMainAreaExit();
        },
        onEnter: (event) {
          if (enableInput) {
            _cancelExitTimer();
            widget.controller.updateHover(event.localPosition);
          }
        },
        onHover: (event) {
          if (enableInput) widget.controller.updateHover(event.localPosition);
        },
        child: Listener(
          onPointerSignal: enableInput
              ? widget.controller.onPointerSignal
              : null,
          child: GestureDetector(
            supportedDevices: {...PointerDeviceKind.values},
            onTapDown: (details) {
              _ensureFocus();
            },
            onTapUp: enableInput ? widget.controller.onTapUp : null,
            onSecondaryTapUp: enableInput
                ? widget.controller.onSecondaryTapUp
                : null,
            onScaleStart: enableInput ? widget.controller.onScaleStart : null,
            onScaleUpdate: enableInput ? widget.controller.onScaleUpdate : null,
            onScaleEnd: enableInput ? widget.controller.onScaleEnd : null,
            child: child,
          ),
        ),
      ),
    );

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(opacity: isReady ? 1 : 0.01, child: child),
          if (isReady)
            ..._buildOverlays()
          else if (hasError)
            Positioned.fill(child: widget.errorBuilder(context, error))
          else if (isLoading && widget.loadingBuilder != null)
            Positioned.fill(
              child: widget.loadingBuilder!(
                context,
                widget.controller.loadingProgressStep,
                widget.controller.loadingTotalStep,
                widget.controller.loadingProgress,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildOverlays() {
    final size = viewportController.screenSize;
    final bool moreHeightThanWidth = size.height > size.width;
    final smallScreen = size.width < 600;
    final controlBarAlignment =
        widget.controlBarAlignment ??
        (moreHeightThanWidth ? Alignment.bottomCenter : Alignment.bottomRight);
    final direction =
        widget.controlBarDirection ??
        (moreHeightThanWidth ? Axis.horizontal : Axis.vertical);
    final bool enableAutoHide = widget.defaultControlBarAutoHide ?? smallScreen;
    final bool opacityChanges = widget.defaultControlBarOpacityChangesEnabled;
    return [
      _buildTooltips(),
      if (widget.showControlBar)
        Align(
          alignment: controlBarAlignment,
          child: SafeArea(
            minimum: widget.controlBarSpacing,
            child: Material(
              type: MaterialType.transparency,
              child:
                  widget.customControlBarBuilder?.call(
                    context,
                    widget.controller,
                  ) ??
                  ControlBar(
                    enableAutoHide: enableAutoHide,
                    controller: widget.controller,
                    backgroundColor: widget.defaultControlBarBackgroundColor,
                    foregroundColor: widget.defaultControlBarForegroundColor,
                    enableOpacityChange: opacityChanges,
                    controlBarSpacing: widget.controlBarSpacing,
                    controlBarAlignment: controlBarAlignment,
                    controlBarDirection: direction,
                  ),
            ),
          ),
        ),
    ];
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refreshUI);
    widget.controller.stop();
    widget.controller.disposeTicker();
    _exitHoverTimer?.cancel();
    widget.controller.removeNodeOnSecondaryTapListener(_onNodeSecondaryTap);
    widget.controller.removeOnSecondaryTapListener(_onSecondaryTap);
    if (widget.onSelectionChanged != null) {
      widget.controller.removeOnSelectionChangedListener(
        widget.onSelectionChanged!,
      );
    }
    if (widget.focusNode == null) {
      _focusNode.dispose();
    } else {
      _focusNode.onKeyEvent = null;
    }
    super.dispose();
  }

  Widget _buildTooltips() {
    if (_secondaryTapPosition != null) {
      void dismiss() {
        _secondaryTapPosition = null;
        _secondaryTappedNode = null;
        if (mounted) {
          setState(() {});
        }
      }

      if (_secondaryTappedNode != null &&
          widget.nodeContextMenuBuilder != null) {
        return TooltipPositionedWidget(
          target: _secondaryTapPosition!,
          child: TapRegion(
            onTapOutside: (event) {
              dismiss();
            },
            child: Material(
              type: MaterialType.transparency,
              child: widget.nodeContextMenuBuilder!(
                context,
                widget.controller,
                _secondaryTappedNode!,
                _secondaryTapPosition!,
                dismiss,
              ),
            ),
          ),
        );
      }

      if (widget.contextMenuBuilder != null) {
        return TooltipPositionedWidget(
          target: _secondaryTapPosition!,
          child: TapRegion(
            onTapOutside: (event) {
              dismiss();
            },
            child: Material(
              type: MaterialType.transparency,
              child: widget.contextMenuBuilder!(
                context,
                widget.controller,
                _secondaryTapPosition!,
                dismiss,
              ),
            ),
          ),
        );
      }
    }
    final edge = widget.controller.hoveredEdge;
    if (edge != null && widget.edgeTooltipBuilder != null) {
      // final positionBodyA = viewportController.worldToScreen(
      //   edge.joint.anchorA,
      // );
      // final positionBodyB = viewportController.worldToScreen(
      //   edge.joint.anchorB,
      // );
      // final offset = (positionBodyA + positionBodyB) / 2;
      Offset? offset = widget.controller.hoverPosition;
      if (offset == null) {
        return const SizedBox.shrink();
      }
      if (widget.offsetCorrection != null) {
        offset = widget.offsetCorrection!(offset);
      }
      return TooltipPositionedWidget(
        target: offset,
        offset: Offset(0, widget.edgeTooltipSpacing),
        child: MouseRegion(
          onEnter: (_) {
            _cancelExitTimer();
            _overTooltip = true;
          },
          onExit: (_) {
            _overTooltip = false;
            _handleMainAreaExit();
          },
          child: Material(
            type: MaterialType.transparency,
            child: widget.edgeTooltipBuilder!(context, edge),
          ),
        ),
      );
    }
    final node = widget.controller.hoveredNode;
    if (node != null && widget.nodeTooltipBuilder != null) {
      Offset position = viewportController.worldToScreen(node.position);
      if (widget.offsetCorrection != null) {
        position = widget.offsetCorrection!(position);
      }
      return TooltipPositionedWidget(
        target: position,
        offset: Offset(0, widget.nodeTooltipSpacing),
        child: MouseRegion(
          onEnter: (_) {
            _cancelExitTimer();
            _overTooltip = true;
          },
          onExit: (_) {
            _overTooltip = false;
            _handleMainAreaExit();
          },
          child: Material(
            type: MaterialType.transparency,
            child: widget.nodeTooltipBuilder!(context, node),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class GraphForegroundPainter extends CustomPainter {
  final Rect? selectionRect;
  final Color? selectionColor;

  GraphForegroundPainter(this.selectionRect, this.selectionColor);

  @override
  void paint(Canvas canvas, Size size) {
    if (selectionRect != null) {
      final paint = Paint()
        ..color = selectionColor ?? Colors.blue.withValues(alpha: 0.1);
      canvas.drawRect(selectionRect!, paint);
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..color = selectionColor?.withValues(alpha: 1) ?? Colors.blue
        ..strokeWidth = 0.8;
      canvas.drawRect(selectionRect!, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant GraphForegroundPainter oldDelegate) {
    return selectionRect != oldDelegate.selectionRect ||
        selectionColor != oldDelegate.selectionColor;
  }
}

class GraphPainter extends CustomPainter {
  final Iterable<ForceGraphNode> nodes;
  final Iterable<ForceGraphEdge> joints;
  final ValueChanged<Size> onCanvasSizeChanged;
  final void Function(Canvas canvas) transform;
  final BuildContext context;

  GraphPainter(
    this.nodes,
    this.joints,
    this.onCanvasSizeChanged,
    this.transform,
    this.context,
  );

  Size? _oldSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (_oldSize != size) {
      _oldSize = size;
      onCanvasSizeChanged(size);
    }
    transform(canvas);

    for (final joint in joints) {
      joint.draw(canvas, context);
    }

    for (final node in nodes) {
      node.draw(canvas, context);
    }
  }

  @override
  bool shouldRepaint(covariant GraphPainter oldDelegate) => true;
}
