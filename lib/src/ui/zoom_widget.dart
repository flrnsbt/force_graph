import 'package:material_ui/material_ui.dart';

/// A compact zoom control: −/slider/+ buttons plus optional long-press to
/// jump to min/max zoom.
///
/// Used inside [ControlBar]; can also be embedded in custom UIs. Changes are
/// reported through [onZoomChanged] — the widget itself is stateless.
class ZoomControllerWidget extends StatelessWidget {
  /// Current zoom value (will be clamped to [minZoom]–[maxZoom] for display).
  final double zoom;

  /// Called with `(newZoom, fromSlider, fromLongPress)` whenever the user
  /// adjusts zoom.
  final void Function(double zoom, bool fromSlider, bool fromLongPress)
  onZoomChanged;

  /// Minimum zoom.
  final double minZoom;

  /// Maximum zoom.
  final double maxZoom;

  /// Slider step size.
  final double step;

  /// Layout axis. Horizontal shows zoom-out on the left and zoom-in on the
  /// right; vertical shows zoom-in on top.
  final Axis direction;

  /// Icon color.
  final Color? foregroundColor;

  /// Optional button styling.
  final ButtonStyle? buttonStyle;

  /// Padding inside the buttons.
  final EdgeInsets buttonPadding;

  /// Size constraints for the buttons.
  final BoxConstraints? buttonConstraints;

  /// Icon size for the zoom buttons.
  final double? buttonIconSize;

  /// Tooltip for the zoom-in button.
  final String zoomInTooltip;

  /// Tooltip for the zoom-out button.
  final String zoomOutTooltip;

  /// Length of the slider in logical pixels.
  final double sliderSize;

  /// Creates a [ZoomControllerWidget].
  const ZoomControllerWidget({
    super.key,
    required this.zoom,
    required this.onZoomChanged,
    this.buttonConstraints,
    this.buttonPadding = EdgeInsets.zero,
    this.buttonStyle,
    this.minZoom = 0.1,
    this.buttonIconSize,
    this.maxZoom = 2.0,
    this.foregroundColor,
    this.step = 0.1,
    this.sliderSize = 200,
    this.zoomInTooltip = 'Zoom in',
    this.zoomOutTooltip = 'Zoom out',
    this.direction = Axis.vertical,
  });

  @override
  Widget build(BuildContext context) {
    final safeMaxZoom = maxZoom >= minZoom ? maxZoom : minZoom;
    final rawDivisions = step > 0
        ? ((safeMaxZoom - minZoom) / step).round()
        : 0;
    Widget slider = Slider(
      padding: EdgeInsets.zero,
      value: zoom.clamp(minZoom, safeMaxZoom),
      min: minZoom,
      max: safeMaxZoom,
      divisions: rawDivisions > 0 ? rawDivisions : null,
      // label: zoom.toStringAsFixed(2),
      onChanged: (value) => onZoomChanged(value, true, false),
    );
    if (direction == Axis.vertical) {
      slider = Flexible(
        child: SizedBox(
          height: sliderSize,
          child: RotatedBox(quarterTurns: -1, child: slider),
        ),
      );
    } else {
      slider = Flexible(
        child: SizedBox(width: sliderSize, child: slider),
      );
    }
    List<Widget> children = [
      GestureDetector(
        onLongPressStart: (details) {
          onZoomChanged(maxZoom, false, true);
        },
        onLongPressEnd: (details) {
          onZoomChanged(zoom, false, true);
        },
        child: IconButton(
          padding: buttonPadding,
          style: buttonStyle,
          constraints: buttonConstraints,
          iconSize: buttonIconSize,
          tooltip: zoomInTooltip,
          icon: const Icon(Icons.zoom_in),
          color: foregroundColor,

          onPressed: () {
            final newZoom = (zoom + step).clamp(minZoom, maxZoom);
            onZoomChanged(newZoom, false, false);
          },
        ),
      ),
      slider,
      GestureDetector(
        onLongPressStart: (details) {
          onZoomChanged(minZoom, false, true);
        },
        onLongPressEnd: (details) {
          onZoomChanged(zoom, false, true);
        },
        child: IconButton(
          padding: buttonPadding,
          style: buttonStyle,
          constraints: buttonConstraints,
          iconSize: buttonIconSize,
          tooltip: zoomOutTooltip,
          icon: const Icon(Icons.zoom_out),
          color: foregroundColor,

          onPressed: () {
            final newZoom = (zoom - step).clamp(minZoom, maxZoom);
            onZoomChanged(newZoom, false, false);
          },
        ),
      ),
    ];
    if (direction == Axis.horizontal) {
      children = children.reversed.toList();
    }
    return Flex(
      spacing: 6,
      direction: direction,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}
