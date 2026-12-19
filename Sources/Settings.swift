// PRTS palette and visual layout adapted from ShangGuanPeiYin/ArkMates (see NOTICE.md).
import SwiftUI

extension Color {
  fileprivate init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
}
private let cyan = Color(rgb: 0x0098dc)
private let ink = Color(rgb: 0x181c22)
private let carbon = Color(rgb: 0x1f242c)
private let slate = Color(rgb: 0x647082)
private let input = Color(rgb: 0xf8fafc)
private let edge = ink.opacity(0.12)

private struct GridPaper: View {
  var step: CGFloat = 24
  var body: some View {
    Canvas { ctx, size in
      var path = Path()
      for x in stride(from: 0, to: size.width, by: step) {
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: size.height))
      }
      for y in stride(from: 0, to: size.height, by: step) {
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
      }
      ctx.stroke(path, with: .color(ink.opacity(step == 24 ? 0.045 : 0.08)), lineWidth: 1)
    }.background(Color(rgb: step == 24 ? 0xedf0f4 : 0xe6ebf1))
  }
}

private struct Preview: NSViewRepresentable {
  let store: Desktop
  let model: Model
  func makeNSView(context: Context) -> NSView {
    guard let rig = try? Rig(model, store.gpu) else { return NSView() }
    let view = Stage(rig, gpu: store.gpu)
    store.preview = view
    return view
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
}

extension View {
  fileprivate func tile(_ bg: Color = .white, radius: CGFloat = 5, border: Color = edge)
    -> some View
  {
    background(RoundedRectangle(cornerRadius: radius).fill(bg))
      .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border))
  }
  fileprivate func card() -> some View {
    padding(17).frame(maxWidth: .infinity, alignment: .leading).tile(.white, radius: 8)
      .shadow(color: ink.opacity(0.045), radius: 5, y: 3)
  }
}

