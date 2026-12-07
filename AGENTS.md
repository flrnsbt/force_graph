# force_graph

## Web isolate workers (important)

`web/performSpringEmbedderLayoutIsolate.js` and `web/performDistanceLayoutIsolate.js`
are **generated artifacts** compiled from `lib/src/graph_builder/*_embedder.dart` /
`distance.dart` via `isolate_manager_generator`. They are bundled as Flutter assets
and are what actually runs on web — the Dart source is NOT used directly.

After changing any `@isolateManagerCustomWorker` function, regenerate with:

```sh
dart run isolate_manager_generator
```


## Verify

- `flutter test` (root package tests)
- `cd example && flutter test` (includes `test/layout_overlap_test.dart`, which
  asserts spring-embedder layouts leave no overlapping nodes)
- `flutter analyze`
