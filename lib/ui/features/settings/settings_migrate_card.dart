import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../data/services/config_service.dart';
import '../../../data/services/migrate_pack.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'settings_agent_sections.dart' show hintStyle;
import 'settings_sections.dart';

/// 「软件设置 → 迁移包」(2026-12-31 用户要求):一键把设置和几个库导成一个加密的包,
/// 给安卓版导入。
class MigrateCard extends StatefulWidget {
  const MigrateCard({super.key, required this.service});

  final ConfigService service;

  @override
  State<MigrateCard> createState() => _MigrateCardState();
}

class _MigrateCardState extends State<MigrateCard> {
  var _busy = false;

  Future<void> _export() async {
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final at = await getSaveLocation(
      suggestedName: 'penna-${day.replaceAll('-', '')}.zip',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'ZIP', extensions: ['zip']),
      ],
    );
    if (at == null || !mounted) return;
    final path = at.path.toLowerCase().endsWith('.zip')
        ? at.path
        : '${at.path}.zip';
    final password = newMigratePassword();
    setState(() => _busy = true);
    String? problem;
    try {
      final cfg = widget.service.config;
      await writeMigratePack(
        widget.service.dir,
        config: jsonEncode(cfg.toJson()),
        secrets: cfg.secrets,
        password: password,
        path: path,
      );
    } on FileSystemException catch (e) {
      problem = e.message;
    } on Object catch (e) {
      // 别的异常的文字里可能带着设置的内容,只写种类。
      problem = '${e.runtimeType}';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) {
      return showToast(context, tr('导出失败:{0}', [problem]), warn: true);
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MigrateDone(path: path, password: password),
    );
  }

  @override
  Widget build(BuildContext context) => PennaCard(
    padding: const EdgeInsets.all(14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('迁移包'), style: titleStyle),
              const SizedBox(height: 2),
              Text(
                tr('API、Preset、ComfyUI 与 LoRA 配置、角色库、档案库、记事本,供安卓版导入'),
                style: hintStyle,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        PennaButton(
          label: _busy ? tr('正在导出') : tr('一键导出'),
          icon: Icons.ios_share,
          borderColor: PennaColors.border,
          onPressed: _busy ? null : _export,
        ),
      ],
    ),
  );
}

/// 导好了:放在哪,密码是什么。密码只在这里出现一次,点遮罩关不掉。
class MigrateDone extends StatelessWidget {
  const MigrateDone({super.key, required this.path, required this.password});

  final String path, password;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('已导出'), style: const TextStyle(fontSize: 16)),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            path,
            style: TextStyle(fontSize: 12.5, color: PennaColors.slate500),
          ),
          const SizedBox(height: 14),
          Text(tr('导入时填写的密码'), style: titleStyle),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            decoration: BoxDecoration(
              color: PennaColors.primaryBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: PennaColors.primaryBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    password,
                    contextMenuBuilder: pennaTextMenu,
                    style: monoStyle.copyWith(
                      fontSize: 18,
                      color: PennaColors.primary,
                    ),
                  ),
                ),
                PennaButton(
                  label: tr('复制'),
                  icon: Icons.content_copy,
                  foreground: PennaColors.primary,
                  background: Colors.transparent,
                  onPressed: () => copyWithToast(context, password, tr('已复制')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(tr('包里有 API Key,密码请和文件分开发送'), style: hintStyle),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Platform.isWindows
            ? Process.run('explorer', ['/select,', path])
            : Process.run('xdg-open', [File(path).parent.path]),
        child: Text(tr('打开文件夹')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('完成')),
      ),
    ],
  );
}
