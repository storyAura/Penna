import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/harness/characters/official_art.dart';
import '../../../data/services/config_service.dart';
import '../../../l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart';

/// 来源在界面上叫什么。
String artSourceName(String id) => switch (id) {
  artMoegirl => tr('萌娘百科'),
  artGelbooru => 'Gelbooru',
  _ => 'Danbooru',
};

/// 「找官方立绘」(2026-12-10 用户要求,实验性功能):开关、启用哪几个来源、Gelbooru 的账号。
class OfficialArtCard extends StatelessWidget {
  const OfficialArtCard({super.key, required this.service});

  final ConfigService service;

  void _toggle(String id) {
    final on = service.config.artSources;
    // 照固定的先后存,用户点的先后不算。
    service.update(
      service.config.copyWith(
        artSources: [
          for (final s in artSources)
            if (s == id ? !on.contains(s) : on.contains(s)) s,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = service.config;
    return PennaCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('找官方立绘'), style: titleStyle),
                    Text(tr('角色库按名字找立绘,可转成描述'), style: hintStyle),
                  ],
                ),
              ),
              Switch(
                value: cfg.officialArt,
                onChanged: (v) =>
                    service.update(service.config.copyWith(officialArt: v)),
              ),
            ],
          ),
          if (cfg.officialArt) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in artSources)
                  PennaChip(
                    label: artSourceName(s),
                    selected: cfg.artSources.contains(s),
                    onTap: () => _toggle(s),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(tr('描述写几版'), style: hintStyle),
                const SizedBox(width: 8),
                for (final n in [1, 2, 3]) ...[
                  PennaChip(
                    label: tr('{0} 版', [n]),
                    selected: cfg.artVersions == n,
                    onTap: () =>
                        service.update(service.config.copyWith(artVersions: n)),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
            if (cfg.artSources.contains(artGelbooru))
              _Account(
                title: tr('Gelbooru 账号'),
                note: tr('不填就跳过 Gelbooru'),
                keyField: 'API Key',
                userField: 'User ID',
                keyName: gelbooruKeyName,
                userName: gelbooruUserName,
                url: 'https://gelbooru.com/index.php?page=account&s=options',
                steps: [
                  tr('登录 gelbooru.com,没有账号先注册'),
                  tr('打开 My Account → Options'),
                  tr(
                    '拉到最下面的 API Access Credentials,整行复制粘贴到 API Key 框,User ID 会自动填上',
                  ),
                ],
                service: service,
              ),
            if (cfg.artSources.contains(artDanbooru))
              _Account(
                title: tr('Danbooru 账号'),
                note: tr('可不填;Gold 以上的账号才能带上 official_art 一起搜'),
                keyField: 'API Key',
                userField: tr('用户名'),
                keyName: danbooruKeyName,
                userName: danbooruUserName,
                url: 'https://danbooru.donmai.us/api_keys',
                steps: [
                  tr('登录 danbooru.donmai.us,没有账号先注册'),
                  tr('打开 My Account → API Key,点 New API Key 新建一个(权限和 IP 留空)'),
                  tr('复制 Key 粘贴到 API Key 框,用户名填登录名(空格会换成下划线)'),
                  tr('点「测试」看账号能不能用'),
                ],
                service: service,
              ),
          ],
        ],
      ),
    );
  }
}

/// 一个来源的账号:两个框、一行说明,和收起的「怎么获取」几步(带打开网页)。
class _Account extends StatefulWidget {
  const _Account({
    required this.title,
    required this.note,
    required this.keyField,
    required this.userField,
    required this.keyName,
    required this.userName,
    required this.url,
    required this.steps,
    required this.service,
  });

  final String title, note, keyField, userField, keyName, userName, url;
  final List<String> steps;
  final ConfigService service;

  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  var _open = false;

  /// 「测试」的结果(2026-12-10 用户要求):正在试、通过没有、写给人看的一句。
  var _testing = false, _passed = false;
  String? _result;

