import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum DiagnosticEvent {
  launch,
  resumed,
  inactive,
  paused,
  hidden,
  detached,
  memory,
  locale,
  fonts,
  metrics,
  offline,
  wifi,
  cellular,
  other,
  connect,
  direct,
  relay,
  firstFrame,
  retry,
  timeout,
  reset,
  peerClosed,
  connectionError,
  exit,
  delay,
  edit,
  repeat,
  composing,
  editorReset,
  editFailed,
  pipStart,
  pipStop,
  pipHidden,
  pipRefresh,
  pipFailed,
  dictationStart,
  dictationEnd
}

// Only an enum and bounded counts can leave the app. Never store raw platform
// events, error descriptions, peer identifiers or text from an editor.
class DiagnosticLog {
  final _rows = <List<Object>>[];
  static const limit = 500;
  int _lastDelay = 0;
  int _lastEdit = 0;

  void _trim(int now) {
    _rows.removeWhere((r) => (r.first as int) < now - 86400000);
    if (_rows.length > limit) _rows.removeRange(0, _rows.length - limit);
  }

  void restore(String source, int now) {
    final previous = jsonDecode(source);
    if (previous is! List) return;
    final allowed = DiagnosticEvent.values.map((e) => e.name).toSet();
    final valid = <List<Object>>[];
    for (final r in previous) {
      if (r is List &&
          r.length == 4 &&
          r[0] is int &&
          r[0] <= now &&
          allowed.contains(r[1]) &&
          r.skip(2).every((v) => v is int && v >= 0 && v <= 65535)) {
        valid.add(r.cast<Object>());
      }
    }
    _rows.insertAll(0, valid);
    _trim(now);
  }

  void add(int now, DiagnosticEvent event, [int a = 0, int b = 0]) {
    if (event == DiagnosticEvent.delay) {
      if (now - _lastDelay < 10000 && now >= _lastDelay && _lastDelay != 0) {
        return;
      }
      _lastDelay = now;
    }
    // Aggregate a burst, rather than retaining individual keystroke timings.
    if (event == DiagnosticEvent.edit &&
        _rows.isNotEmpty &&
        _rows.last[1] == event.name &&
        now - _lastEdit < 2000 &&
        now >= _lastEdit) {
      final last = _rows.removeLast();
      a += last[2] as int;
      b += last[3] as int;
    }
    if (event == DiagnosticEvent.edit) _lastEdit = now;
    _rows.add([now, event.name, a.clamp(0, 65535), b.clamp(0, 65535)]);
    _trim(now);
  }

  List<List<Object>> snapshot(int now) {
    _trim(now);
    return List.of(_rows);
  }

  void session(Map<String, dynamic> e, int now) {
    switch (e['name']) {
      case 'connection_ready':
        const types = [
          'TCP',
          'UDP',
          'IPv6',
          'WebRTC',
          'WebRTC/IPv6',
          'Relay',
          'WebSocket'
        ];
        add(
            now,
            e['direct'] == 'true'
                ? DiagnosticEvent.direct
                : DiagnosticEvent.relay,
            types.indexOf(e['stream_type']?.toString() ?? '') + 1,
            e['secure'] == 'true' ? 1 : 0);
        break;
      case 'update_quality_status':
        final delay = int.tryParse(e['delay']?.toString() ?? '');
        if (delay != null) {
          add(now, DiagnosticEvent.delay, delay,
              int.tryParse(e['target_bitrate']?.toString() ?? '') ?? 0);
        }
        break;
      case 'msgbox':
        if (e['title'] != 'Connection Error') return;
        add(
            now,
            switch (e['text']) {
              'Timeout' => DiagnosticEvent.timeout,
              'Reset by the peer' => DiagnosticEvent.reset,
              'Closed manually by the peer' => DiagnosticEvent.peerClosed,
              _ => DiagnosticEvent.connectionError,
            },
            e['hasRetry'] == 'true' ? 1 : 0);
    }
  }
}

class IosDiagnostics with WidgetsBindingObserver {
  static IosDiagnostics? current;
  static const channel = MethodChannel('rustdesk/diagnostics');
  final log = DiagnosticLog();
  final networkPath = ValueNotifier<DiagnosticEvent?>(null);
  File? _cache;
  Timer? _write;
  String _version = '0', _ios = '0';
  int get _now => DateTime.now().millisecondsSinceEpoch;

