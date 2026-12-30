import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/ios_diagnostics.dart';
import 'package:flutter_hbb/mobile/pages/diagnostics_page.dart';
import 'package:flutter_test/flutter_test.dart';

class _Recorder extends IosDiagnostics {
  int uploads = 0;
  @override
  Future<String> upload() async {
    uploads++;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return '0123456789abcdef';
  }
}

void main() {
  test('keeps only approved fields and revalidates disk data', () {
    final log = DiagnosticLog();
    log.session({
      'name': 'connection_ready',
      'direct': 'true',
      'secure': 'true',
      'stream_type': 'WebRTC',
      'peer': 'private'
    }, 100);
    log.session({
      'name': 'msgbox',
      'title': 'Connection Error',
      'text': 'private',
      'link': 'private'
    }, 101);
    log.session({
      'name': 'msgbox',
      'title': 'Connection Error',
      'text': 'Timeout',
      'hasRetry': 'true'
    }, 102);
    log.session({'name': 'input', 'text': 'private'}, 103);
    log.restore(
        '[[90,"private",0,0],[90,"edit","private",0],[90,"edit",0,70000]]',
        110);
    expect(log.snapshot(110), [
      [100, 'direct', 4, 1],
      [101, 'connectionError', 0, 0],
      [102, 'timeout', 1, 0]
    ]);
    expect(jsonEncode(log.snapshot(110)), isNot(contains('private')));
  });

  test('bounds counts, batches input, samples latency and expires history', () {
    final log = DiagnosticLog();
    log.add(1, DiagnosticEvent.edit, 0, 2);
    log.add(20, DiagnosticEvent.edit, 1, 3);
    log.add(30, DiagnosticEvent.delay, 80);
    log.add(40, DiagnosticEvent.delay, 90);
    expect(log.snapshot(40), [
      [20, 'edit', 1, 5],
      [30, 'delay', 80, 0]
    ]);
    for (var i = 0; i < 600; i++) {
      log.add(100 + i, DiagnosticEvent.connect);
    }
    final saved = DiagnosticLog()..restore(jsonEncode(log.snapshot(800)), 800);
    expect(saved.snapshot(800).length, 500);
    expect(saved.snapshot(86400800), isEmpty);
  });

  testWidgets('font comparison is manual, retries and logs only the selection',
      (tester) async {
    final recorder = _Recorder();
    IosDiagnostics.current = recorder;
    final messenger = tester.binding.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(IosDiagnostics.channel, (call) async {
      expect(call.method, 'fontSample');
      expect(call.arguments, isNull);
      if (++calls == 1) return null;
      return base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=');
    });
    addTearDown(() {
      IosDiagnostics.current = null;
      messenger.setMockMethodCallHandler(IosDiagnostics.channel, null);
    });
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    expect(calls, 0);
    await tester.tap(find.text('查看字体对照'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试字体对照'));
    await tester.pumpAndSettle();
    expect(find.textContaining('RustDesk Windows'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(recorder.count, 0);
    final chip = find.text('仅 Flutter 异常');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pump(const Duration(seconds: 4));
    expect(
        recorder.log
            .snapshot(DateTime.now().millisecondsSinceEpoch)
            .single
            .skip(1),
        ['fonts', 2, 0]);
    expect(recorder.uploads, 0);
  });

  testWidgets('no automatic upload or duplicate request, displays receipt',
      (tester) async {
    final recorder = _Recorder();
    recorder.log
        .add(DateTime.now().millisecondsSinceEpoch, DiagnosticEvent.launch);
    IosDiagnostics.current = recorder;
    addTearDown(() => IosDiagnostics.current = null);
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    expect(recorder.uploads, 0);
    await tester.tap(find.text('上传到腾讯云'));
    await tester.tap(find.text('上传到腾讯云'));
    await tester.pumpAndSettle();
    expect(recorder.uploads, 1);
    expect(find.textContaining('0123456789abcdef'), findsOneWidget);
  });
}
