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
        final tags = q['tags'] ?? '';
        final res = req.response..headers.contentType = ContentType.json;
        Map<String, Object> post(String name, String tags, [String r = 'g']) =>
            {
              'rating': r,
              'file_url': 'http://x/$name.png',
              'preview_url': 'http://x/$name-t.png',
              'tag_string': tags,
              'tags': tags,
            };
        switch (req.uri.path) {
          // Danbooru:用户名 Story_Aura 当成错账号(401);免费账号三个 tag 回 422。
          case '/profile.json':
            if (q['login'] == 'me' && q['api_key'] == 'k') {
              res.write(jsonEncode({'level_string': 'Member'}));
            } else {
              res.statusCode = 401;
            }
          case '/posts.json' when q['login'] == 'Story_Aura':
            res.statusCode = 401;
          case '/posts.json' when tags.split(' ').length > 2:
            res.statusCode = 422;
          case '/posts.json':
            res.write(
              jsonEncode(
                tags.endsWith(' tachi-e')
                    ? [post('tachi', 'tachi-e')]
                    : [
                        post('e', 'official_art', 'e'),
                        post('white', 'official_art white_background', 's'),
                        post('clear', 'official_art transparent_background'),
                        post('tachi', 'official_art tachi-e'),
                      ],
              ),
            );
          // Gelbooru:Key 不对回 401;三个 tag 那组一张都没有(像杏目那样)。
          case '/index.php' when q['api_key'] != 'KEY':
            res.statusCode = 401;
          case '/index.php':
            final hits = switch (tags
                .split(' -rating')
                .first
                .split(' ')
                .skip(1)
                .join(' ')) {
              'tachi-e' => [post('a', 'x tachi-e')],
              'official_art transparent_background' => [
                post('b', 'official_art transparent_background'),
              ],
              'official_art white_background' => [
                post('b', 'official_art transparent_background'),
                post('c', 'official_art white_background'),
              ],
              'official_art' => [post('d', 'official_art')],
              '' => [post('one', 'x')],
              _ => <Map<String, Object>>[],
            };
            res.write(jsonEncode({if (hits.isNotEmpty) 'post': hits}));
          default:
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

    test('Danbooru 免费账号:三个 tag 回 422 就搜两组,汇总去重,按立绘、透明底、白底排,露骨的不要', () async {
      final a = art();
      final r = await a.fromDanbooru(
        'gold ship (umamusume)',
        login: 'me',
        key: 'k',
      );
      a.close();
      expect(r.authFailed, isFalse);
      expect(r.shots.map((s) => s.full), [
        'http://x/tachi.png',
        'http://x/clear.png',
        'http://x/white.png',
      ]);
      expect(
        seen.first.queryParameters['tags'],
        'gold_ship_(umamusume) official_art tachi-e',
      );
      expect(seen.skip(1).map((u) => u.queryParameters['tags']).toSet(), {
        'gold_ship_(umamusume) tachi-e',
        'gold_ship_(umamusume) official_art',
      });
    });

    test('Danbooru 账号没通过(401)就按匿名接着搜;用户名的空格换成下划线', () async {
      final a = art();
      final r = await a.fromDanbooru(
        'gold ship',
        login: 'Story Aura',
        key: 'k',
      );
      a.close();
      expect(r.authFailed, isTrue);
      expect(r.shots, isNotEmpty);
      expect(seen.first.queryParameters['login'], 'Story_Aura');
      expect(seen.last.queryParameters.containsKey('login'), isFalse);
    });

    test('Gelbooru 几组一起搜:三个 tag 没有也照样汇总别的组,去重后立绘在前', () async {
      final a = art();
      final gel = await a.fromGelbooru('almond eye (umamusume)', 'KEY', '42');
      a.close();
      expect(gel.map((s) => s.full), [
        'http://x/a.png',
        'http://x/b.png',
        'http://x/c.png',
        'http://x/d.png',
      ]);
      expect(gel.first.thumb, 'http://x/a-t.png');
      expect(
        seen.map((u) => u.queryParameters['tags']),
        contains(
          'almond_eye_(umamusume) official_art tachi-e '
          '-rating:questionable -rating:explicit',
        ),
      );
      expect(seen.every((u) => u.queryParameters['user_id'] == '42'), isTrue);
    });

    test('设置里的「测试」:对的账号通过并拿到等级,错的抛 401', () async {
      final a = art();
      expect(await a.checkDanbooru('me', 'k'), 'Member');
      await expectLater(
        a.checkDanbooru('me', 'wrong'),
        throwsA(isA<HttpException>().having((e) => e.message, 'm', 'HTTP 401')),
      );
      await a.checkGelbooru('KEY', '42');
      await expectLater(
        a.checkGelbooru('nope', '42'),
        throwsA(isA<HttpException>().having((e) => e.message, 'm', 'HTTP 401')),
      );
      a.close();
    });

    test('萌百按中文名列页面上的图', () async {
      final a = art();
      final moe = await a.fromMoegirl('黄金船');
      a.close();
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
