import Foundation
import SherpaOnnxC

// All C handles live on one worker. Audio is kept in RAM for one press only.
final class QwenSpeech {
  static let key = "rustdesk.qwen.enabled"
  static var directory: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("qwen3-asr-0.6b-68818b23", isDirectory: true)
  }
  static var installed: Bool {
    FileManager.default.fileExists(atPath: directory.appendingPathComponent("ready").path)
  }
  static var enabled: Bool { installed && UserDefaults.standard.bool(forKey: key) }
  private static let worker = DispatchQueue(label: "rustdesk.qwen", qos: .userInitiated)
  private static var model: OpaquePointer?

  static func unload() {
    worker.async {
      if let ptr = model { SherpaOnnxDestroyOfflineRecognizer(ptr); model = nil }
    }
  }

  private static func load() -> OpaquePointer? {
    if let ptr = model { return ptr }
    guard installed else { return nil }
    var cfg = SherpaOnnxOfflineRecognizerConfig()
    let root = directory.path
    let strings = ["greedy_search", "cpu", root + "/conv_frontend.onnx",
                   root + "/encoder.int8.onnx", root + "/decoder.int8.onnx",
                   root + "/tokenizer", "RustDesk,Codex,GitHub,Windows"].map { path in path.withCString { ptr in strdup(ptr) } }
    defer { strings.forEach { free($0) } }
    guard strings.allSatisfy({ $0 != nil }) else { return nil }
    cfg.decoding_method = UnsafePointer(strings[0]!)
    cfg.model_config.provider = UnsafePointer(strings[1]!)
    cfg.model_config.num_threads = 2
    var q = SherpaOnnxOfflineQwen3ASRModelConfig()
    q.conv_frontend = UnsafePointer(strings[2]!)
    q.encoder = UnsafePointer(strings[3]!)
    q.decoder = UnsafePointer(strings[4]!)
    q.tokenizer = UnsafePointer(strings[5]!)
    q.hotwords = UnsafePointer(strings[6]!)
    q.max_total_len = 512
    q.max_new_tokens = 128
    q.temperature = 0.000001
    q.top_p = 0.8
    q.seed = 42
    cfg.model_config.qwen3_asr = q
    model = SherpaOnnxCreateOfflineRecognizer(&cfg)
    return model
  }

  private static func decode(_ pcm: [Float], rate: Int) -> String? {
    guard let model = load(), let stream = SherpaOnnxCreateOfflineStream(model) else { return nil }
    defer { SherpaOnnxDestroyOfflineStream(stream) }
    pcm.withUnsafeBufferPointer {
      SherpaOnnxAcceptWaveformOffline(stream, Int32(rate), $0.baseAddress, Int32($0.count))
    }
    SherpaOnnxDecodeOfflineStream(model, stream)
    guard let result = SherpaOnnxGetOfflineStreamResult(stream) else { return nil }
    defer { SherpaOnnxDestroyOfflineRecognizerResult(result) }
    guard let text = result.pointee.text else { return nil }
    return String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private let rate: Int
  private let report: (String, Bool, Bool) -> Void
  private var samples = [Float]()
  private var committed = ""
  private var busy = false
  private var ending = false
  private var lastCount = 0
  private var silence = 0
  private var voiced = false

  init(rate: Int, report: @escaping (String, Bool, Bool) -> Void) {
    self.rate = rate
    self.report = report
  }

  // Main queue. Never queue up partial recognitions behind a slow decoder.
  func append(_ pcm: [Float], peak: Float) {
    guard !ending else { return }
    if peak > 0.008 { silence = 0; voiced = true } else { silence += pcm.count }
    samples.append(contentsOf: pcm)
    if !voiced && samples.count > rate { samples = Array(samples.suffix(rate / 3)) }
    if samples.count > 30 * rate {
      ending = true
      report("", true, true)
      return
    }
    pump()
  }

  func finish() { ending = true; pump() }

  private func pump() {
    guard !busy else { return }
    guard voiced && samples.count >= rate / 5 else {
      if ending { report(committed, true, false) }
      return
    }
    let boundary = (silence >= rate / 2 && samples.count >= rate) || samples.count >= rate * 14
    // Start early and coalesce new audio while the previous decode runs.
    let interval = lastCount == 0 ? rate * 3 / 5 : rate
    guard ending || boundary || samples.count - lastCount >= interval else { return }
    let count = min(samples.count, rate * 14)
    let pcm = Array(samples.prefix(count))
    let final = ending && count == samples.count
    let seal = final || boundary
    if seal {
      samples.removeFirst(count)
      lastCount = 0
      silence = 0
      voiced = !samples.isEmpty
    } else { lastCount = count }
    busy = true
    let sampleRate = rate
    Self.worker.async { [weak self] in
      guard self != nil else { return }
      let text = QwenSpeech.decode(pcm, rate: sampleRate)
      DispatchQueue.main.async { [weak self] in
        guard let self = self else { return }
        self.busy = false
        guard let text = text else { self.report("", true, true); return }
        let full = self.committed + text
        if seal { self.committed = full }
        if seal || !self.ending { self.report(full, final, false) }
        if !final { self.pump() }
      }
    }
  }
}
