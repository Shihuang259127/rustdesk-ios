import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../ios_diagnostics.dart';
import '../widgets/ios_design.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  Uint8List? _sample;
  bool _loading = false;
  bool _failed = false;
  int? _choice;

  Future<void> _compare() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _choice = null;
      _sample = null;
      _failed = false;
    });
    Uint8List? bytes;
    try {
      bytes =
          await IosDiagnostics.channel.invokeMethod<Uint8List>('fontSample');
    } catch (_) {
      // Older native hosts may not implement the comparison yet.
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = bytes == null || bytes.isEmpty;
      if (!_failed) _sample = bytes;
    });
  }

  Widget _comparison() {
    const labels = ['都正常', '仅 Flutter 异常', '仅 iOS 异常', '都异常'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton.icon(
        onPressed: _loading ? null : _compare,
        icon: const Icon(Icons.text_fields),
        label: Text(_failed ? '重试字体对照' : '查看字体对照'),
      ),
      if (_failed) const Text('暂时无法生成 iOS 原生样本。'),
      if (_sample != null) ...[
        const Text('比较两组文字是否错字、漏字。粗细和间距可以不同。'),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(iosCardRadius)),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Flutter 界面',
                        style: TextStyle(color: Colors.black54)),
                    const Text(
                        '远程桌面 · 最近访问过\nRustDesk Windows\n0123456789 AaBb',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: Colors.black)),
                    const SizedBox(height: 12),
                    const Text('iOS 原生',
                        style: TextStyle(color: Colors.black54)),
                    Image.memory(_sample!, scale: 3, width: 220, height: 76),
                  ])),
        ),
        const SizedBox(height: 8),
        const Text('选择结果后会记入本机日志。'),
        Wrap(spacing: 8, children: [
          for (var i = 0; i < labels.length; i++)
            ChoiceChip(
                label: Text(labels[i]),
                selected: _choice == i,
                onSelected: (selected) {
                  if (!selected) return;
                  IosDiagnostics.current?.record(DiagnosticEvent.fonts, i + 1);
                  setState(() => _choice = i);
                }),
        ]),
      ],
    ]);
  }

  bool _busy = false;
  String? _receipt;
  String? _error;

  Future<void> _run(bool upload) async {
    final recorder = IosDiagnostics.current;
    if (_busy || recorder == null) return;
    setState(() {
      _busy = true;
      _error = null;
      if (upload) _receipt = null;
    });
    try {
      if (upload) {
        _receipt = await recorder.upload();
      } else {
        await IosDiagnostics.channel
            .invokeMethod<void>('export', recorder.report());
      }
    } catch (_) {
      _error = upload ? '上传未确认。请检查 Tailscale 连接后再试，或导出日志。' : '导出失败，请稍后再试。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = IosDiagnostics.current?.count ?? 0;
    final enabled = !_busy && count > 0;
    return Scaffold(
      backgroundColor: iosPaper(context),
      appBar: AppBar(title: const Text('诊断日志')),
      body: SafeArea(
          child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('最近 24 小时 · $count 条事件', style: iosTitleStyle(context)),
          const SizedBox(height: 12),
          Text('记录连接与延迟、前后台、小窗、字体和内存事件，以及输入长度和退格次数。不包含输入内容、录音、截图、设备 ID 或密码。',
              style: TextStyle(color: iosSecondary(context), height: 1.5)),
          const SizedBox(height: 22),
          Material(
              color: iosCard(context),
              borderRadius: BorderRadius.circular(iosCardRadius),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                ListTile(
                    leading: Icon(Icons.cloud_upload_outlined,
                        color: iosAccent(context)),
                    title: const Text('上传到腾讯云'),
                    onTap: enabled ? () => _run(true) : null),
                const Divider(height: 1, indent: 56),
                ListTile(
                    leading: Icon(Icons.ios_share, color: iosAccent(context)),
                    title: const Text('导出日志'),
                    onTap: enabled ? () => _run(false) : null),
              ])),
          const SizedBox(height: 12),
          Text('仅点击上传时发送到私人服务器，需要连接 Tailscale。手机最多保留 500 条，服务器 7 天后自动清理。',
              style: TextStyle(color: iosSecondary(context), height: 1.5)),
          const SizedBox(height: 20),
          if (_busy) const Center(child: CircularProgressIndicator.adaptive()),
          if (_receipt != null)
            SelectableText('上传成功 · 回执号 $_receipt',
                style: TextStyle(color: iosAccent(context))),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          _comparison(),
        ],
      )),
    );
  }
}
