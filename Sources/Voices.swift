import AVFoundation
import AppKit
import CoreAudio
import CryptoKit
import SwiftUI

struct VoiceCatalog {
  static let languages = [
    ("cn", "中配"), ("jp", "日配"), ("en", "英语"), ("kr", "韩语"), ("dialect", "中文方言"),
    ("ru", "俄语"), ("it", "意大利语"), ("de", "德语"), ("fr", "法语"), ("es", "西班牙语"), ("original", "联动原声"),
  ]
  static let click = "construction/c_ui/c_ui_charclick.mp3"
  static let file = Desktop.file.deletingLastPathComponent().appendingPathComponent(
    "voiceIndex.json")
  var index: [String: [String]] = [:]
  init() {
    for url in [Bundle.main.url(forResource: "voiceIndex", withExtension: "json"), Self.file]
      .compactMap({ $0 })
    {
      if let bytes = try? Data(contentsOf: url),
        let table = try? JSONDecoder().decode([String: [String]].self, from: bytes)
      {
        index.merge(table) { old, new in Array(Set(old + new)) }
      }
    }
  }
  static func refresh() async throws -> VoiceCatalog {
    let url = URL(
      string:
        "https://raw.githubusercontent.com/ShangGuanPeiYin/ArkMates/main/src/main/voiceIndex.json")!
    let data: Data
    do { data = try await OnlineLibrary.download(url, limit: 2_000_000) } catch {
      try Task.checkCancellation()
      data = try await OnlineLibrary.download(
        URL(
          string:
            "https://cdn.jsdelivr.net/gh/ShangGuanPeiYin/ArkMates@main/src/main/voiceIndex.json")!,
        limit: 2_000_000)
    }
    let table = try JSONDecoder().decode([String: [String]].self, from: data)
    guard table.count > 300, table["002_amiya"]?.contains("cn") == true else {
      throw PetError("配音目录无效，已保留原目录")
    }
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file, options: .atomic)
    return VoiceCatalog()
  }
  func tracks(_ model: Model) -> [String: [String]] {
    guard model.kind != "Enemy" else { return [:] }
    let stem = model.atlas.deletingPathExtension().lastPathComponent
    let key =
      model.kind == "Operator" || !stem.hasPrefix("build_char_")
      ? model.folder.lastPathComponent : String(stem.dropFirst(11))
    guard
      key.range(of: "^[0-9]{3,4}_[a-z0-9]+(_[a-z0-9_]+)?(#[0-9]+)?$", options: .regularExpression)
        != nil
    else { return [:] }
    let base = key.prefix(while: { $0 != "#" }).split(separator: "_").prefix(2).joined(
      separator: "_")
    var ids = key == base ? [key] : [key, base]
    if ["1001_amiya2", "1037_amiya3"].contains(base) { ids.append("002_amiya") }
    let dirs = [
      "cn": "voice_cn", "jp": "voice", "en": "voice_en", "kr": "voice_kr", "original": "voice",
    ]
    let suffix = ["dialect": "_cn_topolect", "it": "_ita"]
    var result = [String: [String]]()
    for (code, title) in Self.languages {
      for id in ids where index[id]?.contains(code) == true {
        result[title, default: []].append(
          (dirs[code] ?? "voice_custom") + "/char_" + id + (suffix[code] ?? "") + "/cn_034.mp3")
      }
    }
    return result
  }
  func available(_ model: Model, _ audio: SoundProfile) -> [String] {
    guard model.kind != "Enemy" else { return [] }
    let recordings = tracks(model)
    return Self.languages.map { $0.1 }.filter { recordings[$0] != nil || audio.voices[$0] != nil }
  }
  func choices(_ model: Model, _ audio: SoundProfile) -> [String] {
    var list = available(model, audio)
    let first = audio.language == "随机" ? list.randomElement() : audio.language
    if let first, let pos = list.firstIndex(of: first) {
      list.remove(at: pos)
      list.insert(first, at: 0)
    }
    return list
  }
}

actor VoiceCache {
  static let shared = VoiceCache()
  static let hosts = [
    "https://torappu.prts.wiki/assets/audio/",
    "https://raw.githubusercontent.com/ArknightsAssets/ArknightsAssets2/voice/assets/dyn/audio/sound_beta_2/",
  ]
  enum Result {
    case ready(Data)
    case missing, unavailable
  }
  private var inFlight = [String: Task<Result, Never>]()
  private var expired = [String: Date]()
  private let folder: URL
  typealias Loader = @Sendable (URL) async throws -> (Data, Int)
  private let load: Loader
  init(
    folder: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent("Audio"),
    load: @escaping Loader = { url in
      let (file, response) = try await OnlineLibrary.session.download(
        for: URLRequest(url: url, timeoutInterval: 6))
      defer { try? FileManager.default.removeItem(at: file) }
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      guard code == 200, response.url?.scheme == "https",
        let n = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
        (1...12_000_000).contains(n)
      else { return (Data(), code) }
      return (try Data(contentsOf: file), code)
    }
  ) {
    self.folder = folder
    self.load = load
  }
  static func valid(_ data: Data) -> Bool {
    guard data.count > 32, data.count <= 12_000_000, let player = try? AVAudioPlayer(data: data)
    else { return false }
    return player.duration > 0 && player.duration < 180
  }
  func get(_ key: String) async -> Result {
    if let task = inFlight[key] { return await task.value }
    if let until = expired[key], until > Date() { return .missing }
    let file = folder.appendingPathComponent(
      SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".mp3")
    if let data = try? Data(contentsOf: file), Self.valid(data) { return .ready(data) }
    let task = Task<Result, Never> { [load, folder] in
      var missing = 0
      for host in Self.hosts {
        guard let url = URL(string: host)?.appendingPathComponent(key) else { continue }
        do {
          let (data, code) = try await load(url)
          if code == 404 {
            missing += 1
            continue
          }
          guard code == 200, Self.valid(data) else { continue }
          try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          try? data.write(to: file, options: .atomic)
          return .ready(data)
        } catch { continue }
      }
      return missing == Self.hosts.count ? .missing : .unavailable
    }
    inFlight[key] = task
    let result = await task.value
    inFlight[key] = nil
    if case .missing = result { expired[key] = Date().addingTimeInterval(3600) }
    return result
  }
  func voice(_ model: Model, _ audio: SoundProfile, _ catalog: VoiceCatalog) async -> (
    Data?, String
  ) {
    guard audio.enabled, audio.voiceVolume > 0, model.kind != "Enemy" else { return (nil, "") }
    let tracks = catalog.tracks(model)
    for lang in catalog.choices(model, audio) {
      if let local = audio.voices[lang], local.isFileURL, let data = try? Data(contentsOf: local),
        Self.valid(data)
      {
        return (data, lang + " · 本地")
      }
      for path in tracks[lang] ?? [] {
        if Task.isCancelled { return (nil, "") }
        switch await get(path) {
        case .ready(let data): return (data, lang)
        case .missing: continue
        case .unavailable: return (nil, "配音源暂时不可用，请稍后再试")
        }
      }
    }
    return (nil, "暂无互动语音")
  }
}

