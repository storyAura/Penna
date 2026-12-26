import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/harness/series_file.dart';
import '../../../l10n/l10n.dart';
import '../../core/widgets.dart';

// 系列存成文件、从文件读回来:工作区、区域控制、档案库共用。

/// 问存到哪里并写进去;[write] 按扩展名给内容。取消、没写上时返回 false(没写上会说明)。
Future<bool> _save(
  BuildContext context,
  String name,
  List<XTypeGroup> types,
  String Function(String ext) write,
) async {
  final exts = [for (final t in types) t.extensions!.first];
  final at = await getSaveLocation(
    suggestedName:
        '${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.${exts[0]}',
    acceptedTypeGroups: types,
  );
  if (at == null) return false;
  // 保存窗口里换了类型、扩展名没跟着变时,以选的类型为准;名字里已经写了别的一种就照名字。
  final low = at.path.toLowerCase();
  final named = exts.where((e) => low.endsWith('.$e')).firstOrNull;
  final chosen = at.activeFilter?.extensions?.firstOrNull;
  final ext = named != null && named != exts[0]
      ? named
      : chosen ?? named ?? exts[0];
  final path = named == ext
      ? at.path
      : '${named == null ? at.path : at.path.substring(0, at.path.length - named.length - 1)}.$ext';
  try {
    File(path).writeAsStringSync(write(ext), flush: true);
    if (context.mounted) showToast(context, tr('已导出「{0}」', [name]));
    return true;
  } on FileSystemException catch (e) {
    if (context.mounted) {
      showToast(context, tr('导出失败:{0}', [e.message]), warn: true);
    }
    return false;
  }
}

/// 整个系列的提示词存成一个文件:[plain] 是只有提示词的 TXT;[marked] 是带分段标注和译文的
/// Markdown,没有分段的(区域控制)不给。
Future<bool> saveSeriesText(
  BuildContext context,
  String name, {
  required String plain,
  String? marked,
}) => _save(context, name, [
  XTypeGroup(label: tr('只有提示词'), extensions: const ['txt']),
  if (marked != null) XTypeGroup(label: tr('带分段和译文'), extensions: const ['md']),
], (ext) => ext == 'md' ? marked! : plain);

/// 整个系列存成能再导入的系列文件。
Future<bool> saveSeriesFile(BuildContext context, SeriesFile series) =>
    _save(context, series.name, [
      XTypeGroup(label: tr('Penna 系列'), extensions: const ['json']),
    ], (_) => encodeSeries(series));

/// 挑一份系列文件读进来;取消、读不了返回 null(读不了会说明)。
Future<SeriesFile?> pickSeriesFile(BuildContext context) async {
  final picked = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(label: tr('Penna 系列'), extensions: const ['json']),
    ],
  );
  if (picked == null) return null;
  String problem;
  try {
    return decodeSeries(File(picked.path).readAsStringSync());
  } on FormatException catch (e) {
    problem = e.message;
  } on FileSystemException catch (e) {
    problem = tr('读不了这个文件:{0}', [e.message]);
  }
  if (context.mounted) showToast(context, problem, warn: true);
  return null;
}
