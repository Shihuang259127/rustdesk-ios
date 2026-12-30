import Foundation
import SherpaOnnxC

enum OfflineEngine: String, CaseIterable {
  case qwen, senseVoice

  var directory: URL {
    let folder = self == .qwen ? "qwen3-asr-0.6b-68818b23" : "sensevoice-int8-2365baea"
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(folder, isDirectory: true)
  }

  var installed: Bool {
    let files = self == .qwen
      ? ["ready", "conv_frontend.onnx", "encoder.int8.onnx", "decoder.int8.onnx",
         "tokenizer/merges.txt", "tokenizer/tokenizer_config.json", "tokenizer/vocab.json"]
      : ["ready", "model.int8.onnx", "tokens.txt"]
    return files.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
  }

  static let key = "rustdesk.speech.engine"
  static var selected: OfflineEngine? {
    let defaults = UserDefaults.standard
    let name = defaults.string(forKey: key) ?? (defaults.bool(forKey: "rustdesk.qwen.enabled") ? "qwen" : "apple")
    guard let engine = OfflineEngine(rawValue: name), engine.installed else { return nil }
    return engine
  }
}

// All C handles live on one worker. Audio is kept in RAM for one press only.
final class OfflineSpeech {
  private let engine: OfflineEngine
  private static var loaded: OfflineEngine?
  private static let worker = DispatchQueue(label: "rustdesk.speech", qos: .userInitiated)
  private static var model: OpaquePointer?

  private static func releaseModel() {
    if let ptr = model { SherpaOnnxDestroyOfflineRecognizer(ptr) }
    model = nil
    loaded = nil
  }

  static func unload() {
    worker.async { releaseModel() }
  }

  private static func load(_ engine: OfflineEngine) -> OpaquePointer? {
    if loaded == engine, let ptr = model { return ptr }
    releaseModel()
    guard engine.installed else { return nil }
    var cfg = SherpaOnnxOfflineRecognizerConfig()
    let root = engine.directory.path
    let paths = engine == .qwen
      ? [root + "/conv_frontend.onnx", root + "/encoder.int8.onnx", root + "/decoder.int8.onnx",
         root + "/tokenizer", "RustDesk,Codex,GitHub,Windows"]
      : [root + "/model.int8.onnx", root + "/tokens.txt", "auto"]
    let strings = (["greedy_search", "cpu"] + paths).map { path in path.withCString { ptr in strdup(ptr) } }
    defer { strings.forEach { free($0) } }
    guard strings.allSatisfy({ $0 != nil }) else { return nil }
    cfg.decoding_method = UnsafePointer(strings[0]!)
    cfg.model_config.provider = UnsafePointer(strings[1]!)
    cfg.model_config.num_threads = 2
    switch engine {
    case .senseVoice:
      cfg.feat_config.sample_rate = 16000
      cfg.feat_config.feature_dim = 80
      cfg.model_config.sense_voice.model = UnsafePointer(strings[2]!)
      cfg.model_config.tokens = UnsafePointer(strings[3]!)
      cfg.model_config.sense_voice.language = UnsafePointer(strings[4]!)
      cfg.model_config.sense_voice.use_itn = 1
    case .qwen:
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
    }
    loaded = engine
    model = SherpaOnnxCreateOfflineRecognizer(&cfg)
    return model
  }

  private static func decode(_ pcm: [Float], rate: Int, engine: OfflineEngine) -> String? {
    guard let model = load(engine), let stream = SherpaOnnxCreateOfflineStream(model) else { return nil }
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
  private let report: (String, Bool) -> Void
  private var samples = [Float]()
  private var committed = ""
  private var busy = false
  private var ending = false
  private var silence = 0
  private var voiced = false

  init(engine: OfflineEngine, rate: Int, report: @escaping (String, Bool) -> Void) {
    self.engine = engine
    self.rate = rate
    self.report = report
    // Overlap cold model loading with the first audio buffers.
    Self.worker.async { [weak self] in
      guard self != nil else { return }
      _ = OfflineSpeech.load(engine)
    }
  }

  // Main queue. Apple supplies previews. Decode each audio sample only once.
  func append(_ pcm: [Float], peak: Float) {
    guard !ending else { return }
    if peak > 0.008 { silence = 0; voiced = true } else { silence += pcm.count }
    samples.append(contentsOf: pcm)
    if !voiced && samples.count > rate { samples = Array(samples.suffix(rate / 3)) }
    if samples.count > 30 * rate {
      ending = true
      report("", true)
      return
    }
    pump()
  }

  func finish() { ending = true; pump() }

  private func pump() {
    guard !busy else { return }
    guard voiced && samples.count >= rate / 5 else {
      if ending { report(committed, false) }
      return
    }
    // Keep long holds bounded. Prefer a pause near the 14 s segment limit.
    guard ending || samples.count >= 14 * rate ||
          (samples.count >= 12 * rate && silence >= rate / 2) else { return }
    let count = min(samples.count, rate * 14)
    let pcm = Array(samples.prefix(count))
    samples.removeFirst(count)
    silence = 0
    voiced = !samples.isEmpty
    busy = true
    let sampleRate = rate
    let currentEngine = engine
    Self.worker.async { [weak self] in
      guard self != nil else { return }
      let text = OfflineSpeech.decode(pcm, rate: sampleRate, engine: currentEngine)
      DispatchQueue.main.async { [weak self] in
        guard let self = self else { return }
        self.busy = false
        guard let text = text else { self.report("", true); return }
        self.committed += text
        self.pump()
      }
    }
  }
}
