import '../../../l10n/l10n.dart';

/// 一套服装现成的几种部件(2026-12-26 用户要求按需分上、中、下);别的由用户自己起名。
const outfitPartNames = ['上', '中', '下', '全身'];

/// 部件名在界面上怎么写:现成的几种跟着语言走,用户起的照原样。
String outfitPartName(String name) => switch (name) {
  '上' => tr('上'),
  '中' => tr('中'),
  '下' => tr('下'),
  '全身' => tr('全身'),
  _ => name,
};
