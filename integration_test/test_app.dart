import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:penna/main.dart' as app;
import 'package:penna/ui/features/tour/tour_overlay.dart';

Future<void> startTestApp(WidgetTester tester) async {
  expect(
    Platform.environment['PENNA_HOME']?.trim(),
    isNot(anyOf(isNull, isEmpty)),
    reason: '请为桌面测试指定独立的数据目录',
  );
  final flutterError = FlutterError.onError;
  final dispatcher = tester.binding.platformDispatcher;
  final platformError = dispatcher.onError;
  final printer = debugPrint;
  try {
    await app.main();
  } finally {
    // 应用安装了生产日志处理器；测试继续由 binding 接收和判定错误。
    FlutterError.onError = flutterError;
    dispatcher.onError = platformError;
    debugPrint = printer;
  }
  await tester.pumpAndSettle();
  if (find.byType(TourOverlay).evaluate().isNotEmpty) {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }
}
