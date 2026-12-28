import 'package:flutter/material.dart';
import '../ios_diagnostics.dart';
import '../widgets/ios_design.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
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
        ],
      )),
    );
  }
}