// One cancellable sequence per desktop pet. A superseded load may fill the shared cache,
// but is never allowed to start playing after the next click.
final class PetAudio {
  private var task: Task<Void, Never>?
  private var player: AVAudioPlayer?
  private final class Pending { var result: VoiceCache.Result? }
  private var last: TimeInterval = 0
  private var lastDevice: AudioDeviceID?
  private static func output() -> (AudioDeviceID, TimeInterval) {
    func read<T>(
      _ object: AudioObjectID, _ key: AudioObjectPropertySelector,
      _ scope: AudioObjectPropertyScope, _ fallback: T
    ) -> T {
      var address = AudioObjectPropertyAddress(
        mSelector: key, mScope: scope, mElement: kAudioObjectPropertyElementMain)
      var size = UInt32(MemoryLayout<T>.size)
      var value = fallback
      let status = withUnsafeMutableBytes(of: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!)
      }
      return status == noErr ? value : fallback
    }
    let global = kAudioObjectPropertyScopeGlobal
    let device = read(
      AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, global,
      AudioDeviceID(0))
    let rate = read(device, kAudioDevicePropertyNominalSampleRate, global, 48000.0)
    let frames = read(
      device, kAudioDevicePropertyLatency, kAudioDevicePropertyScopeOutput, UInt32(0))
    return (device, min(0.9, 0.36 + Double(frames) / max(1, rate)))
  }
  var report: ((String) -> Void)?
  var catalog = VoiceCatalog()
  var defaults: SoundProfile?
  deinit { stop() }
  func stop() {
    task?.cancel()
    task = nil
    player?.stop()
    player = nil
  }
  func reset() {
    last = 0
    stop()
  }
  func play(_ pet: Companion, override: SoundProfile? = nil) {
    stop()
    let profile = override ?? pet.effective(defaults)
    let click = profile.click && profile.volume > 0
    guard click || (profile.enabled && profile.voiceVolume > 0 && pet.model.kind != "Enemy") else {
      report?("声音已关闭")
      return
    }
    let model = pet.model
    let catalog = self.catalog
    let now = ProcessInfo.processInfo.systemUptime
    let (device, delay) = Self.output()
    let warm = now - last > 5 || device != lastDevice
    last = now
    lastDevice = device
    report?("正在准备音频…")
    task = Task { @MainActor [weak self] in
      async let voice = VoiceCache.shared.voice(model, profile, catalog)
      let begin = ProcessInfo.processInfo.systemUptime
      var effect: AVAudioPlayer?
      if click {
        let pending = Pending()
        Task { @MainActor in pending.result = await VoiceCache.shared.get(VoiceCatalog.click) }
        while pending.result == nil && ProcessInfo.processInfo.systemUptime - begin < 1.2 {
          do { try await Task.sleep(nanoseconds: 20_000_000) } catch { return }
        }
        if case .ready(let data) = pending.result { effect = try? AVAudioPlayer(data: data) }
        if effect == nil { effect = Self.pop() }
      }
      guard !Task.isCancelled else { return }
      if let effect {
        self?.player = effect
        effect.volume = Float(profile.volume)
        effect.prepareToPlay()
        let ok = warm ? effect.play(atTime: effect.deviceCurrentTime + delay) : effect.play()
        if !ok {
          self?.fallbackClick(profile.volume)
        } else if warm {
          try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
        }
      }
      let (data, status) = await voice
      guard !Task.isCancelled else { return }
      if let data, let line = try? AVAudioPlayer(data: data) {
        line.volume = Float(profile.voiceVolume)
        line.prepareToPlay()
        let wait =
          self?.player?.isPlaying == true
          ? max(0, (self?.player?.duration ?? 0) - (self?.player?.currentTime ?? 0)) : 0
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(min(wait, 3) * 1e9)) }
        guard !Task.isCancelled else { return }
        self?.player = line
        let started =
          warm && !click ? line.play(atTime: line.deviceCurrentTime + delay) : line.play()
        self?.report?(started ? "正在播放 · " + status : "音频设备不可用")
      } else {
        self?.report?(status.isEmpty ? "点击音效" : status)
      }
    }
  }
  static func pop() -> AVAudioPlayer? {
    try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: "/System/Library/Sounds/Pop.aiff"))
  }
  private func fallbackClick(_ volume: Double) {
    player = Self.pop()
    player?.volume = Float(volume)
    player?.play()
  }
}
