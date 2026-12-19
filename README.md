# ArkMates for macOS

[下载 Apple Silicon 版](https://github.com/TirededMaxer/ArkMates/releases/latest) · [原版 ArkMates](https://github.com/ShangGuanPeiYin/ArkMates) · [许可与致谢](NOTICE.md)

原生 macOS 桌宠。SwiftUI 沿用原版 PRTS 界面的配色、网格、菱形标识和角色预览。AppKit 管理透明窗口，Metal 绘制动画。无需 Electron、聊天账户或 API Key。没有聊天窗口、AI 监测、审批、任务气泡、番茄钟或提醒服务。

## 第一次打开

1. 解压 ZIP，把 ArkMates 拖入「应用程序」。v0.1.0 为 arm64 临时签名版，未经过 Apple 公证。请先核对发布页的 SHA-256。遇到验证提示可查阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。
2. 默认显示原创桌宠「糯米」。点击角色互动，拖动改变位置，右键打开菜单。连续点击只触发互动。关闭设置后从菜单栏菱形图标重新打开。右键菜单栏图标可以恢复已隐藏的桌宠。
3. 在「干员与素材」选择「在线获取干员目录 → 读取目录」，即可浏览原版使用的 [Ark-Models](https://github.com/isHarryh/Ark-Models) 干员、服装与敌方单位。可按中英文名称、模型 ID、星级和服装筛选。此步骤只读取索引。选择云端素材时，应用会先请求确认。
4. **原始 Spine 3.8 模型需要另装本地转换工具。** 下面列出了条件。已有素材可以用「导入本地」选择包含 models_data.json 的素材库，或包含同名 .atlas 和 .skel / .json 以及贴图的目录。只导入可信、已获授权的素材。
5. 如果只想体验换装，在在线目录对话框选「原创示例 → 读取目录」，选择「糯米 · 晚霞」。这套素材已提供 .arkmotion，可以直接播放。

## 本地转换工具

播放器使用准备好的 .arkmotion 动作数据与 PNG 贴图。公开 ZIP 不含游戏资源、Spine Runtimes 或转换器。原版模型使用的 .skel 文件需要在本机转换。未安装工具时仍可浏览目录、运行内置桌宠和使用已转换的素材。

转换器独立于播放器。它使用 Esoteric Software 的 Spine C++ 3.8，受其[运行库许可](https://esotericsoftware.com/spine-runtimes-license)和[编辑器许可](https://esotericsoftware.com/spine-editor-license)约束。请先确认自己的使用符合许可条件。安装脚本不授予许可证，也不会把运行库装进播放器。游戏素材的权利仍属于原权利人。

具备相应使用权限后，在 Mac 上准备 Xcode 命令行工具和 Python 3。下载对应版本的源码压缩包，解压后在项目根目录运行

```bash
bash Scripts/exporter.sh --install
```

脚本按固定版本下载源码、核对文件、编译工具并复制到用户应用支持目录。完成后重新打开 ArkMates，在「软件设置」确认工具已安装。首次使用原始模型时，工具在本机生成动作缓存。单个动作上限为 120 秒，单个动作文件上限为 192 MiB。播放器以 30 Hz 采样数据为基础，在网格拓扑一致时插值。

## 纯桌宠功能

- 最多 12 个独立槽位，分别设置尺寸、不透明度、巡逻范围、移动速度、鼠标穿透和锁定位置。
- 设置侧栏可预览待机、移动、互动及特殊动作。可选本地互动音频，分别调整音效和语音音量。没有内置游戏语音库。
- 支持跟随桌面、全屏时自动隐藏以及 15、24、30、60 FPS。全屏状态取自系统演示选项，不使用私有逐屏接口。
- 设置及用户主动下载的素材保存在 ~/Library/Application Support/io.github.TirededMaxer.ArkMates。转换缓存位于 ~/Library/Caches/io.github.TirededMaxer.ArkMates。

## 开发与验证

需要带图形桌面的 Mac、Xcode、Python 3 和网络。构建脚本用本地转换器处理原创示例。运行测试前请确认转换器的许可条件。

```bash
bash Scripts/build.sh
ARK_TEST_NETWORK=1 bash Scripts/test.sh
bash Scripts/package.sh
```

测试未设置 ARK_TEST_NETWORK 时跳过联网步骤。测试使用独立的应用标识和临时配置。产物在 dist 下。测试使用原创 JSON 和二进制骨骼样例。联网检查读取上游目录，并使用本仓库原创服装验证下载、部署及绘制。未逐个验证外部角色、特殊遮罩、第三方语音和多显示器组合。

源代码按 GPL-3.0-only 发布。第三方素材与依赖受各自条款约束。详见 [NOTICE.md](NOTICE.md)。
