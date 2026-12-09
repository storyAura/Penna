import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:penna/core/harness/characters/character_card_prompt.dart';
import 'package:penna/core/harness/characters/character_dict.dart';
import 'package:penna/core/harness/characters/official_art.dart';
import 'package:penna/core/harness/providers/llm_http.dart';
import 'package:penna/data/models/app_config.dart';
import 'package:penna/data/services/character_store.dart';
import 'package:penna/ui/features/characters/official_art_dialog.dart';
import 'package:penna/ui/features/studio/studio_view_model.dart';

import 'fixtures.dart';

void main() {
  test('萌百的图按文件名筛:表情、图标、截图、联动不要,带「立绘」的排前面', () {
    expect(
      moegirlCandidates([
        'Emoji 黄金船.png',
        'Icon GoldShip.png',
        'GBF 黄金船.png',
        '黄金船截图.jpg',
        'Logo.svg',
        'GoldShip.jpg',
        '黄金船 立绘.png',
        'voice.ogg',
      ]),
      ['黄金船 立绘.png', 'GoldShip.jpg'],
    );
  });

  test('Gelbooru 的凭证整行粘进来拆成 Key 和 User ID', () {
    expect(parseGelbooruCredentials('&api_key=abc123DEF&user_id=4567'), (
      key: 'abc123DEF',
      user: '4567',
    ));
    expect(parseGelbooruCredentials('abc123'), isNull);
  });

  group('三个来源', () {
    late HttpServer server;
    final seen = <Uri>[];
    setUp(() async {
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        seen.add(req.uri);
        final q = req.uri.queryParameters;
        final res = req.response..headers.contentType = ContentType.json;
        if (req.uri.path == '/posts.json') {
          // 免费账号三个 tag 回 422。
          if (q['tags']!.split(' ').length > 2) {
            res.statusCode = 422;
          } else {
            res.write(
              jsonEncode([
                {'rating': 'e', 'file_url': 'http://x/e.png'},
                {
                  'rating': 'g',
                  'file_url': 'http://x/g.png',
                  'tag_string': 'a',
                },
                {
                  'rating': 's',
                  'file_url': 'http://x/s.png',
                  'tag_string': 'a official_art b',
                },
              ]),
            );
          }
        } else if (req.uri.path == '/index.php') {
          res.write(
            jsonEncode({
              'post': [
                {
                  'file_url': 'http://x/gel.png',
                  'preview_url': 'http://x/t.png',
                },
              ],
            }),
          );
        } else {
          res.write(
            jsonEncode({
              'query': {
                'pages': {
                  '1': {
                    'images': [
                      {'title': 'File:黄金船 立绘.png'},
                      {'title': 'File:Emoji 1.png'},
                    ],
                  },
                },
              },
            }),
          );
        }
        await res.close();
      });
    });
    tearDown(() => server.close(force: true));

    OfficialArt art() {
      final at = 'http://127.0.0.1:${server.port}';
      return OfficialArt(moegirl: at, gelbooru: at, danbooru: at);
    }

    test('Danbooru:带账号先三个 tag,422 就退回两个;只要全年龄和轻微,official_art 排前', () async {
      final a = art();
      final shots = await a.fromDanbooru(
        'gold ship (umamusume)',
        login: 'me',
        key: 'k',
      );
      a.close();
      expect(shots.map((s) => s.full), ['http://x/s.png', 'http://x/g.png']);
      expect(shots.first.official, isTrue);
      expect(seen.map((u) => u.queryParameters['tags']), [
        'gold_ship_(umamusume) official_art tachi-e',
        'gold_ship_(umamusume) tachi-e',
      ]);
    });

    test('Gelbooru 三个 tag 带账号搜;萌百按中文名列页面上的图', () async {
      final a = art();
      final gel = await a.fromGelbooru('gold ship', 'KEY', '42');
      final moe = await a.fromMoegirl('黄金船');
      a.close();
      expect(gel.single.thumb, 'http://x/t.png');
      final q = seen.first.queryParameters;
      expect(q['tags'], startsWith('gold_ship official_art tachi-e'));
      expect(q['api_key'], 'KEY');
      expect(q['user_id'], '42');
      expect(
        moe.single.full,
        endsWith('/Special:FilePath/${Uri.encodeComponent('黄金船 立绘.png')}'),
      );
    });
  });

  test('「用户自定义」和挂着的内置 tag 存得住、导得出,Agent 查到时看得到', () async {
    final dir = Directory.systemTemp.createTempSync('penna_art');
    CharacterStore(dir).put(
      name: 'gold ship (umamusume)',
      prompt: 'grey hair',
      custom: 'Gold Ship has grey hair. She wears a white jacket.',
      tag: 'gold ship (umamusume)',
    );
    final again = CharacterStore(dir);
    await again.load();
    final card = again.cards.single;
    expect(card.custom, startsWith('Gold Ship has grey hair'));
    expect(card.tag, 'gold ship (umamusume)');
    expect(again.exportJson(), contains('"Custom"'));
    final text = formatCharacterResults({
      'gold ship': [
        (
          name: card.name,
          series: card.ip,
          looks: '',
          outfit: card.clothing,
          prompt: card.prompt,
          intro: card.intro,
          outfits: card.outfits,
          alias: card.alias,
          custom: card.custom,
        ),
      ],
    });
    expect(text, contains('用户自定义:Gold Ship has grey hair'));
    dir.deleteSync(recursive: true);
  });

  test('Agent 写的名字对上角色:先「我的」(名字、别名、挂的 tag),再内置', () {
    final dict = CharacterDict.parse(
      'gawr gura\thololive\t1girl, shark girl\tblue hoodie\t噶呜·古拉, gura\n',
    );
    final store = CharacterStore()
      ..put(name: '小绿', alias: 'midori', prompt: '1girl, green hair');
    expect(findArtTarget('midori', store, dict)?.card?.name, '小绿');
    expect(findArtTarget('噶呜·古拉', store, dict)?.hit?.name, 'gawr gura');
    expect(findArtTarget('没有这个人', store, dict), isNull);
  });

  test('写几版描述:三种侧重各不一样,超出的按最后一种', () {
    final a = characterCardPrompt('gura', 'hololive');
    final b = characterCardPrompt('gura', 'hololive', variant: 1);
    final c = characterCardPrompt('gura', 'hololive', variant: 2);
    expect({a, b, c}.length, 3);
    expect(characterCardPrompt('gura', 'hololive', variant: 9), c);
    expect(AppConfig.fromJson(const {'artVersions': 7}).artVersions, 3);
    expect(const AppConfig().artVersions, 1);
  });

  test('找立绘的说明只在实验性功能开着时进系统提示', () async {
    final seen = <LlmRequest>[];
    final service = tempConfig();
    service.update(
      service.config.putLlm(
        const LlmProfile(id: 'a', name: 'A', baseUrl: 'http://a', model: 'm'),
      ),
    );
    final vm = StudioViewModel(
      config: service,
      streamChat: (req) {
        seen.add(req);
        return Stream.value('好');
      },
    );
    expect(vm.findArtGuide, isEmpty);
    vm.send('一');
    await pumpEventQueue();
    expect(seen.last.messages.first['content'], isNot(contains('<find-art>')));
    service.update(service.config.copyWith(officialArt: true));
    vm.send('二');
    await pumpEventQueue();
    expect(seen.last.messages.first['content'], contains('<find-art>'));
  });
}
