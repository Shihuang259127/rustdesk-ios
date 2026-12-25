import AVKit
import Flutter
import Speech
import UIKit

// Rust lends a BGRA frame on the decoder thread. Bound the work to one
// outstanding sample and never retain or dispatch the borrowed address.
private final class DesktopFrames {
  static let shared = DesktopFrames()
  private let lock = NSLock()
  private var generation: UInt64 = 0
  private var deadline: CFTimeInterval = 0
  private var pending = false
  private var live = false
  private weak var output: AVSampleBufferDisplayLayer?

  func connect(_ layer: AVSampleBufferDisplayLayer?, session: String) {
    ios_preview_set(nil, 0, nil)
    lock.lock()
    generation &+= 1
    let token = generation
    deadline = 0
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

  func setLive(_ value: Bool) {
    lock.lock()
    live = value
    deadline = 0
    lock.unlock()
  }

  private func push(_ token: UInt64, _ bytes: UnsafePointer<UInt8>, _ size: Int,
                    _ width: Int, _ height: Int) {
    guard width > 0, height > 0, width <= 16384, height <= 16384,
          size == width * height * 4 else { return }
    let now = CACurrentMediaTime()
    lock.lock()
    guard token == generation, !pending, now >= deadline else { lock.unlock(); return }
    pending = true
    deadline = now + (live ? 1.0 / 12 : 1.0)
    lock.unlock()
    let sample = copyFrame(bytes, width, height)
    DispatchQueue.main.async {
      self.lock.lock()
      self.pending = false
      let target = self.generation == token ? self.output : nil
      self.lock.unlock()
      guard let target = target, let sample = sample else { return }
      if target.status == .failed { target.flush() }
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
    if let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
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
  private var pipEvents: FlutterMethodChannel?
  private var preview: AVPictureInPictureController?
  private var display: AVSampleBufferDisplayLayer?
  private var possible: NSKeyValueObservation?
  private var session = ""
  private var auto = false
  private let audio = AVAudioSession.sharedInstance()
  private var engine: AVAudioEngine?
  private var recognizer: SFSpeechRecognizer?
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var attempt = 0

  func attach(to host: FlutterViewController) {
    self.host = host
    pipEvents = FlutterMethodChannel(name: "rustdesk/pip-events", binaryMessenger: host.binaryMessenger)
    channel = FlutterMethodChannel(name: "rustdesk/mobile-session", binaryMessenger: host.binaryMessenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      let args = call.arguments as? [String: Any]
      let id = args?["session"] as? String ?? ""
      switch call.method {
      case "configurePip", "startPip":
        guard !id.isEmpty else { result(false); return }
        do {
          try self.configure(id, automatic: args?["auto"] as? Bool ?? false)
          if call.method == "startPip" { self.startWhenReady() }
          result(true)
        } catch {
          self.closePreview()
          result(FlutterError(code: "pip", message: "当前无法启动画中画", details: nil))
        }
      case "endPip":
        if self.session == id { self.closePreview() }
        result(true)
      case "listen": self.listen(result)
      case "stopListening": self.stopListening(); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(self, selector: #selector(background),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
  }

  @objc private func background() {
    stopListening()
    channel?.invokeMethod("finished", arguments: nil)
  }

  private func updateAudio() throws {
    if engine != nil {
      try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
    } else {
      try audio.setCategory(preview == nil ? .ambient : .playback, mode: .default, options: [.mixWithOthers])
    }
    if engine != nil || preview != nil { try audio.setActive(true) }
  }

  private func configure(_ id: String, automatic: Bool) throws {
    guard AVPictureInPictureController.isPictureInPictureSupported(), let window = host?.view.window
      else { throw NSError(domain: "PiP", code: 1) }
    if session != id || preview == nil {
      closePreview()
      session = id
      let layer = AVSampleBufferDisplayLayer()
      layer.frame = window.bounds
      layer.videoGravity = .resizeAspect
      // Keep the source attached behind Flutter, without covering local controls.
      window.layer.insertSublayer(layer, at: 0)
      display = layer
      let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
      let controller = AVPictureInPictureController(contentSource: source)
      controller.delegate = self
      controller.requiresLinearPlayback = true
      preview = controller
      try updateAudio()
      DesktopFrames.shared.connect(layer, session: id)
    }
    auto = automatic
    preview?.canStartPictureInPictureAutomaticallyFromInline = automatic
  }

  private func startWhenReady() {
    guard let controller = preview, !controller.isPictureInPictureActive else { return }
    possible = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] value, _ in
      guard value.isPictureInPicturePossible else { return }
      DispatchQueue.main.async {
        guard let self = self, self.preview === value, self.possible != nil else { return }
        self.possible = nil
        value.startPictureInPicture()
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self, weak controller] in
      guard let self = self, self.preview === controller, self.possible != nil else { return }
      self.possible = nil
      if !self.auto { self.closePreview() }
      self.pipEvents?.invokeMethod("pipFailed", arguments: nil)
    }
  }

  private func closePreview() {
    possible = nil
    DesktopFrames.shared.connect(nil, session: "")
    DesktopFrames.shared.setLive(false)
    preview?.delegate = nil
    preview?.stopPictureInPicture()
    preview = nil
    display?.flushAndRemoveImage()
    display?.removeFromSuperlayer()
    display = nil
    session = ""
    do { try updateAudio() } catch { NSLog("PiP audio restore failed: %@", error.localizedDescription) }
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
    DesktopFrames.shared.setLive(true)
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    DesktopFrames.shared.setLive(false)
    if !auto { closePreview() }
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error) {
    DesktopFrames.shared.setLive(false)
    if !auto { closePreview() }
    pipEvents?.invokeMethod("pipFailed", arguments: nil)
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    completionHandler(host?.view.window != nil)
  }
  func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}
  func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
    CMTimeRange(start: .zero, duration: .positiveInfinity)
  }
  func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }
  func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
  func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
    completion: @escaping () -> Void) { completion() }

