# ArkMates for macOS

[下载 Apple Silicon 版](https://github.com/TirededMaxer/ArkMates/releases/latest) · [原版 ArkMates](https://github.com/ShangGuanPeiYin/ArkMates) · [许可与致谢](NOTICE.md)

原生 macOS 桌宠。SwiftUI 沿用原版 PRTS 界面的配色、网格、菱形标识和角色预览。AppKit 管理透明窗口，Metal 绘制动画。无需 Electron、聊天账户或 API Key。没有聊天窗口、AI 监测、审批、任务气泡、番茄钟或提醒服务。

## 第一次打开

1. 解压 ZIP，把 ArkMates 拖入「应用程序」。v0.2.0 为 arm64 临时签名版，未经过 Apple 公证。请先核对发布页的 SHA-256。遇到验证提示可查阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。
2. 默认显示原创桌宠「糯米」。点击角色互动，拖动改变位置，右键打开菜单。连续点击只触发互动。关闭设置后从菜单栏菱形图标重新打开。右键菜单栏图标可以恢复已隐藏的桌宠。
3. 在「干员与素材」选择「在线获取干员目录 → 读取目录」，即可浏览原版使用的 [Ark-Models](https://github.com/isHarryh/Ark-Models) 干员、服装与敌方单位。可按中英文名称、模型 ID、星级和服装筛选。此步骤只读取索引。选择云端素材时，应用会先请求确认。
4. **选择服装，点击「下载并部署」即可直接使用。** v0.2.0 在应用内解析 Spine 3.8 的 .skel、JSON、.atlas 和 PNG。无需安装转换器或开发工具。只使用你有权使用的素材。
5. 如需试用原创服装，选择「在线获取干员目录 → 原创示例 → 读取目录」，再点击「糯米」并确认下载。示例使用原始二进制骨骼，文件名含有 #，与一般模型走相同的下载和部署流程。

## 从 v0.1.0 升级

退出旧版本后替换应用。原有目录和已下载文件保留在原位置。若上次下载成功后出现“原始 Spine 文件需要本地转换工具”，在「已下载」中重新选择该服装即可。已删除的数据需要重新读取目录并下载。也可以选择「导入本地」，打开带 models_data.json 的目录，或带同名 .atlas 和 .skel / .json 及贴图的单个角色目录。

## 动画兼容性

Swift 播放器直接计算骨骼层级、关键帧、贴图区域、网格权重、变形、剪裁和绘制顺序。支持多页图集及预乘透明度标记。保留对 v0.1.0 已预处理的 .arkmotion 文件的读取。应用不依赖或分发官方 Spine Runtimes。

当前实现面向 3.8 桌宠资源，不能视为完整的 Spine 编辑器预览。复杂的骨骼约束、非凸遮罩、多皮肤混合和双色着色可能与原作不同。外部游戏素材和配音不随软件分发。

## 纯桌宠功能

- 最多 12 个独立槽位，分别设置尺寸、不透明度、巡逻范围、移动速度、鼠标穿透和锁定位置。
- 设置侧栏可预览待机、移动、互动及特殊动作。可选本地互动音频，分别调整音效和语音音量。没有内置游戏语音库。
- 支持跟随桌面、全屏时自动隐藏以及 15、24、30、60 FPS。全屏状态取自系统演示选项，不使用私有逐屏接口。
- 设置及用户主动下载的素材保存在 ~/Library/Application Support/io.github.TirededMaxer.ArkMates。

## 开发与验证

在 Mac 上使用 Xcode 构建。桌面回归测试需要图形会话和 Python 3，联网测试另需访问 GitHub。

```bash
bash Scripts/build.sh
ARK_TEST_NETWORK=1 bash Scripts/test.sh
bash Scripts/package.sh
```

测试未设置 ARK_TEST_NETWORK 时跳过联网步骤。测试使用独立的应用标识和临时配置。产物在 dist 下。测试使用原创 JSON 和二进制骨骼样例。联网检查读取上游目录，并使用本仓库原创 .skel 服装验证下载、部署、四个动作及清空内存缓存后的重新加载。可通过 ARK_TEST_SAMPLES 指定额外的成对导出样例目录，每个子目录需包含同名的 .atlas、.json、.skel 和对应 PNG 贴图。未逐个验证外部角色、特殊遮罩、第三方语音和多显示器组合。

源代码按 GPL-3.0-only 发布。第三方素材与依赖受各自条款约束。详见 [NOTICE.md](NOTICE.md)。
