import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// A delegate for computing the layout of a tooltip to be displayed above or
/// below a target specified in the global coordinate system.
class _TooltipPositionDelegate extends SingleChildLayoutDelegate {
  /// Creates a delegate for computing the layout of a tooltip.
  _TooltipPositionDelegate({
    required this.target,
    required this.offset,
    required this.preferBelow,
    required this.margin,
  });

  /// The offset of the target the tooltip is positioned near in the global
  /// coordinate system.
  final Offset target;

  final Offset offset;

  /// Whether the tooltip is displayed below its widget by default.
  ///
  /// If there is insufficient space to display the tooltip in the preferred
  /// direction, the tooltip will be displayed in the opposite direction.
  final bool preferBelow;

  final double margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    return positionDependentBox(
      size: size,
      childSize: childSize,
      target: target,
      offset: offset,
      preferBelow: preferBelow,
      margin: margin,
    );
  }

  Offset positionDependentBox({
    required Size size,
    required Size childSize,
    required Offset target,
    required bool preferBelow,
    Offset offset = Offset.zero,
    double margin = 10.0,
  }) {
    // VERTICAL DIRECTION
    final bool fitsBelow =
        target.dy + offset.dy + childSize.height <= size.height - margin;
    final bool fitsAbove = target.dy - offset.dy - childSize.height >= margin;
    final bool fitsNone = !fitsAbove && !fitsBelow;
    final bool tooltipBelow = fitsAbove == fitsBelow ? preferBelow : fitsBelow;
    final double maxTop = math.max(
      margin,
      size.height - childSize.height - margin,
    );
    final double y;
    if (tooltipBelow) {
      if (fitsNone) {
        y = clampDouble(target.dy + offset.dy, margin, maxTop);
      } else {
        y = clampDouble(target.dy + offset.dy, margin, size.height - margin);
      }
    } else {
      y = clampDouble(target.dy - offset.dy - childSize.height, margin, maxTop);
    }

    // HORIZONTAL DIRECTION
    final double maxLeft = size.width - childSize.width;
    final double x = maxLeft <= 2 * margin
        ? maxLeft / 2.0
        : clampDouble(
            target.dx + offset.dx - childSize.width / 2,
            margin,
            maxLeft - margin,
          );
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_TooltipPositionDelegate oldDelegate) {
    return target != oldDelegate.target ||
        offset != oldDelegate.offset ||
        preferBelow != oldDelegate.preferBelow ||
        margin != oldDelegate.margin;
  }
}

/// Positions [child] near [target] (in the parent's coordinate space),
/// flipping above/below based on available space.
///
/// Used internally by [ForceGraphWidget] for node/edge/context-menu
/// overlays; exposed publicly for custom overlays.
class TooltipPositionedWidget extends StatelessWidget {
  /// Creates a [TooltipPositionedWidget].
  const TooltipPositionedWidget({
    super.key,
    required this.child,
    required this.target,
    this.offset = Offset.zero,
    this.preferBelow = true,
    this.margin = 10.0,
  });

  /// The widget to position.
  final Widget child;

  /// Anchor point in the parent's coordinate space.
  final Offset target;

  /// Additional offset applied to [target] before positioning.
  final Offset offset;

  /// Whether to prefer placing the child below [target] when both directions
  /// fit.
  final bool preferBelow;

  /// Minimum distance kept from the parent's edges.
  final double margin;

  @override
  Widget build(BuildContext context) {
    return CustomSingleChildLayout(
      delegate: _TooltipPositionDelegate(
        target: target,
        offset: offset,
        preferBelow: preferBelow,
        margin: margin,
      ),
      child: child,
    );
  }
}