  Future<void> start() async {
    current = this;
    WidgetsBinding.instance.addObserver(this);
    PaintingBinding.instance.systemFonts
        .addListener(() => record(DiagnosticEvent.fonts));
    channel.setMethodCallHandler((call) async {
      for (final e in const [
        DiagnosticEvent.wifi,
        DiagnosticEvent.cellular,
        DiagnosticEvent.offline,
        DiagnosticEvent.other,
        DiagnosticEvent.pipStart,
        DiagnosticEvent.pipStop,
        DiagnosticEvent.pipHidden,
        DiagnosticEvent.pipRefresh,
        DiagnosticEvent.pipFailed
      ]) {
        if (call.method != e.name) continue;
        record(e);
        if (e == DiagnosticEvent.wifi ||
            e == DiagnosticEvent.cellular ||
            e == DiagnosticEvent.other ||
            e == DiagnosticEvent.offline) {
          networkPath.value = e;
        }
        break;
      }
    });
    try {
      final info = await channel.invokeMapMethod<String, dynamic>('start');
      String number(String key) {
        final value = info?[key]?.toString() ?? '';
        return RegExp(r'^\d{1,5}(\.\d{1,5}){0,3}$').hasMatch(value)
            ? value
            : '0';
      }

      _version = number('version');
      _ios = number('ios');
      record(DiagnosticEvent.launch, info?['impeller'] == false ? 1 : 2);
    } catch (_) {
      record(DiagnosticEvent.launch);
    }
    _fonts();
    try {
      final folder = await getApplicationCacheDirectory();
      final file = File('${folder.path}/ios-diagnostics-v1.json');
      _cache = file;
      if (await file.exists() && await file.length() < 65536) {
        log.restore(await file.readAsString(), _now);
      }
    } catch (_) {
      // An evicted or truncated cache must not affect startup or connections.
    }
    _schedule();
    Timer.periodic(const Duration(hours: 1), (_) => _schedule());
  }

  void _fonts() {
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final region = locale.languageCode != 'zh'
        ? 0
        : ['HK', 'MO'].contains(locale.countryCode)
            ? 3
            : locale.scriptCode == 'Hant' || locale.countryCode == 'TW'
                ? 2
                : 1;
    record(DiagnosticEvent.locale, region);
  }

  (bool, bool)? _lastLayout;
  @override
  void didChangeMetrics() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final view = views.first;
    final layout = (
      view.physicalSize.width > view.physicalSize.height,
      view.viewInsets.bottom > 0
    );
    if (_lastLayout == layout) return;
    _lastLayout = layout;
    record(DiagnosticEvent.metrics, layout.$1 ? 1 : 0, layout.$2 ? 1 : 0);
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _fonts();
  @override
  void didHaveMemoryPressure() => record(DiagnosticEvent.memory);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    record(DiagnosticEvent.values.byName(state.name));
    if (state != AppLifecycleState.resumed) _flush();
  }

  void session(Map<String, dynamic> event) {
    if ((event['name'] == 'update_quality_status' && event['delay'] != '') ||
        event['name'] == 'connection_ready' ||
        event['name'] == 'msgbox') {
      log.session(event, _now);
      _schedule();
    }
  }

  void record(DiagnosticEvent event, [int a = 0, int b = 0]) {
    log.add(_now, event, a, b);
    _schedule();
  }

  void _schedule() {
    _write ??= Timer(const Duration(seconds: 3), _flush);
  }

  Future<void> _writes = Future.value();
  void _flush() {
    _write?.cancel();
    _write = null;
    final file = _cache;
    if (file == null) return;
    _writes = _writes.then((_) async {
      try {
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(log.snapshot(_now)));
        await temp.rename(file.path);
      } on FileSystemException {
        // Continue in memory when storage is unavailable.
      }
    });
  }

  int get count => log.snapshot(_now).length;
  String report() => jsonEncode({
        'schema': 1,
        'version': _version,
        'ios': _ios,
        'events': log.snapshot(_now)
      });

  Future<String> upload() async {
    // The private tailnet destination must not go through a public proxy.
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..findProxy = (_) => 'DIRECT';
    try {
      return await _post(client).timeout(const Duration(seconds: 20));
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _post(HttpClient client) async {
    final bytes = utf8.encode(report());
    final url = await channel.invokeMethod<String>('endpoint');
    final endpoint = Uri.tryParse(url ?? '');
    if (endpoint == null || endpoint.scheme != 'https' || endpoint.host.isEmpty) {
      throw const HttpException('Diagnostics endpoint unavailable');
    }
    final req = await client.postUrl(endpoint);
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.headers.set('X-RustDesk-Diagnostics', '1');
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close();
    if (res.statusCode != 201 || res.contentLength != 16) {
      throw const HttpException('Upload failed');
    }
    final receipt = await res.transform(utf8.decoder).join();
    if (!RegExp(r'^[0-9a-f]{16}$').hasMatch(receipt)) {
      throw const FormatException();
    }
    return receipt;
  }
}
