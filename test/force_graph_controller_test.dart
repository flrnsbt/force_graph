import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:force_graph/force_graph.dart';
import 'package:forge2d/forge2d.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ForceGraphController tests', () {
    test('dynamic node and edge creation', () {
      final controller = ForceGraphController();
      controller.updateCanvasSize(const Size(800, 600));

      controller.addNode(
        ForceGraphNodeData.from(id: 'root', title: 'Root Node'),
      );

      // Add dynamic node
      final childNode = controller.addNode(
        ForceGraphNodeData.from(id: 'child-1', title: 'Child 1', pinned: true),
        position: Vector2(5, 5),
      );

      expect(childNode.iD, 'child-1');
      expect(childNode.isPinned, isTrue);

      // Add dynamic edge
      final edge = controller.addEdge(
        ForceGraphEdgeData.from(
          source: 'root',
          target: 'child-1',
          similarity: 0.8,
          directed: true,
          label: 'parent-of',
        ),
      );

      expect(edge, isNotNull);
      expect(edge!.data.source, 'root');
      expect(edge.data.target, 'child-1');
      expect(edge.data.directed, isTrue);
    });

    test('searchNodes finds by id and title', () {
      final controller = ForceGraphController();
      controller.updateCanvasSize(const Size(800, 600));

      controller.addNode(
        ForceGraphNodeData.from(
          id: 'auth_service',
          title: 'Authentication Service',
        ),
      );
      controller.addNode(
        ForceGraphNodeData.from(id: 'db_pg', title: 'PostgreSQL Database'),
      );
      controller.addNode(
        ForceGraphNodeData.from(id: 'cache_redis', title: 'Redis Cache'),
      );
      controller.addNode(
        ForceGraphNodeData.from(id: 'api_gw', title: 'API Gateway'),
      );

      final searchResults = controller.searchNodes('auth');
      expect(searchResults.any((n) => n.iD == 'auth_service'), isTrue);

      final searchByTitle = controller.searchNodes('postgres');
      expect(searchByTitle.any((n) => n.iD == 'db_pg'), isTrue);

      final noResults = controller.searchNodes('nonexistent_xyz');
      expect(noResults, isEmpty);
    });

    test('node pinning toggles physics body type', () {
      final controller = ForceGraphController();
      controller.updateCanvasSize(const Size(800, 600));

      final node = controller.addNode(
        ForceGraphNodeData.from(id: 'pin_test', title: 'Pin Test'),
      );

      expect(node.isPinned, isFalse);
      expect(node.body.bodyType, BodyType.dynamic);

      node.setPinned(true);
      expect(node.isPinned, isTrue);
      expect(node.body.bodyType, BodyType.static);

      node.togglePinned();
      expect(node.isPinned, isFalse);
      expect(node.body.bodyType, BodyType.dynamic);
    });

    test('highlightNodes and resetHighlights adjust opacities', () {
      final controller = ForceGraphController();
      controller.updateCanvasSize(const Size(800, 600));

      final n1 = controller.addNode(
        ForceGraphNodeData.from(id: '1', title: 'One'),
      );
      final n2 = controller.addNode(
        ForceGraphNodeData.from(id: '2', title: 'Two'),
      );

      controller.highlightNodes(['1']);
      expect(n1.opacity, 1.0);
      expect(n2.opacity, lessThan(1.0));

      controller.resetHighlights();
      expect(n1.opacity, 1.0);
      expect(n2.opacity, 1.0);
    });

    test('edgeHighlightColor and nodeLabelVisibility configurable', () {
      final controller = ForceGraphController(
        edgeHighlightColor: Colors.teal,
        nodeLabelVisibility: NodeLabelVisibility.hoveredOrSelected,
      );

      expect(controller.edgeHighlightColor, Colors.teal);
      expect(
        controller.nodeLabelVisibility,
        NodeLabelVisibility.hoveredOrSelected,
      );

      controller.nodeLabelVisibility = NodeLabelVisibility.always;
      expect(controller.nodeLabelVisibility, NodeLabelVisibility.always);
    });

    test(
      'removeNode with removeNodeCascade=false removes orphaned nodes from controller',
      () {
        final controller = ForceGraphController(removeNodeCascade: false);
        controller.updateCanvasSize(const Size(800, 600));

        controller.addNode(ForceGraphNodeData.from(id: 'a'));
        controller.addNode(ForceGraphNodeData.from(id: 'b'));
        controller.addEdge(
          ForceGraphEdgeData.from(source: 'a', target: 'b', similarity: 0.5),
        );

        final removed = controller.removeNode('a');
        expect(removed, containsAll(['a', 'b']));
        expect(controller.getNodeOrNull('a'), isNull);
        expect(controller.getNodeOrNull('b'), isNull);
        expect(controller.nodes, isEmpty);
      },
    );

    test(
      'removeNode with cascade skips non-removable neighbors without aborting',
      () {
        final controller = ForceGraphController(removeNodeCascade: true);
        controller.updateCanvasSize(const Size(800, 600));

        controller.addNode(ForceGraphNodeData.from(id: 'hub'));
        controller.addNode(
          ForceGraphNodeData.from(id: 'locked', removable: false),
        );
        controller.addNode(
          ForceGraphNodeData.from(id: 'leaf', removable: true),
        );
        controller.addEdge(
          ForceGraphEdgeData.from(
            source: 'hub',
            target: 'locked',
            similarity: 0.5,
          ),
        );
        controller.addEdge(
          ForceGraphEdgeData.from(
            source: 'hub',
            target: 'leaf',
            similarity: 0.5,
          ),
        );

        final removed = controller.removeNode('hub');
        expect(removed, containsAll(['hub', 'leaf']));
        expect(removed, isNot(contains('locked')));
        expect(controller.getNodeOrNull('locked'), isNotNull);
        expect(controller.getNodeOrNull('leaf'), isNull);
      },
    );

    test('removeNode clears hover and survives dragging', () {
      final controller = ForceGraphController();
      controller.updateCanvasSize(const Size(800, 600));

      final node = controller.addNode(
        ForceGraphNodeData.from(id: 'drag_me'),
        position: Vector2(10, 10),
      );
      controller.hoverNode('drag_me');
      controller.startDragging(node.body, Vector2(10, 10));

      expect(() => controller.removeNode('drag_me'), returnsNormally);
      expect(controller.isHovering, isFalse);
      expect(controller.hoveredNode, isNull);
      expect(controller.isDraggingNode, isFalse);
    });

    test('hoverNode updates state before listener and notifies on clear', () {
      final controller = ForceGraphController();
      controller.updateCanvasSize(const Size(800, 600));
      controller.addNode(ForceGraphNodeData.from(id: 'n1'));

      final events = <(String?, bool?)>[];
      controller.addOnHoverListener((node, _) {
        events.add((controller.hoveredNode?.iD, node?.hovered));
      });

      expect(controller.hoverNode('n1'), isTrue);
      expect(controller.hoverNode(null), isTrue);
      expect(events, [('n1', true), (null, null)]);
    });

    testWidgets('enableSelection=false prevents tap selection', (tester) async {
      final controller = ForceGraphController(
        enableSelection: false,
        nodes: [ForceGraphNodeData.from(id: 'n1', title: 'N1', radius: 30)],
        graphBuilder: CircularGraphBuilder(radius: 0),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ForceGraphWidget(controller: controller)),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final node = controller.getNode('n1');
      final screenPos = controller.viewportController.worldToScreen(
        node.position,
      );
      await tester.tapAt(screenPos);
      await tester.pump();
      expect(controller.selectedNodes, isEmpty);
    });

    test('startNodesAutoMove enables autoMove even when initially false', () {
      final controller = ForceGraphController(enableNodesAutoMove: false);
      controller.updateCanvasSize(const Size(800, 600));
      final node = controller.addNode(ForceGraphNodeData.from(id: 'n1'));

      expect(controller.enableNodesAutoMove, isFalse);
      expect(node.enableAutoMove, isFalse);

      controller.startNodesAutoMove();
      expect(controller.enableNodesAutoMove, isTrue);
      expect(node.enableAutoMove, isTrue);

      controller.stopNodesAutoMove();
      expect(controller.enableNodesAutoMove, isFalse);
      expect(node.enableAutoMove, isFalse);
    });

    test(
      'addEdge handles const empty edges list and reload before size',
      () async {
        final controller = ForceGraphController();
        await expectLater(controller.reload(), completes);

        controller.updateCanvasSize(const Size(800, 600));
        controller.addNode(
          const ForceGraphNodeData(
            'a',
            [],
            GraphComponentStyle.none,
            'A',
            null,
            10.0,
            true,
            null,
            null,
            null,
            null,
          ),
        );
        controller.addNode(ForceGraphNodeData.from(id: 'b'));

        final edge = controller.addEdge(
          ForceGraphEdgeData.from(source: 'a', target: 'b', similarity: 0.7),
        );
        expect(edge, isNotNull);
        expect(controller.getNode('a').data.edges.length, 1);
      },
    );

    testWidgets(
      'unselected edges remain visibly dimmed when a node is selected',
      (tester) async {
        final controller = ForceGraphController(scale: 1, initialZoom: 1);
        controller.updateCanvasSize(const Size(100, 100));

        controller.addNode(
          ForceGraphNodeData.from(id: 'a'),
          position: Vector2(0, 0),
        );
        controller.addNode(
          ForceGraphNodeData.from(id: 'b'),
          position: Vector2(20, 0),
        );
        controller.addNode(
          ForceGraphNodeData.from(id: 'c'),
          position: Vector2(5, 50),
        );
        controller.addNode(
          ForceGraphNodeData.from(id: 'd'),
          position: Vector2(95, 50),
        );

        controller.addEdge(
          ForceGraphEdgeData.from(source: 'a', target: 'b', similarity: 0.8),
        );
        final otherEdge = controller.addEdge(
          ForceGraphEdgeData.from(
            source: 'c',
            target: 'd',
            similarity: 0.8,
            weight: 4.0,
            style: GraphComponentStyle.from(
              color: Colors.white.withValues(alpha: 0.4),
            ),
          ),
        )!;

        controller.selectNode('a', animateToCenter: false);
        expect(otherEdge.hidden, isTrue);

        late BuildContext capturedContext;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final byteData = await tester.runAsync(() async {
          final recorder = PictureRecorder();
          final canvas = Canvas(recorder);
          otherEdge.draw(canvas, capturedContext);
          final picture = recorder.endRecording();
          final image = await picture.toImage(100, 100);
          return image.toByteData();
        });

        // Pixel at (50, 50) lies on edge c(5,50)->d(95,50).
        // With 0.4 base alpha * 0.5 default edgeHiddenOpacity = 0.2 (~51/255),
        // it should be clearly visible (>> old 0.4 * 0.05 = ~5/255).
        final offset = (50 * 100 + 50) * 4;
        final alpha = byteData!.getUint8(offset + 3);
        expect(alpha, greaterThan(30));
      },
    );
  });
}
