import 'dart:math';

import 'package:force_graph/src/graph_builder/data.dart';
import 'package:isolate_manager/isolate_manager.dart';

List<Point<double>> _circleIntersections(Point a, num r1, Point b, num r2) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final d = sqrt(dx * dx + dy * dy);

  if (d > r1 + r2 || d < (r1 - r2).abs() || d == 0) return [];

  final aPart = (r1 * r1 - r2 * r2 + d * d) / (2 * d);
  final hSq = max(0.0, r1 * r1 - aPart * aPart);
  final h = sqrt(hSq);
  final xm = a.x + aPart * dx / d;
  final ym = a.y + aPart * dy / d;
  final rx = -dy * (h / d);
  final ry = dx * (h / d);

  return [Point(xm + rx, ym + ry), Point(xm - rx, ym - ry)];
}

extension PointOps on Point<double> {
  double get magnitude => sqrt(x * x + y * y);
  Point<double> operator -(Point<double> other) =>
      Point(x - other.x, y - other.y);
  double distanceTo(Point<double> other) => (this - other).magnitude;
}

@pragma('vm:entry-point')
@isolateManagerCustomWorker
void performDistanceLayoutIsolate(dynamic input) {
  IsolateManagerFunction.customFunction<ImMap, ImMap>(
    input,
    onEvent: (controller, ImMap input) {
      final unwrappedInput = input.toUnwrappedMap();
      final positions = <String, Point<double>>{};
      final edges = <ForceGraphEdgeDataMap>[];
      final rawNodes = unwrappedInput['nodes'];
      final minDistance = (unwrappedInput['minDistance'] as num).toDouble();
      final tolerance = (unwrappedInput['tolerance'] as num).toDouble();
      final preserved = unwrappedInput['positionsToPreserve'] as Map?;

      if (preserved != null) {
        for (final entry in preserved.entries) {
          final id = entry.key;
          final pos = entry.value;
          if (id is String &&
              pos is Map &&
              pos['x'] is num &&
              pos['y'] is num) {
            positions[id] = Point<double>(
              (pos['x'] as num).toDouble(),
              (pos['y'] as num).toDouble(),
            );
          }
        }
      }

      if (rawNodes is Iterable) {
        for (final n in rawNodes) {
          final node = ForceGraphNodeDataMap.from(n);

          for (final edge in node.edges) {
            if (edge.source != edge.target) {
              edges.add(edge);
            }
          }
        }
      }

      final placed = positions.keys.toSet();

      while (edges.isNotEmpty) {
        final first = edges.removeAt(0);
        if (!positions.containsKey(first.source) &&
            !positions.containsKey(first.target)) {
          final startX = positions.isEmpty
              ? 0.0
              : positions.values.map((p) => p.x).reduce(max) +
                    minDistance * 2.0;
          positions[first.source] = Point(startX, 0.0);
          positions[first.target] = Point(startX + first.distance, 0.0);
        } else if (!positions.containsKey(first.source)) {
          final tPos = positions[first.target]!;
          positions[first.source] = Point(tPos.x + first.distance, tPos.y);
        } else if (!positions.containsKey(first.target)) {
          final sPos = positions[first.source]!;
          positions[first.target] = Point(sPos.x + first.distance, sPos.y);
        }
        placed.addAll([first.source, first.target]);

        bool progress = true;

        while (edges.isNotEmpty && progress) {
          progress = false;

          for (int i = 0; i < edges.length;) {
            final edge = edges[i];
            final sourcePlaced = positions.containsKey(edge.source);
            final targetPlaced = positions.containsKey(edge.target);

            if (sourcePlaced && targetPlaced) {
              edges.removeAt(i);
              continue;
            }

            if (sourcePlaced || targetPlaced) {
              final knownId = sourcePlaced ? edge.source : edge.target;
              final unknownId = sourcePlaced ? edge.target : edge.source;

              if (positions.containsKey(unknownId)) {
                edges.removeAt(i);
                continue;
              }

              final knownPos = positions[knownId]!;
              final dist = edge.distance;

              final otherEdge = edges.firstWhere(
                (e) =>
                    !identical(e, edge) &&
                    ((e.source == unknownId &&
                            positions.containsKey(e.target)) ||
                        (e.target == unknownId &&
                            positions.containsKey(e.source))),
                orElse: () => edge,
              );

              final hasSecond = !identical(otherEdge, edge);

              if (hasSecond) {
                final known2Id = otherEdge.source == unknownId
                    ? otherEdge.target
                    : otherEdge.source;
                final known2Pos = positions[known2Id]!;
                final dist2 = otherEdge.distance;

                final points = _circleIntersections(
                  knownPos,
                  dist,
                  known2Pos,
                  dist2,
                );

                if (points.isNotEmpty) {
                  final selected = points.firstWhere(
                    (p) => positions.values.every(
                      (existing) =>
                          existing == knownPos ||
                          existing == known2Pos ||
                          p.distanceTo(existing) > minDistance,
                    ),
                    orElse: () => points.reduce((a, b) => a.y > b.y ? a : b),
                  );
                  positions[unknownId] = selected;
                  placed.add(unknownId);
                  edges.removeAt(i);
                  progress = true;
                  continue;
                }

                if ((knownPos.distanceTo(known2Pos) - (dist + dist2)).abs() <
                    tolerance) {
                  final total = dist + dist2;
                  final t = total > 0 ? dist / total : 0.5;
                  final fallback = Point(
                    knownPos.x + (known2Pos.x - knownPos.x) * t,
                    knownPos.y + (known2Pos.y - knownPos.y) * t,
                  );
                  positions[unknownId] = fallback;
                  placed.add(unknownId);
                  edges.removeAt(i);
                  progress = true;
                  continue;
                }
              }

              final candidate = Point(knownPos.x, knownPos.y + dist);
              final hasCollision = positions.values.any(
                (existing) => candidate.distanceTo(existing) < minDistance,
              );
              positions[unknownId] = hasCollision
                  ? Point(knownPos.x + dist, knownPos.y)
                  : candidate;

              placed.add(unknownId);
              edges.removeAt(i);
              progress = true;
              continue;
            }

            i++;
          }
        }
      }

      // Ensure all nodes have assigned positions even if disconnected
      if (rawNodes is Iterable) {
        final rand = Random(42);
        for (final n in rawNodes) {
          final id = n['id'] as String;
          if (!positions.containsKey(id)) {
            final angle = rand.nextDouble() * 2 * pi;
            final dist = minDistance * (2.0 + rand.nextDouble() * 3.0);
            positions[id] = Point(dist * cos(angle), dist * sin(angle));
          }
        }
      }

      return ImMap.wrap({
        'positions': {
          for (final e in positions.entries)
            e.key: {'x': e.value.x.toDouble(), 'y': e.value.y.toDouble()},
        },
        'final': true,
        'minimumSpacing': minDistance,
      });
    },
  );
}
