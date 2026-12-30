import AVKit
import LocalAuthentication
import Security
import Flutter
import Network
import Speech
import UIKit

// AVKit needs an inline video source attached to the current window, including
// after rotation or resizing an iPad scene. Flutter still draws the foreground.
private final class DesktopVideoView: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

  func prepareLayer() throws -> AVSampleBufferDisplayLayer {
    let clock = CMClockGetHostTimeClock()
    var timebase: CMTimebase?
    guard let video = layer as? AVSampleBufferDisplayLayer,
          CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: clock,
                                          timebaseOut: &timebase) == noErr,
          let timeline = timebase,
          CMTimebaseSetTime(timeline, time: CMClockGetTime(clock)) == noErr,
          CMTimebaseSetRate(timeline, rate: 1) == noErr
      else { throw NSError(domain: "PiP", code: 2) }
    video.controlTimebase = timeline
    video.videoGravity = .resizeAspect
    return video
  }
}

// Rust lends a BGRA frame on the decoder thread. Bound the work to one
// outstanding sample and never retain or dispatch the borrowed address.
private final class DesktopFrames {
  static let shared = DesktopFrames()
  private let lock = NSLock()
  private var generation: UInt64 = 0
  private var deadline: CFTimeInterval = 0
  private var pending = false
  enum Mode { case inline, live, paused }
  private var mode: Mode = .inline
  private weak var output: AVSampleBufferDisplayLayer?

  func connect(_ layer: AVSampleBufferDisplayLayer?, session: String) {
    ios_preview_set(nil, 0, nil)
    lock.lock()
    generation &+= 1
    let token = generation
    deadline = 0
    mode = .inline
    output = layer
    lock.unlock()
    if layer != nil {
      session.withCString { id in
        ios_preview_set(id, token) { token, bytes, size, width, height in
          guard let bytes = bytes else { return }
          DesktopFrames.shared.push(token, bytes, size, width, height)
        }
      }
    }
  }

  func setMode(_ value: Mode) {
    lock.lock()
    mode = value
    deadline = 0
    lock.unlock()
  }

  private func push(_ token: UInt64, _ bytes: UnsafePointer<UInt8>, _ size: Int,
                    _ width: Int, _ height: Int) {
    guard width > 0, height > 0, width <= 16384, height <= 16384,
          size == width * height * 4 else { return }
    let now = CACurrentMediaTime()
    lock.lock()
    guard token == generation, mode != .paused, !pending, now >= deadline else { lock.unlock(); return }
    pending = true
    deadline = now + (mode == .live ? 1.0 / 12 : 1.0)
    lock.unlock()
    let sample = copyFrame(bytes, width, height)
    DispatchQueue.main.async {
      self.lock.lock()
      self.pending = false
      let target = self.generation == token && self.mode != .paused ? self.output : nil
      self.lock.unlock()
      guard let target = target, let sample = sample else { return }
      if target.status == .failed || target.requiresFlushToResumeDecoding ||
          !target.isReadyForMoreMediaData { target.flush() }
      if target.isReadyForMoreMediaData { target.enqueue(sample) }
    }
  }

