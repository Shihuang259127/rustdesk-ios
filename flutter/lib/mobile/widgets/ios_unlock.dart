import 'package:flutter/services.dart';
import '../../common.dart';
import '../../models/platform_model.dart';

const _channel = MethodChannel('rustdesk/mobile-session');

Future<void> configureIosUnlock(String id) async {
  try {
    final enabled =
        await _channel.invokeMethod<bool>('configureUnlock', {'session': id});
    if (enabled == null) return;
    if (enabled) {
      await bind.mainSetPeerOption(id: id, key: 'auto-login', value: '');
    }
    await bind.mainSetPeerOption(
        id: id, key: 'ios-biometric-unlock', value: enabled ? 'Y' : '');
    showToast(enabled ? '已开启生物识别解锁' : '已关闭并删除解锁密码');
  } on PlatformException {
    showToast('无法设置，请检查面容 ID 或触控 ID');
  } on MissingPluginException {
    showToast('此设备暂不支持生物识别解锁');
  }
}

Future<void> iosUnlockOnConnect(String id, String fingerprint,
    bool Function() eligible, Future<void> Function(String) send) async {
  if (id.isEmpty || fingerprint.isEmpty || !eligible()) return;
  try {
    final password = await _channel.invokeMethod<String>(
        'readUnlock', {'session': id, 'fingerprint': fingerprint});
    if (password == null || password.isEmpty) return;
    // Face ID can return just before iOS delivers the resumed event.
    if (!eligible()) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (eligible()) await send(password);
  } on PlatformException {
    // Authentication cancelled or the protected item was invalidated.
  } on MissingPluginException {
    // Older iOS versions retain manual unlock.
  }
}