struct SettingsView: View {
  @ObservedObject var store: Desktop
  @State private var online = false
  @State private var source = OnlineLibrary.upstream
  @State private var pending: Model?
  @State private var query = ""
  @State private var filter = "全部"
  @State private var selection: OperatorGroup?
  private var pet: Companion { store.current }
  private var shown: [OperatorGroup] {
    store.groups.filter { $0.matches(filter, query: query) }
  }
  private func choose(_ model: Model) {
    selection = nil
    if model.remote != nil { pending = model } else { store.deploy(model) }
  }
  private func skinPicker(_ group: OperatorGroup) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      section(group.name + "  /  服装切换")
      ScrollView {
        VStack(spacing: 6) {
          ForEach(group.skins) { model in
            Button {
              selection = nil
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { choose(model) }
            } label: {
              HStack {
                VStack(alignment: .leading) {
                  Text(model.name).font(.headline)
                  Text(model.atlas.lastPathComponent).font(.caption).foregroundStyle(slate)
                }
                Spacer()
                Text(model.id == pet.model.id ? "已部署" : (model.remote == nil ? "部署" : "云端"))
                  .foregroundStyle(cyan)
              }.padding(10).tile(input).contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }.padding(2)
      }.frame(height: min(350, CGFloat(group.skins.count) * 66))
      HStack {
        Spacer()
        Button("取消") { selection = nil }.keyboardShortcut(.cancelAction)
      }
    }.padding(24).frame(width: 470).environment(\.colorScheme, .light)
  }
  private let pages = ["干员与素材", "行为与巡逻", "软件设置"]
  private let headings = ["OPERATOR DEPLOYMENT", "BEHAVIOR & PATROL", "SYSTEM SETTINGS"]
  private let titles = ["干员部署与素材管理", "桌面显示与巡逻", "软件设置"]
  private let subtitles = [
    "选择角色或服装，左侧预览动作。原始 Spine 3.8 素材需先安装本地转换工具。", "每只桌宠可单独设置位置、动作和活动范围。", "管理窗口行为、动画帧率和启动偏好。",
  ]
  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 15) {
          header
          if store.page == 0 {
            library
            audio
          }
          if store.page == 1 {
            behavior
            patrol
          }
          if store.page == 2 { system }
        }.padding(24)
      }.frame(maxWidth: .infinity, maxHeight: .infinity).background(GridPaper())
    }.font(.system(size: 13)).foregroundStyle(ink).buttonStyle(.plain).tint(cyan)
      .environment(\.colorScheme, .light)
      .sheet(item: $selection) { group in skinPicker(group) }
      .sheet(isPresented: $online) {
        VStack(alignment: .leading, spacing: 14) {
          section("在线获取干员目录")
          Text("默认读取原版使用的 Ark-Models 索引，仅载入角色和服装目录。部署原始模型需另装本地转换工具。请只使用获授权的素材。").fixedSize(
            horizontal: false, vertical: true)
          TextField("HTTPS 素材库根目录", text: $source).textFieldStyle(.roundedBorder)
          HStack {
            Button("原版目录") { source = OnlineLibrary.upstream }
            Button("原创示例") { source = OnlineLibrary.example }
            Spacer()
            Button("取消") { online = false }
            Button("读取目录") {
              online = false
              Task { await store.sync(source) }
            }.keyboardShortcut(.defaultAction)
          }
        }.padding(24).frame(width: 540)
      }
      .confirmationDialog(
        "下载并部署这套素材？",
        isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
        presenting: pending
      ) { model in
        Button("下载并部署") { Task { await store.download(model) } }
        Button("取消", role: .cancel) {}
      } message: { model in
        Text(model.name + " · " + (model.remote?.host ?? "") + "。仅使用受信任且已获授权的素材。")
      }
      .alert(
        "ArkMates",
        isPresented: Binding(
          get: { !store.message.isEmpty }, set: { if !$0 { store.message = "" } })
      ) {
        Button("确定") { store.message = "" }
      } message: {
        Text(store.message)
      }
  }
  private func chip(
    _ title: String, _ selected: Bool = false, _ color: Color = carbon,
    _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular))
        .padding(.horizontal, 11).frame(height: 28)
        .foregroundStyle(selected ? Color.white : ink)
        .tile(selected ? color : input, radius: 4)
    }
  }
  private func section(_ title: String) -> some View {
    HStack(spacing: 9) {
      Rectangle().fill(cyan).frame(width: 3, height: 20)
      Text(title).font(.system(size: 14, weight: .bold))
    }
  }
  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        ZStack {
          RoundedRectangle(cornerRadius: 4).fill(carbon)
          Rectangle().stroke(cyan, lineWidth: 1.8).frame(width: 13, height: 13).rotationEffect(
            .degrees(45))
          Rectangle().fill(cyan).frame(width: 6, height: 6).rotationEffect(.degrees(45))
        }.frame(width: 34, height: 34)
        VStack(alignment: .leading, spacing: 3) {
          Text("ArkMates // PRTS").font(.system(size: 15, weight: .bold))
          Text("RHODES ISLAND COMPANION").font(.system(size: 10, design: .monospaced)).tracking(0.5)
            .foregroundStyle(slate)
        }
      }
      Divider()
      HStack {
        Text("SQUAD").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(
          cyan)
        Text("已部署  \(store.prefs.pets.count) / 12").font(.caption.bold())
        Spacer()
        chip("−") { store.remove() }.disabled(store.prefs.pets.count == 1)
        chip("+", true, cyan) { store.add() }.disabled(store.prefs.pets.count == 12)
      }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 4)
      {
        ForEach(Array(store.prefs.pets.enumerated()), id: \.element.id) { i, p in
          Button {
            store.selected = i
            store.motion = 0
          } label: {
            Text(String(format: "%02d", i + 1)).font(
              .system(size: 11, weight: .bold, design: .monospaced)
            )
            .frame(maxWidth: .infinity).frame(height: 24)
            .foregroundStyle(i == store.selected ? Color.white : slate)
            .tile(i == store.selected ? carbon : .white).opacity(p.visible ? 1 : 0.5)
          }.help(p.model.name)
        }
      }
      VStack(spacing: 7) {
        HStack {
          Text("SLOT  " + String(format: "%02d", store.selected + 1)).font(
            .system(size: 10, weight: .bold, design: .monospaced)
          ).foregroundStyle(slate)
          Spacer()
          Button(pet.visible ? "隐藏" : "显示") { store.toggle() }.foregroundStyle(cyan)
        }
        ZStack {
          GridPaper(step: 16)
          Preview(store: store, model: pet.model).id(pet.model.id)
          Canvas { ctx, size in
            for x in [CGFloat(6), size.width - 6] {
              for y in [CGFloat(6), size.height - 6] {
                var p = Path()
                p.move(to: CGPoint(x: x + (x == 6 ? 8 : -8), y: y))
                p.addLine(to: CGPoint(x: x, y: y))
                p.addLine(to: CGPoint(x: x, y: y + (y == 6 ? 8 : -8)))
                ctx.stroke(p, with: .color(cyan.opacity(0.75)), lineWidth: 1)
              }
            }
          }.allowsHitTesting(false)
        }.frame(height: 154).clipShape(RoundedRectangle(cornerRadius: 4))
        Text(pet.model.name).font(.headline).lineLimit(1)
        Text(pet.model.atlas.deletingPathExtension().lastPathComponent).font(
          .system(size: 11, design: .monospaced)
        ).foregroundStyle(slate).lineLimit(1)
        HStack(spacing: 5) {
          ForEach(0..<4, id: \.self) { i in
            chip(["待机", "移动", "互动", "特殊"][i], store.motion == i) {
              store.motion = i < 2 ? i : 0
              store.preview?.play(i, once: i >= 2)
            }
          }
        }
      }.padding(10).tile().overlay(alignment: .top) {
        Rectangle().fill(carbon).frame(height: 3).padding(.horizontal, 5)
      }
      ForEach(pages.indices, id: \.self) { i in
        let active = store.page == i
        Button {
          store.page = i
        } label: {
          HStack(spacing: 14) {
            Rectangle().fill(active ? cyan : .clear).frame(width: 3, height: 23)
            Text("0\(i+1)").font(.system(size: 11, design: .monospaced)).foregroundStyle(
              active ? cyan : slate)
            Text(pages[i]).fontWeight(active ? .bold : .regular)
            Spacer()
          }.frame(height: 36).tile(active ? .white : .clear, border: active ? edge : .clear)
            .contentShape(Rectangle())
        }
      }
      Spacer(minLength: 0)
      HStack {
        Circle().fill(Color(rgb: 0x0d9488)).frame(width: 7, height: 7)
        Text("设置自动实时生效").font(.caption)
        Spacer()
      }.padding(10).tile()
    }.padding(14).frame(width: 264).background(Color(rgb: 0xf6f8fa))
  }
  private var header: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("// 0\(store.page+1)  " + headings[store.page]).font(
        .system(size: 11, weight: .bold, design: .monospaced)
      )
      .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3).background(carbon)
      HStack {
        Text(titles[store.page]).font(.system(size: 21, weight: .bold))
        Spacer()
        if store.page == 0 {
          if store.busy { ProgressView().controlSize(.small) }
          chip("导入本地…") { store.choose(false) }.disabled(store.busy)
          chip("在线获取干员目录", true, cyan) { online = true }.disabled(store.busy)
        }
      }
      Text(subtitles[store.page]).foregroundStyle(slate)
      Divider().padding(.top, 6)
    }
  }
  private var library: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(slate)
        TextField("搜索干员名、服装或模型 ID…", text: $query).textFieldStyle(.plain)
      }.padding(10).tile(input, border: ink.opacity(0.2))
      HStack {
        ForEach(["全部", "已下载", "干员", "有时装", "六星", "五星", "敌方单位"], id: \.self) { title in
          chip(title, filter == title, cyan) { filter = title }
        }
        Spacer()
        Text("\(shown.count) 项").foregroundStyle(slate).font(.caption)
      }
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 9)], spacing: 9) {
          ForEach(shown) { group in
            let active = group.skins.contains { $0.id == pet.model.id }
            Button {
              if group.skins.count > 1 { selection = group } else { choose(group.skins[0]) }
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                HStack {
                  Text(group.name).fontWeight(.bold).lineLimit(1)
                  Spacer(minLength: 2)
                  if active {
                    Text("已部署").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                      .padding(2).background(carbon)
                  } else if !group.local {
                    Image(systemName: "icloud.and.arrow.down").foregroundStyle(cyan)
                  }
                }
                HStack(spacing: 2) {
                  Text(
                    group.skins[0].kind == nil
                      ? "本地" : (group.enemy ? "敌方单位" : "\(group.skins.count) 套服装"))
                  Spacer(minLength: 1)
                  Text(String(repeating: "★", count: min(6, max(0, group.rarity)))).font(
                    .system(size: 10)
                  )
                  .foregroundStyle(group.rarity >= 5 ? Color(rgb: 0xe9a000) : slate)
                }.font(.caption).foregroundStyle(slate)
              }.padding(10).tile(active ? cyan.opacity(0.07) : input, border: active ? cyan : edge)
                .overlay(alignment: .leading) {
                  Rectangle().fill(
                    group.rarity >= 5 ? Color(rgb: 0xffb000) : (active ? cyan : slate)
                  ).frame(width: 4).cornerRadius(2)
                }
            }.disabled(store.busy).help(group.skins[0].name)
          }
        }
        if shown.isEmpty { Text("没有匹配的模型").foregroundStyle(slate).padding(20) }
      }.frame(height: store.models.count > 4 ? 260 : 78)
      if let root = store.prefs.library {
        HStack {
          Text(
            "\(store.groups.filter{$0.skins[0].kind == "Operator"}.count) 位干员  ·  \(store.models.count-1) 个外部模型"
          ).foregroundStyle(slate).help(root.path)
          Spacer()
          chip("刷新") {
            store.gpu.motions.removeAllObjects()
            store.gpu.cache.removeAllObjects()
            store.loadLibrary(root)
          }
        }
      } else {
        Text("点击「在线获取干员目录」载入原版干员与服装，也可以导入已有本地素材。").foregroundStyle(slate).font(.caption)
      }
    }.card()
  }
  private func option(_ title: String, _ value: Binding<Bool>) -> some View {
    Toggle(title, isOn: value).toggleStyle(.switch).controlSize(.small).padding(10).tile(input)
  }
  private func slider(
    _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ suffix: String = "%"
  ) -> some View {
    VStack(spacing: 7) {
      HStack {
        Text(title)
        Spacer()
        Text("\(Int((value.wrappedValue*(suffix=="%" ? 100 : 1)).rounded()))\(suffix)")
          .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(cyan)
          .padding(3).background(cyan.opacity(0.08))
      }
      Slider(
        value: Binding(
          get: { value.wrappedValue },
          set: { v in value.wrappedValue = suffix == "%" ? (v * 100).rounded() / 100 : v.rounded() }
        ), in: range
      ).controlSize(.small)
    }.padding(11).tile(input)
  }
  private var audio: some View {
    VStack(alignment: .leading, spacing: 13) {
      section("点击音效与互动语音")
      HStack {
        option("点击音效", store.bind(\.sound))
        HStack {
          Text(pet.voice?.lastPathComponent ?? "未设置互动语音").lineLimit(1)
          Spacer()
          chip("选择…") { store.choose(true) }
          if pet.voice != nil { chip("移除") { store.bind(\.voice).wrappedValue = nil } }
        }.frame(maxWidth: .infinity).padding(8).tile(input)
      }
      HStack {
        slider("点击音效音量", store.bind(\.volume), 0...1)
        slider("互动语音音量", store.bind(\.voiceVolume), 0...1)
      }
      chip("试听点击效果") { store.actors[pet.id]?.interact() }
    }.card()
  }
  private var behavior: some View {
    VStack(alignment: .leading, spacing: 13) {
      section("桌面显示与行为参数")
      HStack {
        slider("桌宠尺寸", store.bind(\.size), 100...520, " pt")
        slider("不透明度", store.bind(\.opacity), 0.15...1)
      }
      HStack {
        option("锁定位置", store.bind(\.locked))
        option("鼠标穿透", store.bind(\.passthrough))
      }
      slider("专属待机等待时间", store.bind(\.rest), 5...300, " 秒")
      Text("开启鼠标穿透后，可从菜单栏菱形图标重新打开设置。").font(.caption).foregroundStyle(slate)
    }.card()
  }
  private var patrol: some View {
    VStack(alignment: .leading, spacing: 12) {
      section("桌面巡逻")
      option("自动巡逻", store.bind(\.patrol))
      if pet.locked { Text("位置已锁定，解锁后恢复巡逻。").foregroundStyle(slate) }
      slider("移动速度", store.bind(\.speed), 10...180, " pt/s")
      HStack {
        slider("左边界", store.bind(\.lower), 0...max(0.01, pet.upper - 0.05))
        slider("右边界", store.bind(\.upper), min(0.99, pet.lower + 0.05)...1)
      }
    }.card()
  }
  private var system: some View {
    VStack(alignment: .leading, spacing: 14) {
      section("窗口与性能")
      option(
        "跟随所有桌面和全屏空间",
        Binding(
          get: { store.prefs.onAllSpaces },
          set: {
            store.prefs.onAllSpaces = $0
            store.update()
          }))
      option(
        "全屏时自动隐藏桌宠",
        Binding(
          get: { store.prefs.hideFullscreen ?? false },
          set: {
            store.prefs.hideFullscreen = $0
            store.save()
          }))
      option(
        "启动时打开设置中心",
        Binding(
          get: { store.prefs.openSettings },
          set: {
            store.prefs.openSettings = $0
            store.save()
          }))
      HStack {
        Text("动画刷新率")
        Spacer()
        ForEach([15, 24, 30, 60], id: \.self) { rate in
          chip("\(rate) FPS", store.prefs.fps == rate) {
            store.prefs.fps = rate
            store.schedule()
            store.save()
          }
        }
      }.padding(12).tile(input)
      HStack {
        Text("Spine 3.8 本地转换工具")
        Spacer()
        if FileManager.default.isExecutableFile(
          atPath: Desktop.file.deletingLastPathComponent().appendingPathComponent(
            "Tools/arkmates-export"
          ).path)
        {
          Text("已安装").foregroundStyle(Color(rgb: 0x0d9488))
        } else {
          Text("未安装").foregroundStyle(slate)
          Link(
            "查看安装说明 ↗", destination: URL(string: "https://github.com/TirededMaxer/ArkMates#readme")!
          ).foregroundStyle(cyan)
        }
      }.padding(12).tile(input)
      Divider()
      Text("ArkMates  /  macOS  ·  0.1.0").font(.system(size: 12, design: .monospaced))
        .foregroundStyle(slate)
      HStack {
        chip("显示全部桌宠") { store.showAll() }
        Spacer()
        chip("退出 ArkMates") { store.quit() }
      }
    }.card()
  }
}
