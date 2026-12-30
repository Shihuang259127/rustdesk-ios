import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../common.dart';
import '../../models/platform_model.dart';

const _channel = MethodChannel('rustdesk/mobile-session');

// Only the latest session, in memory. Never include credentials or fingerprints.
class IosUnlockStatus {
  IosUnlockStatus(this.id) {
    _last = this;
  }
  static IosUnlockStatus? _last;
  final String id;
  String message = '等待远程画面';

  static String? forPeer(String id) => _last?.id == id ? _last?.message : null;
}

// Wait for the first frame, route and permissions to settle. Never retry
// authentication itself, even if the user cancels the system prompt.
class IosUnlockCheck {
  Timer? _pending;

  void cancel() {
    _pending?.cancel();
    _pending = null;
  }

  void schedule(bool Function() ready, VoidCallback authenticate,
      {VoidCallback? onTimeout}) {
    cancel();
    var remaining = 20;
    void check() {
      _pending = null;
      if (ready()) {
        authenticate();
      } else if (--remaining > 0) {
        _pending = Timer(const Duration(milliseconds: 150), check);
      } else {
        onTimeout?.call();
      }
    }

    _pending = Timer(Duration.zero, check);
  }
}

Future<void> configureIosUnlock(String id) async {
  try {
    final enabled = await _channel.invokeMethod<bool>('configureUnlock',
        {'session': id, 'lastCheck': IosUnlockStatus.forPeer(id)});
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
    bool Function() eligible, Future<void> Function(String) send,
    {required Object? windowsLocked, IosUnlockStatus? status}) async {
  if (id.isEmpty || fingerprint.isEmpty || !eligible()) return;
  // Face ID may briefly make the app inactive. A real background transition
  // invalidates this attempt even if the app is foregrounded again.
  var cancelled = false;
  final resumed = Completer<void>();
  final listener = AppLifecycleListener(onStateChange: (state) {
    if (state == AppLifecycleState.inactive) return;
    if (state != AppLifecycleState.resumed) cancelled = true;
    if (!resumed.isCompleted) resumed.complete();
  });
  try {
    if (windowsLocked != true) {
      // Allow enrollment from an unlocked desktop without reading Keychain.
      await _channel.invokeMethod<void>(
          'rememberUnlockPeer', {'session': id, 'fingerprint': fingerprint});
      return;
    }
    status?.message = '已请求系统验证面容或指纹';
    final password = await _channel.invokeMethod<String>(
        'readUnlock', {'session': id, 'fingerprint': fingerprint});
    if (password == null || password.isEmpty) {
      status?.message = '验证取消或未启用生物识别';
      return;
    }
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive) {
      await resumed.future.timeout(const Duration(seconds: 2), onTimeout: () {
        cancelled = true;
      });
    }
    if (!cancelled && eligible()) {
      await send(password);
      status?.message = '验证通过，已提交解锁请求';
    } else {
      status?.message = '验证期间会话状态改变，未提交';
    }
  } on PlatformException catch (e) {
    final message = switch (e.code) {
      'unlock_peer_changed' => '电脑身份与绑定记录不符，请先核对设备',
      'unlock_biometry_failed' => '系统验证失败，请检查面容 ID 或触控 ID 权限',
      'unlock_unavailable' => '验证通过，但钥匙串无法读取已保存的密码',
      _ => null,
    };
    status?.message = message ?? '系统验证未完成';
    if (message != null && eligible()) showToast(message);
  } on MissingPluginException {
    status?.message = '此版本未提供系统解锁接口';
  } finally {
    listener.dispose();
  }
}
