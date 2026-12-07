import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:force_graph/force_graph.dart';

void main() {
  group('GraphBuilder tests', () {
    test('CircularGraphBuilder positions nodes symmetrically', () async {
      final builder = CircularGraphBuilder(radius: 100);
      final nodes = [
        ForceGraphNodeData.from(id: 'n1', title: 'Node 1'),
        ForceGraphNodeData.from(id: 'n2', title: 'Node 2'),
        ForceGraphNodeData.from(id: 'n3', title: 'Node 3'),
        ForceGraphNodeData.from(id: 'n4', title: 'Node 4'),
      ];

      await builder.performLayout(nodes, const Size(400, 400));
      final positionedNodes = builder.getNodes();

      expect(positionedNodes.length, 4);
      for (final pos in positionedNodes.values) {
        expect(pos.x.isFinite, isTrue);
        expect(pos.y.isFinite, isTrue);
      }
    });

    test('HierarchicalGraphBuilder generates layered positions', () async {
      final builder = HierarchicalGraphBuilder(
        horizontalSpacing: 50,
        verticalSpacing: 50,
      );
      final nodes = [
        ForceGraphNodeData.from(
          id: 'root',
          title: 'Root',
          edges: [
            ForceGraphEdgeData.from(
              source: 'root',
              target: 'child1',
              similarity: 1,
            ),
            ForceGraphEdgeData.from(
              source: 'root',
              target: 'child2',
              similarity: 1,
            ),
          ],
        ),
        ForceGraphNodeData.from(id: 'child1', title: 'Child 1'),
        ForceGraphNodeData.from(id: 'child2', title: 'Child 2'),
      ];

      await builder.performLayout(nodes, const Size(400, 400));
      final positionedNodes = builder.getNodes();

      expect(positionedNodes.length, 3);
      for (final pos in positionedNodes.values) {
        expect(pos.x.isFinite, isTrue);
        expect(pos.y.isFinite, isTrue);
      }
    });
    test(
      'SpringEmbedderGraphBuilder spaces nodes without collapsing',
      () async {
        final builder = SpringEmbedderGraphBuilder(iterations: 80);
        final nodes = [
          ForceGraphNodeData.from(
            id: 'n1',
            title: 'Node 1',
            radius: 18.0,
            edges: [
              ForceGraphEdgeData.from(
                source: 'n1',
                target: 'n2',
                similarity: 0.8,
              ),
              ForceGraphEdgeData.from(
                source: 'n1',
                target: 'n3',
                similarity: 0.8,
              ),
            ],
          ),
          ForceGraphNodeData.from(id: 'n2', title: 'Node 2', radius: 18.0),
          ForceGraphNodeData.from(id: 'n3', title: 'Node 3', radius: 18.0),
        ];

        await builder.performLayout(nodes, const Size(800, 600));
        final positionedNodes = builder.getNodes();

        expect(positionedNodes.length, 3);
        final positions = positionedNodes.values.toList();
        for (int i = 0; i < positions.length; i++) {
          for (int j = i + 1; j < positions.length; j++) {
            final dist = positions[i].distanceTo(positions[j]);
            expect(
              dist,
              greaterThan(30.0),
              reason: 'Nodes $i and $j should not overlap',
            );
          }
        }
      },
    );

    test(
      'DistanceGraphBuilder preserves edge distances across disconnected components',
      () async {
        final builder = DistanceGraphBuilder(minDistance: 80, maxDistance: 200);
        final nodes = [
          ForceGraphNodeData.from(
            id: 'a',
            edges: [
              ForceGraphEdgeData.from(
                source: 'a',
                target: 'b',
                similarity: 1.0,
              ),
            ],
          ),
          ForceGraphNodeData.from(id: 'b'),
          ForceGraphNodeData.from(
            id: 'c',
            edges: [
              ForceGraphEdgeData.from(
                source: 'c',
                target: 'd',
                similarity: 0.0,
              ),
            ],
          ),
          ForceGraphNodeData.from(id: 'd'),
        ];

        await builder.performLayout(nodes, const Size(800, 600));
        final positioned = builder.getNodes();

        final posA = positioned[nodes[0]]!;
        final posB = positioned[nodes[1]]!;
        final posC = positioned[nodes[2]]!;
        final posD = positioned[nodes[3]]!;

        expect(posA.distanceTo(posB), closeTo(80.0, 1.0));
        expect(posC.distanceTo(posD), closeTo(200.0, 1.0));
      },
    );

    test(
      'HierarchicalGraphBuilder ranks nodes by total degree including incoming edges',
      () async {
        final builder = HierarchicalGraphBuilder(
          horizontalSpacing: 100,
          verticalSpacing: 100,
        );
        // 'hub' only receives incoming edges from leaf1, leaf2, leaf3.
        final hub = ForceGraphNodeData.from(id: 'hub');
        final leaf1 = ForceGraphNodeData.from(
          id: 'leaf1',
          edges: [
            ForceGraphEdgeData.from(
              source: 'leaf1',
              target: 'hub',
              similarity: 0.8,
            ),
          ],
        );
        final leaf2 = ForceGraphNodeData.from(
          id: 'leaf2',
          edges: [
            ForceGraphEdgeData.from(
              source: 'leaf2',
              target: 'hub',
              similarity: 0.8,
            ),
          ],
        );
        final leaf3 = ForceGraphNodeData.from(
          id: 'leaf3',
          edges: [
            ForceGraphEdgeData.from(
              source: 'leaf3',
              target: 'hub',
              similarity: 0.8,
            ),
          ],
        );

        await builder.performLayout([
          leaf1,
          leaf2,
          leaf3,
          hub,
        ], const Size(600, 600));
        final positioned = builder.getNodes();
        final hubY = positioned[hub]!.y;
        expect(hubY, lessThan(positioned[leaf1]!.y));
      },
    );

    test(
      'SpringEmbedderGraphBuilder handles empty input and propagates invalid edges',
      () async {
        final builder = SpringEmbedderGraphBuilder(iterations: 20);
        await builder.performLayout([], const Size(400, 400));
        expect(builder.getNodes(), isEmpty);

        final badNodes = [
          ForceGraphNodeData.from(
            id: 'a',
            edges: [
              ForceGraphEdgeData.from(
                source: 'a',
                target: 'missing_node',
                similarity: 0.5,
              ),
            ],
          ),
        ];
        await expectLater(
          builder.performLayout(badNodes, const Size(400, 400)),
          throwsA(anything),
        );
      },
    );
  });
}
