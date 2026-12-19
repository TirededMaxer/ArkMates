# ArkMates for macOS

Independent native adaptation of [ArkMates](https://github.com/ShangGuanPeiYin/ArkMates/tree/85f84b1b9cec77f650d2b07d89db0a0a74cacc6f) by ShangGuanPeiYin, copyright © 2026 ShangGuanPeiYin. The SwiftUI interface adapts the original PRTS design, mark, color tokens, grid, preview and controls from src/renderer/settings.html and settings.css. The native implementation replaces the Electron application. The source of this adaptation is GPL-3.0-only, see LICENSE. No affiliation with the original project or any game publisher.

The macOS window and scheduling approach was informed by TirededMaxer/BongoCat. No BongoCat source, Cubism files or model artwork is included.

The Swift player reads a subset of the Spine 3.8 data formats independently. It does not include the Spine Runtimes or an external converter. Format references are the [binary](https://esotericsoftware.com/spine-binary-format), [JSON](https://esotericsoftware.com/spine-json-format) and [atlas](https://esotericsoftware.com/spine-atlas-format) specifications. Spine is a trademark of Esoteric Software LLC. No rights to third-party software or artwork are granted here.

The bundled example is original procedural artwork. External models, artwork and audio remain with their respective owners. Import only material you have permission to use.

The language availability table in Resources/voiceIndex.json is from [ArkMates v1.9.4](https://github.com/ShangGuanPeiYin/ArkMates/blob/e5423e127c5ec90fdabde8bb3edb659333cb5cc0/src/main/voiceIndex.json) by ShangGuanPeiYin (GPL-3.0). The macOS port adapts its audio routing and asset management logic. The table contains identifiers and language codes. Neither third-party recordings nor character models are included.
