import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import 'character_store.dart';

/// 「通用」里自带的几套衣服(2026-12-27 用户要求留几套预设),拆成部件好在变量里单用一件。
List<CharacterOutfit> get _outfits => [
  (
    name: tr('水手服'),
    prompt:
        '【上】white short-sleeved sailor blouse with a navy sailor collar edged in two white stripes and a red neckerchief '
        '【下】navy pleated knee-length skirt, white crew socks, brown penny loafers',
  ),
  (
    name: tr('西式制服'),
    prompt:
        '【上】navy single-breasted school blazer with gold buttons over a white collared shirt, a neatly tied burgundy striped necktie '
        '【下】grey plaid trousers, polished black leather shoes',
  ),
  (
    name: tr('休闲卫衣'),
    prompt:
        '【上】oversized light grey pullover hoodie with a front pocket and white drawstrings '
        '【下】straight-leg blue jeans, white low-top canvas sneakers',
  ),
  (
    name: tr('白色连衣裙'),
    prompt: '【全身】white short-sleeved knee-length cotton dress with a round neckline and a slim waist ribbon, flat beige strap sandals',
  ),
  (
    name: tr('黑色西装'),
    prompt:
        '【上】tailored black two-button suit jacket over a crisp white dress shirt, a slim black necktie '
        '【下】pressed black suit trousers, glossy black oxford shoes',
  ),
  (
    name: tr('夏日浴衣'),
    prompt: '【全身】deep indigo cotton yukata with a white morning-glory pattern, a pale yellow obi sash tied at the back, wooden geta sandals',
  ),
];

/// 第一次启动时把随 Penna 带的案例加进角色库:「通用」的几套衣服和角色「故事」
/// (2026-12-27 用户要求内置)。已经有同名的不动,删了不再加回来。
Future<void> addExampleCharacters(CharacterStore store) async {
  if (store.examplesSeen) return;
  final outfits = _outfits;
  final story = parseCharacters(
    await rootBundle.loadString('assets/examples/story.json'),
  ).single;
  final art = await rootBundle.load('assets/examples/story.webp');
  store.addExamples([
    (
      id: 'example-shared',
      entry: (
        name: sharedCard,
        ip: '',
        alias: '',
        intro: '',
        prompt: '',
        clothing: outfits.first.prompt,
        clothingName: outfits.first.name,
        outfits: outfits.sublist(1),
        custom: '',
        tag: '',
        persona: noPersona,
      ),
      image: null,
    ),
    (
      id: storyExample,
      entry: story,
      image: (bytes: art.buffer.asUint8List(), ext: 'webp'),
    ),
  ]);
}
