import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:example/datasets.dart';

void main() {
  for (final dataset in [
    ExampleDatasets.knowledgeGraph,
    ExampleDatasets.playground,
  ]) {
    test(
      '${dataset.id}: spring embedder leaves no overlapping nodes',
      () async {
        final builder = dataset.defaultBuilder();
        final nodes = dataset.generator();
        await builder.performLayout(nodes, const Size(1600, 1000));
        final positioned = builder.getNodes();

        final entries = positioned.entries.toList();
        var overlaps = 0;
        var minRatio = double.infinity;
        for (var i = 0; i < entries.length; i++) {
          for (var j = i + 1; j < entries.length; j++) {
            final a = entries[i];
            final b = entries[j];
            final dist = a.value.distanceTo(b.value);
            final minDist = a.key.radius + b.key.radius;
            final ratio = dist / minDist;
            if (ratio < minRatio) minRatio = ratio;
            if (dist < minDist) {
              overlaps++;
              // ignore: avoid_print
              print(
                'OVERLAP ${a.key.iD}-${b.key.iD}: dist=$dist '
                'minDist=$minDist',
              );
            }
          }
        }
        var minX = double.infinity, minY = double.infinity;
        var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
        for (final e in positioned.entries) {
          minX = min(minX, e.value.x);
          maxX = max(maxX, e.value.x);
          minY = min(minY, e.value.y);
          maxY = max(maxY, e.value.y);
        }
        var minPair = double.infinity;
        for (var i = 0; i < entries.length; i++) {
          for (var j = i + 1; j < entries.length; j++) {
            final d = entries[i].value.distanceTo(entries[j].value);
            if (d < minPair) minPair = d;
          }
        }
        // ignore: avoid_print
        print(
          '${dataset.id}: overlaps=$overlaps minRatio=$minRatio '
          'bounds=(${maxX - minX}x${maxY - minY}) minPairDist=$minPair',
        );
        expect(overlaps, 0);
      },
    );
  }
}
