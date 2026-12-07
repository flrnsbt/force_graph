# force_graph example

A showcase Flutter app demonstrating every major feature of the `force_graph`
package.

## Run it

```sh
cd example
flutter run -d macos   # or -d chrome / -d windows / -d linux
```

## What's inside

- **Datasets** (`lib/datasets.dart`) — four built-in graphs:
  - *AI Knowledge Graph* — categorized concepts (Core AI, ML, Deep Learning,
    NLP, CV, Infrastructure) with styled, labeled edges.
  - *Dependency Graph* — package/module dependencies, best viewed with the
    Hierarchical layout.
  - *Social Network* — symmetric relationships, suited to the Circular layout.
  - *Playground* — a small mixed graph for experimenting.
- **Layout switching** — Spring Embedder, Distance, Hierarchical and Circular
    builders are selectable at runtime from the top bar or the settings sheet.
- **Search** — live node search by ID/title/payload with dimming
    (`highlightNodes`) and camera focus.
- **Selection** — click, shift-click, and drag box-select; a side inspector
    panel shows selected nodes and their neighbors.
- **Context menus** — right-click a node (focus, pin, highlight neighbors,
    inspect, delete) or the canvas (add node, recenter, select/clear).
- **Node inspector** (`lib/widgets/node_inspector.dart`) — edit-free detail
    view for selected nodes.
- **Settings sheet** (`lib/widgets/settings_dialog.dart`) — physics and
    appearance knobs wired to the controller.
- **Add-node dialog** (`lib/widgets/add_node_dialog.dart`) — create nodes at
    the cursor's world position with `controller.addNode`.
- **Theming** — full light/dark `GraphComponentStyle` variants per dataset.

## Layout

```
lib/
  main.dart            App shell, top bar, graph wiring, context menus
  datasets.dart        GraphDataset definitions and node/edge generators
  widgets/
    add_node_dialog.dart
    node_inspector.dart
    settings_dialog.dart
```