  private func listen(_ reply: @escaping FlutterResult) {
    stopListening()
    let token = attempt
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else { DispatchQueue.main.async { reply(false) }; return }
      DispatchQueue.main.async {
        guard token == self.attempt else { reply(false); return }
        self.audio.requestRecordPermission { allowed in
          DispatchQueue.main.async {
            guard token == self.attempt, allowed, UIApplication.shared.applicationState == .active,
                  let recognizer = SFSpeechRecognizer(locale: Locale.current), recognizer.isAvailable,
                  recognizer.supportsOnDeviceRecognition else { reply(false); return }
            do {
              let engine = AVAudioEngine()
              self.engine = engine
              try self.updateAudio()
              let request = SFSpeechAudioBufferRecognitionRequest()
              request.requiresOnDeviceRecognition = true
              request.shouldReportPartialResults = true
              self.recognizer = recognizer
              let input = engine.inputNode
              let format = input.outputFormat(forBus: 0)
              guard format.sampleRate > 0, format.channelCount > 0 else {
                self.stopListening(); reply(false); return
              }
              input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
              self.request = request
              engine.prepare()
              try engine.start()
              self.task = recognizer.recognitionTask(with: request) { result, error in
                DispatchQueue.main.async {
                  guard token == self.attempt else { return }
                  if let result = result {
                    self.channel?.invokeMethod("partial", arguments: result.bestTranscription.formattedString)
                  }
                  if error != nil || result?.isFinal == true {
                    self.stopListening()
                    self.channel?.invokeMethod("finished", arguments: error != nil)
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

  private func stopListening() {
    attempt &+= 1
    guard let engine = engine else { return }
    engine.stop()
    if request != nil { engine.inputNode.removeTap(onBus: 0) }
    request?.endAudio()
    task?.cancel()
    task = nil
    request = nil
    self.engine = nil
    recognizer = nil
    do { try updateAudio() } catch { NSLog("Dictation audio restore failed: %@", error.localizedDescription) }
  }
}
