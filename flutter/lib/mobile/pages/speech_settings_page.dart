import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import '../widgets/ios_design.dart';
import '../widgets/session_actions.dart';

const _base =
    'https://huggingface.co/csukuangfj2/sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25/resolve/68818b2313fe77bd06f6a7c5068ff3ef59d02b8a/';
const _files = {
  'conv_frontend.onnx': (
    44148281,
    'd22dc4423e0940e49884e903d2ea2f7e5567c14fc1aed97e4e26d6b8f208ef9e'
  ),
  'encoder.int8.onnx': (
    182491662,
    '60748d3e6744a57c9c91e1b17424a6c2990567e8adceb0783940c03ed98fa9d9'
  ),
  'decoder.int8.onnx': (
    755914231,
    '4f6885be5959ae26af3089d38ee7972c5fafbeeb1cf8d5e76eab6d8b61ca5771'
  ),
  'tokenizer/merges.txt': (
    1671853,
    '8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5'
  ),
  'tokenizer/tokenizer_config.json': (
    12487,
    '4942d005604266809309cabc9f4e9cb89ce855d59b14681fdc0e1cc62ea26c4c'
  ),
  'tokenizer/vocab.json': (
    2776833,
    'ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910'
  ),
};

class SpeechSettingsPage extends StatefulWidget {
  const SpeechSettingsPage({super.key});
  @override
  State<SpeechSettingsPage> createState() => _SpeechSettingsPageState();
}

class _SpeechSettingsPageState extends State<SpeechSettingsPage> {
  Directory? folder;
  HttpClient? client;
  bool enabled = false, installed = false, busy = false, failed = false;
  int progress = 0;
  bool hasFiles = false;
  bool get zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void initState() {
    super.initState();
    run(load);
  }

  @override
  void dispose() {
    client?.close(force: true);
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await action();
    } catch (_) {
      failed = true;
    } finally {
      client?.close(force: true);
      client = null;
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    final state = (await remoteChannel
        .invokeMapMethod<String, dynamic>('speechSettings'))!;
    folder = Directory(state['folder'] as String);
    hasFiles = state['hasFiles'] == true;
    enabled = state['enabled'] == true;
    installed = state['installed'] == true;
  }

  Future<void> choose(bool qwen) async {
    if (await remoteChannel.invokeMethod<bool>('chooseQwen', qwen) != true) {
      throw StateError('Engine unavailable');
    }
    enabled = qwen;
  }

  Future<void> install() async {
    final http =
        client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    progress = 0;
    var completed = 0;
    final total = _files.values.fold<int>(0, (n, f) => n + f.$1);
    for (final entry in _files.entries) {
      if (!mounted) return;
      final file = File('${folder!.path}/${entry.key}');
      final (size, hash) = entry.value;
      Future<bool> valid() async =>
          await file.exists() &&
          await file.length() == size &&
          (await sha256.bind(file.openRead()).first).toString() == hash;
      if (!await valid()) {
        if (!mounted) return;
        await file.parent.create(recursive: true);
        final response = await (await http.getUrl(Uri.parse(_base + entry.key)))
            .close()
            .timeout(const Duration(seconds: 60));
        if (response.statusCode != 200) {
          throw const HttpException('Download failed');
        }
        var received = 0;
        hasFiles = true;
        final sink = file.openWrite();
        try {
          await sink.addStream(
              response.timeout(const Duration(seconds: 60)).map((chunk) {
            received += chunk.length;
            if (received > size) throw const FormatException('Invalid size');
            final percent = (completed + received) * 100 ~/ total;
            if (mounted && progress != percent) {
              setState(() => progress = percent);
            }
            return chunk;
          }));
        } finally {
          await sink.close();
        }
        if (!await valid()) throw const FormatException('Invalid model');
      }
      completed += size;
    }
    if (!mounted) return;
    await File('${folder!.path}/ready').writeAsString('68818b23', flush: true);
    installed = true;
  }

  Future<void> remove() async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(zh ? '删除千问离线模型？' : 'Delete the Qwen model?'),
                content: Text(
                    zh ? '删除后将使用苹果原生听写。' : 'Dictation will use Apple Speech.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(zh ? '取消' : 'Cancel')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(zh ? '删除' : 'Delete')),
                ]));
    if (confirm != true || !mounted) return;
    await choose(false);
    await folder!.delete(recursive: true);
    installed = false;
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final ready = !busy && folder != null;
    return Scaffold(
        backgroundColor: iosPaper(context),
        appBar: AppBar(title: Text(zh ? '语音识别引擎' : 'Speech recognition')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Material(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(16),
              child: Column(children: [
                RadioListTile<bool>(
                    value: false,
                    groupValue: enabled,
                    title: Text(zh ? '苹果原生' : 'Apple Speech'),
                    onChanged: ready ? (_) => run(() => choose(false)) : null),
                const Divider(height: 1, indent: 56),
                RadioListTile<bool>(
                    value: true,
                    groupValue: enabled,
                    title: Text(zh ? '千问 0.6B' : 'Qwen 0.6B'),
                    subtitle: Text(installed
                        ? (zh ? '苹果实时预览 · 千问离线定稿' : 'Apple preview · Qwen offline final')
                        : 'Qwen3-ASR · 987 MB'),
                    onChanged: ready && installed
                        ? (_) => run(() => choose(true))
                        : null)
              ])),
          const SizedBox(height: 14),
          Text(
              zh
                  ? '仅用于 RustDesk 内置麦克风，不影响微信输入法。选择千问后，苹果在本机实时预览，松手后由千问定稿，可能需要几秒。苹果听写不可用时仍可用千问，但没有实时预览。'
                  : 'Only affects the RustDesk microphone. Qwen uses Apple on-device previews when available. Final recognition runs offline with Qwen and may take a few seconds after release.',
              style: TextStyle(color: iosSecondary(context), height: 1.5)),
          const SizedBox(height: 20),
          if (client != null) ...[
            LinearProgressIndicator(value: progress / 100),
            Text(progress == 100
                ? (zh ? '正在校验模型…' : 'Verifying…')
                : '$progress%'),
          ] else if (folder != null && !installed) ...[
            FilledButton(
                onPressed: ready ? () => run(install) : null,
                child: Text(zh ? '下载千问模型 · 987 MB' : 'Download Qwen · 987 MB')),
            Text(
                zh
                    ? '从 Hugging Face 下载，建议使用 Wi-Fi 并停留在此页。完成后点选千问即可切换。'
                    : 'Download from Hugging Face over Wi-Fi. Stay here, then select Qwen.',
                style: TextStyle(color: iosSecondary(context))),
          ],
          if (ready && (installed || hasFiles))
            TextButton(
                onPressed: () => run(remove),
                child: Text(zh ? '删除千问模型' : 'Delete Qwen model')),
          if (failed)
            TextButton(
                onPressed: () => run(load),
                child: Text(zh
                    ? '操作失败，请检查网络和存储后重试'
                    : 'Check network and storage, then retry')),
        ])));
  }
}
