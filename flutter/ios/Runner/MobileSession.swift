import AVKit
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
  private var qwen: QwenSpeech?
  private var qwenTapping = false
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
            self?.diagnostics?.invokeMethod(name, arguments: nil)
          }
        }
        monitor.start(queue: .main)
        let info = Bundle.main.infoDictionary
        result(["ios": UIDevice.current.systemVersion,
                "version": info?["CFBundleShortVersionString"] as? String ?? "0",
                "impeller": info?["FLTEnableImpeller"] as? Bool ?? true] as [String: Any])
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
          var folder = QwenSpeech.directory
          try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try folder.setResourceValues(values)
          let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
          result(["folder": folder.path, "enabled": QwenSpeech.enabled,
                  "installed": QwenSpeech.installed, "hasFiles": !files.isEmpty])
        } catch { result(FlutterError(code: "storage", message: nil, details: nil)) }
      case "chooseQwen":
        guard self.engine == nil, let enabled = call.arguments as? Bool,
              !enabled || QwenSpeech.installed else { result(false); return }
        UserDefaults.standard.set(enabled, forKey: QwenSpeech.key)
        if !enabled { QwenSpeech.unload() }
        result(true)
      case "listen":
        self.listen(result, liveID: call.arguments as? Int)
      case "finishListening":
        if let qwen = self.qwen, self.qwenTapping, let engine = self.engine {
          engine.stop()
          engine.inputNode.removeTap(onBus: 0)
          self.qwenTapping = false
          DispatchQueue.main.async { [weak self] in
            if self?.qwen === qwen { qwen.finish() }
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
    QwenSpeech.unload()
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
    if QwenSpeech.enabled {
      listenQwen(reply, liveID: liveID, token: token)
      return
    }
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else { DispatchQueue.main.async { reply(false) }; return }
      DispatchQueue.main.async {
        guard token == self.attempt else { reply(false); return }
        self.audio.requestRecordPermission { allowed in
          DispatchQueue.main.async {
            // A region override need not be the user's spoken language.
            let preferred = Locale.preferredLanguages.first ?? Locale.current.identifier
            let locale = preferred.hasPrefix("zh-Hans") ? Locale(identifier: "zh-CN") : Locale(identifier: preferred)
            guard token == self.attempt, allowed, UIApplication.shared.applicationState == .active,
                  let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable,
                  recognizer.supportsOnDeviceRecognition else { reply(false); return }
            do {
              let engine = AVAudioEngine()
              self.engine = engine
              try self.updateAudio()
              let request = SFSpeechAudioBufferRecognitionRequest()
              request.requiresOnDeviceRecognition = true
              request.taskHint = .dictation
              request.contextualStrings = ["RustDesk", "Codex", "GitHub", "IntelliJ IDEA", "Windows", "Tab", "Enter"]
              request.shouldReportPartialResults = true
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

  private func listenQwen(_ reply: @escaping FlutterResult, liveID: Int?, token: Int) {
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
          self.qwen = QwenSpeech(rate: Int(format.sampleRate)) { [weak self] text, final, error in
            guard let self = self, token == self.attempt else { return }
            if !text.isEmpty {
              if let id = liveID {
                self.channel?.invokeMethod("livePartial", arguments: ["id": id, "text": text])
              } else { self.channel?.invokeMethod("partial", arguments: text) }
            }
            if final {
              self.stopListening()
              if let id = liveID {
                self.channel?.invokeMethod("liveFinished", arguments: ["id": id, "error": error])
              } else { self.channel?.invokeMethod("finished", arguments: error) }
            }
          }
          input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            let pcm = (0..<Int(buffer.frameLength)).map { data[$0 * buffer.stride] }
            let peak = pcm.reduce(Float.zero) { max($0, abs($1)) }
            DispatchQueue.main.async {
              guard let self = self, token == self.attempt else { return }
              self.qwen?.append(pcm, peak: peak)
              if let id = liveID {
                self.channel?.invokeMethod("liveLevel", arguments:
                  ["id": id, "level": min(1.0, sqrt(Double(peak) * 4.0))])
              }
            }
          }
          self.qwenTapping = true
          engine.prepare()
          try engine.start()
          if let id = liveID {
            self.channel?.invokeMethod("qwenStarted", arguments: ["id": id])
          } else { self.channel?.invokeMethod("qwenStarted", arguments: nil) }
          reply(true)
        } catch { self.stopListening(); reply(false) }
      }
    }
  }

  private func stopListening() {
    attempt &+= 1
    guard let engine = engine else { return }
    engine.stop()
    if request != nil || qwenTapping { engine.inputNode.removeTap(onBus: 0) }
    qwenTapping = false
    qwen = nil
    request?.endAudio()
    task?.cancel()
    task = nil
    request = nil
    self.engine = nil
    recognizer = nil
    do { try updateAudio() } catch { NSLog("Dictation audio restore failed: %@", error.localizedDescription) }
  }
}
