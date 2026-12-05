part of 'layout_board.dart';

/// 只读图片的宽高,不解出整张图。读不了返回 null。
Future<({int width, int height})?> _imageSize(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final d = await ui.ImageDescriptor.encoded(buffer);
    final size = (width: d.width, height: d.height);
    d.dispose();
    buffer.dispose();
    return size;
  } on Object {
    return null;
  }
}

int _rank(String layer) => layoutLayers.indexOf(layer);

/// 按前后排好:第 0 个在最前面,前景、中景、后景依次往后,同一层里保持原来的先后
/// (`mergeSort` 是稳定排序)。画布倒着画,后画的盖住先画的。
List<LayoutBox> stacked(List<LayoutBox> boxes) {
  final out = [...boxes];
  mergeSort(out, compare: (a, b) => _rank(b.layer) - _rank(a.layer));
  return out;
}

/// 记操作时怎么叫第 [i] 块:有名字用名字。
String boxName(LayoutBox b, int i) =>
    b.name.trim().isEmpty ? tr('第 {0} 块', [i + 1]) : b.name.trim();

/// 说给模型听的图层名。
const _layerNames = {'back': '后景', 'middle': '中景', 'front': '前景'};

bool _validSide(Object? v) =>
    v is int && v >= minLayoutSide && v <= maxLayoutSide;
