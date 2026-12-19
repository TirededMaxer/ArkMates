import AVFoundation
import AppKit

private actor FakeHost {
  var calls = [URL]()
  let data: Data
  init(_ sample: Data) { data = sample }
  func response(_ url: URL) -> (Data, Int) {
    calls.append(url)
    if url.path.contains("timeout") { return (Data(), 503) }
    if url.path.contains("absent") || url.host == "torappu.prts.wiki" { return (Data(), 404) }
    return (data, 200)
  }
}

extension Desktop {
  @MainActor func checkAudio() async throws {
    let root = Self.file.deletingLastPathComponent().appendingPathComponent("Audio-Test")
    let sample = URL(fileURLWithPath: "/System/Library/Sounds/Pop.aiff")
    let data = try Data(contentsOf: sample)
    let server = FakeHost(data)
    let cache = VoiceCache(folder: root) { await server.response($0) }
    let name = "voice_cn/char_123_sample_skin#11/cn_034.mp3"
    async let a = cache.get(name)
    async let b = cache.get(name)
    guard case .ready = await a, case .ready = await b, case .ready = await cache.get(name),
      await server.calls.count == 2, await server.calls.last?.absoluteString.contains("%23") == true
    else { throw PetError("audio load coalescing") }
    let file = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil)[0]
    try Data("broken".utf8).write(to: file)
    guard case .ready = await cache.get(name), await server.calls.count == 4 else {
      throw PetError("audio repair")
    }
    guard case .missing = await cache.get("absent"), case .missing = await cache.get("absent"),
      await server.calls.count == 6, case .unavailable = await cache.get("timeout"),
      case .unavailable = await cache.get("timeout"), await server.calls.count == 10
    else { throw PetError("failure classification") }
    var profile = SoundProfile(
      click: false, language: "日配", voices: ["日配": sample], voiceVolume: 0.1)
    var enemy = Model.example
    enemy.kind = "Enemy"
    guard voices.available(enemy, profile).isEmpty,
      await cache.voice(enemy, profile, voices).0 == nil,
      await cache.voice(.example, profile, voices).0 == data
    else { throw PetError("local voice override") }
    let output = PetAudio()
    var result = [String]()
    output.report = { result.append($0) }
    output.play(current, override: profile)
    output.play(current, override: profile)
    try await Task.sleep(nanoseconds: 750_000_000)
    guard result.filter({ $0.contains("正在播放") }).count == 1 else {
      throw PetError("audio sequence " + result.joined())
    }
    profile.enabled = false
    output.play(current, override: profile)
    guard result.last == "声音已关闭" else { throw PetError("mute") }
    print(
      "PASS audio shares requests, retries backup, repairs cache, distinguishes 404, silences enemies, plays local override and cancels repeated clicks"
    )
  }
}
