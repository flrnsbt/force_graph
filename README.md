# force_graph

A Flutter package for interactive, force-directed graph visualization powered by
[Forge2D](https://pub.dev/packages/forge2d) physics. Ships with four layout
algorithms, selection, hover tooltips, context menus, and full pan/zoom controls.

## Features

- **Four layout algorithms** — Spring Embedder (default), Distance-based,
  Hierarchical, and Circular. Swap them at runtime via `controller.graphBuilder`.
- Force-directed physics: drag nodes, pin them, and watch the graph settle.
- Box selection (drag on empty space), shift-click multi-select, tap-to-select.
- Node and edge hover tooltips and right-click context menus.
- Animated pan/zoom with keyboard controls (arrow keys, Ctrl/Cmd + arrows).
- Custom node/edge painters, per-theme light/dark styles, labels, and
  directional edges.
- Runtime mutation: `addNode`, `addEdge`, `removeNode`, `loadDataFrom`.
- Search and programmatic highlighting APIs on the controller.
- Layout runs in a background isolate with progress reporting.

## Screenshots

| Spring Embedder | Circular | Hierarchical | Distance |
| --- | --- | --- | --- |
| ![Spring Embedder layout](docs/screenshots/spring-embedder.png) | ![Circular layout](docs/screenshots/circular.png) | ![Hierarchical layout](docs/screenshots/hierarchical.png) | ![Distance layout](docs/screenshots/distance.png) |

## Getting Started

Add the package to your `pubspec.yaml`:

```yaml
dependencies:
  force_graph: latest
```

Import the main widget and controller:

```dart
import 'package:force_graph/force_graph.dart';
```

## Usage

Create your graph data. Edges are declared on a node's `edges` list; each edge
references its endpoints by node ID. `similarity` (0.0–1.0) controls how close
the layout places the two nodes — higher means closer.

```dart
final nodes = [
  ForceGraphNodeData.from(
    id: 'A',
    title: 'Node A',
    radius: 16,
    style: GraphComponentStyle.from(color: Colors.indigo),
    edges: [
      ForceGraphEdgeData.from(
        source: 'A',
        target: 'B',
        similarity: 0.8,
        weight: 2.0,
        directed: true,
        label: 'links to',
      ),
    ],
  ),
  ForceGraphNodeData.from(
    id: 'B',
    title: 'Node B',
    pinned: true, // stays fixed while the simulation runs
  ),
];
```

Initialize the controller and drop the widget into your tree:

```dart
final controller = ForceGraphController(
  nodes: nodes,
  graphBuilder: SpringEmbedderGraphBuilder(iterations: 400),
  nodeLabelVisibility: NodeLabelVisibility.hoveredOrSelected,
);

// React to selection changes.
controller.addOnSelectionChangedListener((selected) {
  debugPrint('Selected: ${selected.map((n) => n.iD).join(', ')}');
});

@override
Widget build(BuildContext context) {
  return Scaffold(
    body: ForceGraphWidget(
      controller: controller,
      nodeTooltipBuilder: (context, node) => Text(node.data.title),
      edgeTooltipBuilder: (context, edge) => Text(
        '${edge.data.source} → ${edge.data.target} '
        '(${(edge.data.similarity * 100).round()}%)',
      ),
    ),
  );
}
```

> **Note:** dispose the controller with your `State` (`controller.dispose()`)
> to stop the physics ticker and free the isolate.

## Layout algorithms

Pass any `ForceDirectedGraphBuilder` to the controller or
`loadDataFrom(..., graphBuilder: ...)`:

```dart
// Organic force-directed layout (default).
SpringEmbedderGraphBuilder(iterations: 800, repulsion: 10, attraction: 0.1);

// Precise edge lengths from similarity scores.
DistanceGraphBuilder(minDistance: 90, maxDistance: 300);

// Static layered layout, sorted by connectivity.
HierarchicalGraphBuilder(horizontalSpacing: 120, verticalSpacing: 110);

// Nodes evenly spaced on a circle (or two rings for large graphs).
CircularGraphBuilder(radius: 200);
```

## Dynamic updates

```dart
// Add a node at the current viewport center (or a given world position).
final node = controller.addNode(
  ForceGraphNodeData.from(id: 'C', title: 'Node C'),
);

// Wire it to an existing node.
controller.addEdge(
  ForceGraphEdgeData.from(source: 'C', target: 'A', similarity: 0.6),
);

// Replace the whole data set (re-runs the layout).
await controller.loadDataFrom(newNodes, graphBuilder: CircularGraphBuilder());

// Remove a node; neighbors are cascaded or re-linked automatically.
controller.removeNode('A');
```

## Customization

- **Selection & highlighting** — `maxSelection`, `selectNodes`,
  `highlightNodes`, `nodeHiddenOpacity`, `edgeHighlightColor`.
- **Labels** — `nodeLabelVisibility` (`always`, `hoveredOrSelected`,
  `selectedOnly`, `never`) or per-node `showLabel`/`labelStyle`.
- **Styles** — `GraphComponentStyle` supports separate light/dark variants
  with fill, border, hover and selected colors.
- **Custom painting** — `NodePainter`/`EdgePainter` on node/edge data; return
  `false` to fall back to the default rendering.
- **Control bar** — reposition via `controlBarAlignment`/`controlBarDirection`,
  restyle via `defaultControlBar*` colors, or replace entirely with
  `customControlBarBuilder`.
- **Tooltips & menus** — `nodeTooltipBuilder`, `edgeTooltipBuilder`,
  `contextMenuBuilder`, `nodeContextMenuBuilder`,
  `onSecondaryTappedNode`.
- **Loading & errors** — `loadingBuilder` receives layout progress;
  `errorBuilder` handles layout failures.

## Example

The [`example`](example/) directory contains a full showcase app: four
datasets (knowledge graph, dependencies, social network, playground), all
four layout algorithms, search, node inspector, context menus, pinning,
adding nodes, and light/dark themes.

## Live Demo

Try the interactive demo at [https://force-graph.pages.dev/](https://force-graph.pages.dev/).

## License

See [LICENSE](LICENSE) for details.

## Contributing

Feel free to open issues or pull requests. For questions, contact the maintainer.