  /// 拿框里的账号真去问一次:Danbooru 问账号资料(顺带拿到等级),Gelbooru 搜一张图。
  Future<void> _test() async {
    final key = _key.text.trim(), user = _user.text.trim();
    if (key.isEmpty || user.isEmpty) {
      return setState(() {
        _passed = false;
        _result = tr('先把两个框都填上');
      });
    }
    setState(() => _testing = true);
    final art = OfficialArt();
    String result;
    var passed = false;
    try {
      if (widget.keyName == gelbooruKeyName) {
        await art.checkGelbooru(key, user);
        result = tr('通过');
      } else {
        final level = await art.checkDanbooru(user, key);
        // 免费账号(Member)一次只能搜两个 tag,不带 official_art。
        result = const {'Member', 'Restricted'}.contains(level)
            ? tr('通过 · {0} · 只能两个 tag 一起搜', [level])
            : level.isEmpty
            ? tr('通过')
            : tr('通过 · {0}', [level]);
      }
      passed = true;
    } on HttpException catch (e) {
      // 带着地址的是 HttpClient 自己报的(地址里有 Key),不照抄。
      result = e.uri != null
          ? tr('没通过:连不上')
          : e.message == 'HTTP 401' || e.message == 'HTTP 403'
          ? tr('没通过:用户名或 Key 不对({0})', [e.message])
          : tr('没通过:{0}', [e.message]);
    } on Object catch (e) {
      result = tr('没通过:{0}', ['${e.runtimeType}']);
    } finally {
      art.close();
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _passed = passed;
      _result = result;
    });
  }

  /// 框里的字:Gelbooru 粘进整行凭证时两个框换成拆出来的,要跟着变。
  late final _key = TextEditingController(text: _secret(widget.keyName));
  late final _user = TextEditingController(text: _secret(widget.userName));

  String _secret(String name) => widget.service.config.secrets[name] ?? '';

  @override
  void dispose() {
    _key.dispose();
    _user.dispose();
    super.dispose();
  }

  void _setKey(String v) {
    final both = widget.keyName == gelbooruKeyName
        ? parseGelbooruCredentials(v)
        : null;
    var cfg = widget.service.config;
    if (both != null) {
      cfg = cfg
          .setSecret(widget.keyName, both.key)
          .setSecret(widget.userName, both.user);
      _key.text = both.key;
      _user.text = both.user;
    } else {
      cfg = cfg.setSecret(widget.keyName, v.trim());
    }
    widget.service.update(cfg);
  }

  Future<void> _openPage() => Process.run(
    Platform.isWindows ? 'rundll32' : 'xdg-open',
    Platform.isWindows
        ? ['url.dll,FileProtocolHandler', widget.url]
        : [widget.url],
  );

  Widget _field(
    String label,
    TextEditingController c,
    bool secret,
    ValueChanged<String> on,
  ) => Expanded(
    child: TextField(
      controller: c,
      obscureText: secret,
      onChanged: on,
      style: const TextStyle(fontSize: 12.5),
      contextMenuBuilder: pennaTextMenu,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        labelStyle: const TextStyle(fontSize: 12.5),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 10, 6, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              widget.title,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(widget.note, style: hintStyle)),
            TextButton.icon(
              onPressed: _testing ? null : _test,
              icon: _testing
                  ? const SizedBox.square(
                      dimension: 13,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    )
                  : const Icon(Icons.network_check, size: 15),
              label: Text(tr('测试'), style: const TextStyle(fontSize: 12)),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(
                _open ? Icons.expand_less : Icons.help_outline,
                size: 15,
              ),
              label: Text(tr('怎么获取'), style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
        Row(
          children: [
            _field(widget.keyField, _key, true, _setKey),
            const SizedBox(width: 8),
            _field(
              widget.userField,
              _user,
              false,
              (v) => widget.service.update(
                widget.service.config.setSecret(widget.userName, v.trim()),
              ),
            ),
          ],
        ),
        if (_result case final r?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(
                  _passed ? Icons.check_circle_outline : Icons.error_outline,
                  size: 14,
                  color: _passed ? PennaColors.diffAddText : PennaColors.amber,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    r,
                    style: TextStyle(
                      fontSize: 12,
                      color: _passed
                          ? PennaColors.diffAddText
                          : PennaColors.amber,
                    ),
                  ),
                ),
              ],
            ),
          ),
        AnimatedSize(
          duration: Motion.of(context, Motion.fast),
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: PennaColors.slate50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, step) in widget.steps.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '${i + 1}. $step',
                            style: const TextStyle(fontSize: 12, height: 1.4),
                          ),
                        ),
                      const SizedBox(height: 4),
                      PennaButton(
                        label: tr('打开网页'),
                        icon: Icons.open_in_new,
                        borderColor: PennaColors.border,
                        onPressed: _openPage,
                      ),
                    ],
                  ),
                ),
        ),
      ],
    ),
  );
}