  private func copyFrame(_ bytes: UnsafePointer<UInt8>, _ width: Int, _ height: Int) -> CMSampleBuffer? {
    var buffer: CVPixelBuffer?
    let options = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary
    guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, options, &buffer) == kCVReturnSuccess,
          let pixel = buffer, CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess else { return nil }
    let stride = CVPixelBufferGetBytesPerRow(pixel)
    if let dst = CVPixelBufferGetBaseAddress(pixel) {
      for row in 0..<height {
        memcpy(dst.advanced(by: row * stride), bytes.advanced(by: row * width * 4), width * 4)
      }
    } else {
      CVPixelBufferUnlockBaseAddress(pixel, [])
      return nil
    }
    CVPixelBufferUnlockBaseAddress(pixel, [])
    var format: CMVideoFormatDescription?
    guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel,
            formatDescriptionOut: &format) == noErr, let format = format else { return nil }
    var timing = CMSampleTimingInfo(duration: .invalid,
      presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel,
            formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
          let sample = sample else { return nil }
    if let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
       CFArrayGetCount(list) > 0 {
      let item = unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(item, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return sample
  }
}

final class MobileSession: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate,
                           AVPictureInPictureControllerDelegate {
  static let shared = MobileSession()
  private weak var host: FlutterViewController?
  private var channel: FlutterMethodChannel?
  private var diagnostics: FlutterMethodChannel?
  private var pathMonitor: NWPathMonitor?
  private var pipEvents: FlutterMethodChannel?
  private var preview: AVPictureInPictureController?
  private var videoView: DesktopVideoView?
  private var possible: NSKeyValueObservation?
  private var startTimeout: DispatchWorkItem?
  private var paused = false
  private var wasBackgrounded = false
  private var restoringUI = false
  private var suppressAutoPip = false
  private var pipToken = 0
  private var session = ""
  private var auto = false
  private let audio = AVAudioSession.sharedInstance()
  private var offline: OfflineSpeech?
  private var offlineTapping = false
  private var engine: AVAudioEngine?
  private var recognizer: SFSpeechRecognizer?
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var attempt = 0

  // Passive observation only. A path change must never restart a session.
  private func attachDiagnostics(_ host: FlutterViewController) {
    diagnostics?.setMethodCallHandler(nil)
    diagnostics = FlutterMethodChannel(name: "rustdesk/diagnostics", binaryMessenger: host.binaryMessenger)
    diagnostics?.setMethodCallHandler { [weak self, weak host] call, result in
      guard let self = self, let host = host else {
        result(FlutterError(code: "inactive", message: nil, details: nil))
        return
      }
      switch call.method {
      case "start":
        self.pathMonitor?.cancel()
        ios_set_cellular_path(0)
        let monitor = NWPathMonitor()
        self.pathMonitor = monitor
        var last = ""
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
          guard let monitor = monitor, self?.pathMonitor === monitor else { return }
          let name = path.status != .satisfied ? "offline" :
            path.usesInterfaceType(.wifi) ? "wifi" :
            path.usesInterfaceType(.cellular) ? "cellular" : "other"
          if last != name {
            last = name
            ios_set_cellular_path(name == "cellular" ? 1 : 0)
            self?.diagnostics?.invokeMethod(name, arguments: nil)
          }
        }
        monitor.start(queue: .main)
        let info = Bundle.main.infoDictionary
        result(["ios": UIDevice.current.systemVersion,
                "version": info?["CFBundleShortVersionString"] as? String ?? "0",
                "impeller": info?["FLTEnableImpeller"] as? Bool ?? true] as [String: Any])
      case "fontSample":
        let sample = NSAttributedString(
          string: "远程桌面 · 最近访问过\nRustDesk Windows\n0123456789 AaBb",
          attributes: [.font: UIFont.systemFont(ofSize: 17, weight: .semibold),
                       .foregroundColor: UIColor.black])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 220, height: 76), format: format)
        let png = renderer.pngData { _ in
          sample.draw(at: CGPoint(x: 2, y: 3))
        }
        result(FlutterStandardTypedData(bytes: png))
      case "endpoint":
        result(Bundle.main.object(forInfoDictionaryKey: "RustDeskDiagnosticsURL") as? String)
      case "export":
        guard let text = call.arguments as? String, text.utf8.count <= 49152,
              host.presentedViewController == nil else {
          result(FlutterError(code: "unavailable", message: nil, details: nil))
          return
        }
        let url = FileManager.default.temporaryDirectory
          .appendingPathComponent("rustdesk-diagnostics-\(UUID().uuidString).json")
        do {
          try Data(text.utf8).write(to: url, options: [.atomic, .completeFileProtection])
          let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
          sheet.popoverPresentationController?.sourceView = host.view
          sheet.popoverPresentationController?.sourceRect = CGRect(
            x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
          sheet.completionWithItemsHandler = { _, _, _, error in
            try? FileManager.default.removeItem(at: url)
            if error != nil {
              result(FlutterError(code: "share", message: nil, details: nil))
            } else {
              result(nil)
            }
          }
          host.present(sheet, animated: true)
        } catch {
          result(FlutterError(code: "export", message: nil, details: nil))
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  // Only public device identities and enrollment flags go into preferences.
  private func unlockQuery(_ id: String, _ fingerprint: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "rustdesk") + ".windows-unlock",
     kSecAttrAccount as String: id + ":" + fingerprint]
  }

  private func configureUnlock(_ id: String, _ lastCheck: String?, _ result: @escaping FlutterResult) {
    guard let host = host, !id.isEmpty, host.presentedViewController == nil else {
      result(FlutterError(code: "unavailable", message: nil, details: nil))
      return
    }
    let defaults = UserDefaults.standard
    let fp = defaults.string(forKey: "unlock.peer." + id) ?? ""
    let enabledKey = "unlock.enabled." + id
    let enabled = defaults.bool(forKey: enabledKey)
    let query = unlockQuery(id, fp)
    let alert = UIAlertController(title: "解锁 Windows · " + id, message: nil, preferredStyle: .alert)
    let fail = { result(FlutterError(code: "keychain", message: nil, details: nil)) }
    if enabled {
      alert.message = "已开启。" + (lastCheck.map { "\n上次连接：" + $0 } ?? "") +
        "\n更换密码请先关闭并删除本机保存的密码。"
      alert.addAction(UIAlertAction(title: "关闭并删除密码", style: .destructive) { _ in
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { fail(); return }
        defaults.removeObject(forKey: enabledKey)
        defaults.removeObject(forKey: "unlock.peer." + id)
        result(false)
      })
    } else if fp.isEmpty {
      alert.message = "请先用操控模式加密连接这台电脑一次，需支持锁屏检查的 Windows 端（1.5.1 或更高）。"
    } else {
      alert.message = "确认已绑定的电脑处于锁屏状态后，验证面容或指纹并尝试解锁。请确认电脑可信。"
      alert.addTextField { field in
        field.placeholder = "Windows 登录密码"
        field.isSecureTextEntry = true
        field.textContentType = .password
      }
      let save = UIAlertAction(title: "开启", style: .default) { [weak alert] _ in
        guard let field = alert?.textFields?.first, let password = field.text, !password.isEmpty,
              LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
              let access = SecAccessControlCreateWithFlags(nil,
                kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
        else { fail(); return }
        field.text = nil
        var item = query
        item[kSecAttrAccessControl as String] = access
        item[kSecValueData as String] = Data(password.utf8)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { fail(); return }
        defaults.set(true, forKey: enabledKey)
        result(true)
      }
      alert.addAction(save)
    }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in result(nil) })
    host.present(alert, animated: true)
  }

  private func readUnlock(_ id: String, _ fingerprint: String, _ result: @escaping FlutterResult) {
    guard !id.isEmpty, !fingerprint.isEmpty else { result(nil); return }
    let defaults = UserDefaults.standard
    let peerKey = "unlock.peer." + id
    guard defaults.bool(forKey: "unlock.enabled." + id) else {
      defaults.set(fingerprint, forKey: peerKey)
      result(nil)
      return
    }
    guard defaults.string(forKey: peerKey) == fingerprint else {
      result(FlutterError(code: "unlock_peer_changed", message: nil, details: nil))
      return
    }
    let base = unlockQuery(id, fingerprint)
    let context = LAContext()
    context.localizedFallbackTitle = ""
    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                           localizedReason: "解锁 Windows · " + id) { success, error in
      guard success else {
        let code = (error as? LAError)?.code
        DispatchQueue.main.async {
          if code == .userCancel || code == .appCancel || code == .systemCancel {
            result(nil)
          } else {
            result(FlutterError(code: "unlock_biometry_failed", message: nil, details: nil))
          }
        }
        return
      }
      // Reuse this single biometric authorization for the protected item.
      context.interactionNotAllowed = true
      var query = base
      query[kSecReturnData as String] = true
      query[kSecUseAuthenticationContext as String] = context
      var data: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &data)
      let bytes = data as? Data
      DispatchQueue.main.async {
        guard defaults.bool(forKey: "unlock.enabled." + id),
              defaults.string(forKey: peerKey) == fingerprint else { result(nil); return }
        if status == errSecUserCanceled { result(nil); return }
        guard status == errSecSuccess, let bytes = bytes else {
          result(FlutterError(code: "unlock_unavailable", message: nil, details: nil))
          return
        }
        result(String(data: bytes, encoding: .utf8))
      }
    }
  }

  func attach(to host: FlutterViewController) {
    attachDiagnostics(host)
    if self.host !== host { closePreview() }
    self.host = host
    channel?.setMethodCallHandler(nil)
    pipEvents = FlutterMethodChannel(name: "rustdesk/pip-events", binaryMessenger: host.binaryMessenger)
    channel = FlutterMethodChannel(name: "rustdesk/mobile-session", binaryMessenger: host.binaryMessenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      let args = call.arguments as? [String: Any]
      let id = args?["session"] as? String ?? ""
      let token = args?["token"] as? Int ?? 0
      switch call.method {
      case "configureUnlock":
        self.configureUnlock(id, args?["lastCheck"] as? String, result)
      case "rememberUnlockPeer":
        if !id.isEmpty, let fingerprint = args?["fingerprint"] as? String,
           !fingerprint.isEmpty, !UserDefaults.standard.bool(forKey: "unlock.enabled." + id) {
          UserDefaults.standard.set(fingerprint, forKey: "unlock.peer." + id)
        }
        result(nil)
      case "readUnlock":
        self.readUnlock(id, args?["fingerprint"] as? String ?? "", result)
      case "configurePip", "startPip":
        guard !id.isEmpty, AVPictureInPictureController.isPictureInPictureSupported()
          else { result(false); return }
        do {
          try self.configure(id, token: token, automatic: args?["auto"] as? Bool ?? false)
          if call.method == "startPip" { self.startWhenReady() }
          result(true)
        } catch {
          self.closePreview()
          result(FlutterError(code: "pip", message: "当前无法启动画中画", details: nil))
        }
      case "endPip":
        if self.session == id && self.pipToken == token { self.closePreview() }
        result(true)
      case "speechSettings":
        do {
          var state: [String: Any] = ["selected": OfflineEngine.selected?.rawValue ?? "apple"]
          for engine in OfflineEngine.allCases {
            var folder = engine.directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            state[engine.rawValue] = ["folder": folder.path, "installed": engine.installed,
                                     "hasFiles": !files.isEmpty] as [String: Any]
          }
          result(state)
        } catch { result(FlutterError(code: "storage", message: nil, details: nil)) }
      case "chooseSpeech":
        guard self.engine == nil, let name = call.arguments as? String,
              name == "apple" || OfflineEngine(rawValue: name)?.installed == true
          else { result(false); return }
        UserDefaults.standard.set(name, forKey: OfflineEngine.key)
        OfflineSpeech.unload()
        result(true)
      case "listen":
        self.listen(result, liveID: call.arguments as? Int)
      case "finishListening":
        if let offline = self.offline, self.offlineTapping, let engine = self.engine {
          engine.stop()
          engine.inputNode.removeTap(onBus: 0)
          self.offlineTapping = false
          self.task?.cancel()
          self.task = nil
          self.recognizer = nil
          DispatchQueue.main.async { [weak self] in
            if self?.offline === offline { offline.finish() }
          }
          result(true)
          return
        }
        // Let the recognizer finalize the last words before cancelling the task.
        guard let engine = self.engine, let request = self.request else { result(false); return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request.endAudio()
        self.request = nil
        result(true)
      case "stopListening": self.stopListening(); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.removeObserver(self)
    center.addObserver(self, selector: #selector(background),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    center.addObserver(self, selector: #selector(foreground),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  @objc private func background() {
    wasBackgrounded = true
    stopListening()
    OfflineSpeech.unload()
    channel?.invokeMethod("finished", arguments: nil)
  }

  @objc private func foreground() {
    guard wasBackgrounded else { return }
    wasBackgrounded = false
    let wasHidden = suppressAutoPip
    suppressAutoPip = false
    guard let controller = preview else { return }
    if wasHidden {
      controller.canStartPictureInPictureAutomaticallyFromInline = auto
      DesktopFrames.shared.setMode(.inline)
    }
    if controller.isPictureInPictureActive {
      controller.stopPictureInPicture()
    } else if !wasHidden {
      refreshFrame()
    }
  }

  private func refreshFrame() {
    guard !session.isEmpty, !paused, !suppressAutoPip else { return }
    diagnostics?.invokeMethod("pipRefresh", arguments: nil)
    pipEvents?.invokeMethod("pipRefresh", arguments: pipToken)
  }

  private func updateAudio() throws {
    if engine != nil {
      try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
    } else if preview != nil {
      try audio.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
    } else {
      try audio.setCategory(.ambient)
    }
    if engine != nil || preview != nil { try audio.setActive(true) }
  }

  private func configure(_ id: String, token: Int, automatic: Bool) throws {
    guard let window = host?.view.window else { throw NSError(domain: "PiP", code: 1) }
    if session != id || pipToken != token || preview == nil || videoView?.window !== window {
      closePreview()
      session = id
      pipToken = token
      let view = DesktopVideoView(frame: window.bounds)
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      view.isUserInteractionEnabled = false
      view.accessibilityElementsHidden = true
      let layer = try view.prepareLayer()
      window.insertSubview(view, at: 0)
      videoView = view
      let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
      let controller = AVPictureInPictureController(contentSource: source)
      controller.delegate = self
      controller.requiresLinearPlayback = true
      preview = controller
      try updateAudio()
      DesktopFrames.shared.connect(layer, session: id)
    } else if engine == nil {
      try updateAudio()
    }
    auto = automatic
    preview?.canStartPictureInPictureAutomaticallyFromInline = automatic && !suppressAutoPip
    preview?.invalidatePlaybackState()
  }

  private func startWhenReady() {
    guard let controller = preview, !controller.isPictureInPictureActive, startTimeout == nil else { return }
    let timeout = DispatchWorkItem { [weak self, weak controller] in
      guard let self = self, let controller = controller, self.preview === controller,
            !controller.isPictureInPictureActive else { return }
      self.startFailed()
    }
    startTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: timeout)
    possible = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] value, _ in
      guard value.isPictureInPicturePossible else { return }
      DispatchQueue.main.async {
        guard let self = self, self.preview === value, self.possible != nil,
              value.isPictureInPicturePossible, !value.isPictureInPictureActive else { return }
        self.possible = nil
        value.startPictureInPicture()
      }
    }
  }

  private func cancelStart() {
    possible = nil
    startTimeout?.cancel()
    startTimeout = nil
  }

  private func startFailed() {
    diagnostics?.invokeMethod("pipFailed", arguments: nil)
    cancelStart()
    paused = false
    DesktopFrames.shared.setMode(.inline)
    pipEvents?.invokeMethod("pipFailed", arguments: pipToken)
    if !auto { closePreview() }
  }

  private func closePreview() {
    guard !session.isEmpty || preview != nil else { return }
    cancelStart()
    DesktopFrames.shared.connect(nil, session: "")
    preview?.delegate = nil
    preview?.canStartPictureInPictureAutomaticallyFromInline = false
    preview?.stopPictureInPicture()
    preview?.contentSource = nil
    preview = nil
    (videoView?.layer as? AVSampleBufferDisplayLayer)?.flushAndRemoveImage()
    videoView?.removeFromSuperview()
    videoView = nil
    paused = false
    restoringUI = false
    auto = false
    session = ""
    do { try updateAudio() } catch { NSLog("PiP audio restore failed: %@", error.localizedDescription) }
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
    guard preview === controller else { return }
    possible = nil
    paused = false
    DesktopFrames.shared.setMode(.live)
    refreshFrame()
  }
  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    guard preview === controller else { return }
    diagnostics?.invokeMethod("pipStart", arguments: nil)
    cancelStart()
    refreshFrame()
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    guard preview === controller else { return }
    diagnostics?.invokeMethod("pipStop", arguments: nil)
    cancelStart()
    paused = false
    // AVKit reports a stop for both dismissal and return to the app.
    let hidden = !restoringUI && UIApplication.shared.applicationState == .background
    restoringUI = false
    DesktopFrames.shared.setMode(hidden ? .paused : .inline)
    controller.invalidatePlaybackState()
    if hidden {
      suppressAutoPip = true
      controller.canStartPictureInPictureAutomaticallyFromInline = false
      diagnostics?.invokeMethod("pipHidden", arguments: nil)
      pipEvents?.invokeMethod("pipHidden", arguments: pipToken)
    } else {
      refreshFrame()
    }
    if !auto { closePreview() }
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error) {
    guard preview === controller else { return }
    NSLog("PiP could not start: %@", error.localizedDescription)
    startFailed()
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    guard preview === controller else { completionHandler(false); return }
    restoringUI = host?.view.window != nil
    completionHandler(restoringUI)
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
    guard preview === controller, !suppressAutoPip else { return }
    guard controller.isPictureInPictureActive, paused == playing else { return }
    paused = !playing
    DesktopFrames.shared.setMode(playing ? .live : .paused)
    pipEvents?.invokeMethod(playing ? "pipPlay" : "pipPause", arguments: pipToken)
    controller.invalidatePlaybackState()
  }
  func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
    preview === controller ? CMTimeRange(start: .zero, duration: .positiveInfinity) : .invalid
  }
  func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
    preview !== controller || paused
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
  func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
    completion: @escaping () -> Void) { completion() }

  private func listen(_ reply: @escaping FlutterResult, liveID: Int?) {
    stopListening()
    let token = attempt
    let selected = OfflineEngine.selected
    SFSpeechRecognizer.requestAuthorization { status in
      DispatchQueue.main.async {
        guard token == self.attempt else { reply(false); return }
        if let selected = selected {
          self.listenOffline(reply, selected: selected, liveID: liveID, token: token, preview: status == .authorized)
          return
        }
        guard status == .authorized else { reply(false); return }
        self.audio.requestRecordPermission { allowed in
          DispatchQueue.main.async {
            guard token == self.attempt, allowed, UIApplication.shared.applicationState == .active,
                  let recognizer = self.localRecognizer() else { reply(false); return }
            do {
              let engine = AVAudioEngine()
              self.engine = engine
              try self.updateAudio()
              let request = self.dictationRequest()
              self.recognizer = recognizer
              let input = engine.inputNode
              let format = input.outputFormat(forBus: 0)
              guard format.sampleRate > 0, format.channelCount > 0 else {
                self.stopListening(); reply(false); return
              }
              // Sample the existing speech tap at ~12 Hz. Only a scalar
              // reaches Flutter, and only for the press-and-hold interface.
              let interval = max(1, Int64(format.sampleRate / 12))
              input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, time in
                request.append(buffer)
                guard let id = liveID, time.isSampleTimeValid,
                      time.sampleTime % interval < Int64(buffer.frameLength),
                      let samples = buffer.floatChannelData?[0] else { return }
                var peak: Float = 0
                for i in stride(from: 0, to: Int(buffer.frameLength), by: 8) {
                  peak = max(peak, abs(samples[i * buffer.stride]))
                }
                let level = min(1.0, sqrt(Double(peak) * 4.0))
                DispatchQueue.main.async {
                  guard let self = self, self.attempt == token, self.request != nil else { return }
                  self.channel?.invokeMethod("liveLevel", arguments: ["id": id, "level": level])
                }
              }
              self.request = request
              engine.prepare()
              try engine.start()
              self.task = recognizer.recognitionTask(with: request) { result, error in
                DispatchQueue.main.async {
                  guard token == self.attempt else { return }
                  if let result = result {
                    let text = result.bestTranscription.formattedString
                    if let id = liveID {
                      self.channel?.invokeMethod("livePartial", arguments: ["id": id, "text": text])
                    } else {
                      self.channel?.invokeMethod("partial", arguments: text)
                    }
                  }
                  if error != nil || result?.isFinal == true {
                    self.stopListening()
                    if let id = liveID {
                      self.channel?.invokeMethod("liveFinished", arguments: ["id": id, "error": error != nil])
                    } else {
                      self.channel?.invokeMethod("finished", arguments: error != nil)
                    }
                  }
                }
              }
              reply(true)
            } catch { self.stopListening(); reply(false) }
          }
        }
      }
    }
  }

  private func localRecognizer() -> SFSpeechRecognizer? {
    // A region override need not be the user's spoken language.
    let preferred = Locale.preferredLanguages.first ?? Locale.current.identifier
    let locale = Locale(identifier: preferred.hasPrefix("zh-Hans") ? "zh-CN" : preferred)
    guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable,
          recognizer.supportsOnDeviceRecognition else { return nil }
    return recognizer
  }

  private func dictationRequest() -> SFSpeechAudioBufferRecognitionRequest {
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.taskHint = .dictation
    request.contextualStrings = ["RustDesk", "Codex", "GitHub", "IntelliJ IDEA", "Windows", "Tab", "Enter"]
    request.shouldReportPartialResults = true
    return request
  }

  private func listenOffline(_ reply: @escaping FlutterResult, selected: OfflineEngine, liveID: Int?, token: Int, preview: Bool) {
    audio.requestRecordPermission { allowed in
      DispatchQueue.main.async {
        guard allowed, token == self.attempt, UIApplication.shared.applicationState == .active
          else { reply(false); return }
        do {
          let engine = AVAudioEngine()
          self.engine = engine
          try self.updateAudio()
          let input = engine.inputNode
          let format = input.outputFormat(forBus: 0)
          guard format.sampleRate > 0, format.channelCount > 0,
                format.commonFormat == .pcmFormatFloat32 else {
            self.stopListening(); reply(false); return
          }
          self.offline = OfflineSpeech(engine: selected, rate: Int(format.sampleRate)) { [weak self] text, error in
            guard let self = self, token == self.attempt else { return }
            self.stopListening()
            if let id = liveID {
              self.channel?.invokeMethod("liveFinished", arguments: ["id": id, "text": text, "error": error])
            } else {
              if !text.isEmpty { self.channel?.invokeMethod("partial", arguments: text) }
              self.channel?.invokeMethod("finished", arguments: error)
            }
          }
          // Apple can end its own utterance early. Only the offline engine ends this recording.
          let apple = preview ? self.localRecognizer() : nil
          let previewRequest = apple == nil ? nil : self.dictationRequest()
          if let apple = apple, let request = previewRequest {
            self.recognizer = apple
            self.task = apple.recognitionTask(with: request) { [weak self] result, _ in
              guard let text = result?.bestTranscription.formattedString, !text.isEmpty else { return }
              DispatchQueue.main.async {
                guard let self = self, self.attempt == token, self.offlineTapping else { return }
                if let id = liveID {
                  self.channel?.invokeMethod("livePartial", arguments: ["id": id, "text": text])
                } else { self.channel?.invokeMethod("partial", arguments: text) }
              }
            }
          }
          input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            previewRequest?.append(buffer)
            guard let data = buffer.floatChannelData?[0] else { return }
            let pcm = (0..<Int(buffer.frameLength)).map { data[$0 * buffer.stride] }
            let peak = pcm.reduce(Float.zero) { max($0, abs($1)) }
            DispatchQueue.main.async {
              guard let self = self, token == self.attempt else { return }
              self.offline?.append(pcm, peak: peak)
              if let id = liveID {
                self.channel?.invokeMethod("liveLevel", arguments:
                  ["id": id, "level": min(1.0, sqrt(Double(peak) * 4.0))])
              }
            }
          }
          self.offlineTapping = true
          engine.prepare()
          try engine.start()
          if let id = liveID {
            self.channel?.invokeMethod("offlineStarted", arguments: ["id": id])
          } else { self.channel?.invokeMethod("offlineStarted", arguments: nil) }
          reply(true)
        } catch { self.stopListening(); reply(false) }
      }
    }
  }

  private func stopListening() {
    attempt &+= 1
    guard let engine = engine else { return }
    engine.stop()
    if request != nil || offlineTapping { engine.inputNode.removeTap(onBus: 0) }
    offlineTapping = false
    offline = nil
    request?.endAudio()
    task?.cancel()
    task = nil
    request = nil
    self.engine = nil
    recognizer = nil
    do { try updateAudio() } catch { NSLog("Dictation audio restore failed: %@", error.localizedDescription) }
  }
}
