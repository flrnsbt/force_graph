import 'package:material_ui/material_ui.dart';
import 'package:force_graph/force_graph.dart';
import 'package:example/datasets.dart';

/// Entry point for generating README screenshots.
///
/// On web, dataset and layout are read from URL query parameters, e.g.
/// `/?dataset=knowledge&layout=spring`. `--dart-define=DATASET=` /
/// `--dart-define=LAYOUT=` work as fallbacks for non-web targets.
void main() {
  runApp(const ScreenshotApp());
}

const _datasetDefine = String.fromEnvironment(
  'DATASET',
  defaultValue: 'knowledge',
);
const _layoutDefine = String.fromEnvironment('LAYOUT', defaultValue: 'spring');

String _param(String key, String fallback) {
  final fromUrl = Uri.base.queryParameters[key];
  if (fromUrl != null && fromUrl.isNotEmpty) return fromUrl;
  return fallback;
}

class ScreenshotApp extends StatefulWidget {
  const ScreenshotApp({super.key});

  @override
  State<ScreenshotApp> createState() => _ScreenshotAppState();
}

class _ScreenshotAppState extends State<ScreenshotApp> {
  late final ForceGraphController _controller;

  @override
  void initState() {
    super.initState();
    final datasetId = _param('dataset', _datasetDefine);
    final layout = _param('layout', _layoutDefine);
    final dataset = ExampleDatasets.all.firstWhere(
      (d) => d.id == datasetId,
      orElse: () => ExampleDatasets.all.first,
    );
    _controller = ForceGraphController(
      nodes: dataset.generator(),
      graphBuilder: _builderFor(layout),
      maxSelection: null,
      maxZoom: 5,
      nodeLabelVisibility: NodeLabelVisibility.hoveredOrSelected,
      edgeHighlightColor: const Color(0xFFA855F7),
      enableAutoCenterOnNodeSelection: false,
    );
  }

  static ForceDirectedGraphBuilder _builderFor(String layout) {
    switch (layout) {
      case 'circular':
        return CircularGraphBuilder();
      case 'hierarchical':
        return HierarchicalGraphBuilder(
          horizontalSpacing: 120,
          verticalSpacing: 110,
        );
      case 'distance':
        return DistanceGraphBuilder(minDistance: 90, maxDistance: 260);
      case 'spring':
      default:
        return SpringEmbedderGraphBuilder(
          iterations: 800,
          repulsion: 12,
          attraction: 10,
        );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF818CF8),
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: Scaffold(
        body: ForceGraphWidget(controller: _controller, showControlBar: true),
      ),
    );
  }
}
