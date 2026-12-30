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

class _Model {
  _Model(this.id, this.base, this.files, this.size);
  final String id, base, size;
  final Map<String, (int, String)> files;
  Directory? folder;
  bool installed = false, hasFiles = false;
  String label(bool zh) => id == 'qwen' ? (zh ? '千问' : 'Qwen') : 'SenseVoice';
}

class SpeechSettingsPage extends StatefulWidget {
  const SpeechSettingsPage({super.key});
  @override
  State<SpeechSettingsPage> createState() => _SpeechSettingsPageState();
}

class _SpeechSettingsPageState extends State<SpeechSettingsPage> {
  final models = [
    _Model('qwen', _base, _files, '987 MB'),
    _Model(
        'senseVoice',
        'https://huggingface.co/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/2365baeacb507f821a0c8120fcee3d484dba7a07/',
        const {
          'model.int8.onnx': (
            239233841,
            'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51'
          ),
          'tokens.txt': (
            315894,
            'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc'
          ),
        },
        '240 MB'),
  ];
  String selected = 'apple';
  HttpClient? client;
  bool busy = false, failed = false;
  int progress = 0;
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
    selected = state['selected'] as String;
    for (final model in models) {
      final data = state[model.id] as Map;
      model.folder = Directory(data['folder'] as String);
      model.hasFiles = data['hasFiles'] == true;
      model.installed = data['installed'] == true;
    }
  }

  Future<void> choose(String id) async {
    if (await remoteChannel.invokeMethod<bool>('chooseSpeech', id) != true) {
      throw StateError('Engine unavailable');
    }
    selected = id;
  }

  Future<void> install(_Model model) async {
    final folder = model.folder!;
    final marker = File('${folder.path}/ready');
    if (await marker.exists()) await marker.delete();
    if (!mounted) return;
    final http =
        client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    setState(() => progress = 0);
    var completed = 0;
    final total = model.files.values.fold<int>(0, (n, f) => n + f.$1);
    for (final entry in model.files.entries) {
      if (!mounted) return;
      final file = File('${folder.path}/${entry.key}');
      final (size, hash) = entry.value;
      Future<bool> valid() async =>
          await file.exists() &&
          await file.length() == size &&
          (await sha256.bind(file.openRead()).first).toString() == hash;
      if (!await valid()) {
        if (!mounted) return;
        await file.parent.create(recursive: true);
        final response =
            await (await http.getUrl(Uri.parse(model.base + entry.key)))
                .close()
                .timeout(const Duration(seconds: 60));
        if (response.statusCode != 200) {
          throw const HttpException('Download failed');
        }
        var received = 0;
        model.hasFiles = true;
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
    await marker.writeAsString(model.id, flush: true);
    await load();
    if (!model.installed) throw StateError('Missing model files');
    if (mounted) await choose(model.id);
  }

  Future<void> selectModel(_Model model) async {
    if (model.installed) return choose(model.id);
    final name = model.label(zh);
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(zh ? '下载并使用 $name？' : 'Download and use $name?'),
              content: Text(zh
                  ? '${model.size} · 从 Hugging Face 下载，建议使用 Wi-Fi 并停留在此页。'
                  : '${model.size} · Download from Hugging Face over Wi-Fi. Stay on this page.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(zh ? '取消' : 'Cancel')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(zh ? '下载' : 'Download')),
              ],
            ));
    if (mounted && confirm == true) await install(model);
  }

  Future<void> remove(_Model model) async {
    final name = model.label(zh);
    final active = selected == model.id;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(zh ? '删除 $name 离线模型？' : 'Delete the $name model?'),
                content: active
                    ? Text(zh
                        ? '删除后将使用苹果原生听写。'
                        : 'Dictation will use Apple Speech.')
                    : null,
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(zh ? '取消' : 'Cancel')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(zh ? '删除' : 'Delete')),
                ]));
    if (confirm != true || !mounted) return;
    if (active) await choose('apple');
    await model.folder!.delete(recursive: true);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final ready = !busy && models.every((m) => m.folder != null);
    return Scaffold(
        backgroundColor: iosPaper(context),
        appBar: AppBar(title: Text(zh ? '语音识别引擎' : 'Speech recognition')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Material(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(16),
              child: Column(children: [
                RadioListTile<String>(
                    value: 'apple',
                    groupValue: selected,
                    title: Text(zh ? '苹果原生' : 'Apple Speech'),
                    onChanged:
                        ready ? (_) => run(() => choose('apple')) : null),
                for (final model in models) ...[
                  const Divider(height: 1, indent: 56),
                  Row(children: [
                    Expanded(
                        child: RadioListTile<String>(
                            value: model.id,
                            groupValue: selected,
                            title: Text(model.id == 'qwen'
                                ? (zh ? '千问 0.6B' : 'Qwen 0.6B')
                                : 'SenseVoice INT8'),
                            subtitle: Text(model.installed
                                ? (zh
                                    ? '苹果实时预览 · 本机离线定稿'
                                    : 'Apple preview · Offline final')
                                : model.size),
                            onChanged: ready
                                ? (_) => run(() => selectModel(model))
                                : null)),
                    if (!model.installed)
                      IconButton(
                          tooltip: zh
                              ? '下载${model.label(zh)}模型'
                              : 'Download ${model.label(zh)}',
                          onPressed: ready
                              ? () => run(() => selectModel(model))
                              : null,
                          icon: const Icon(Icons.download_rounded)),
                    if (model.installed || model.hasFiles)
                      IconButton(
                          tooltip: zh
                              ? '删除${model.label(zh)}模型'
                              : 'Delete ${model.label(zh)} model',
                          onPressed:
                              ready ? () => run(() => remove(model)) : null,
                          icon: const Icon(Icons.delete_outline)),
                    const SizedBox(width: 8),
                  ]),
                ],
              ])),
          const SizedBox(height: 14),
          Text(
              zh
                  ? '仅用于 RustDesk 内置麦克风，不影响微信输入法。离线模式下，苹果在本机实时预览，松手后由所选模型识别原始录音。苹果听写不可用时仍可离线识别，但没有实时预览。'
                  : 'Only affects the RustDesk microphone. Apple previews on device when available. The selected offline model transcribes the recording after release.',
              style: TextStyle(color: iosSecondary(context), height: 1.5)),
          const SizedBox(height: 20),
          if (client != null) ...[
            LinearProgressIndicator(value: progress / 100),
            Text(progress == 100
                ? (zh ? '正在校验模型…' : 'Verifying…')
                : '$progress%'),
          ],
          if (failed)
            TextButton(
                onPressed: () => run(load),
                child: Text(zh
                    ? '操作失败，请检查网络和存储后重试'
                    : 'Check network and storage, then retry')),
        ])));
  }
}
