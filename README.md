# FloatingLyrics

给 macOS 上的 Apple Music 加一个悬浮歌词条：始终置顶、可鼠标穿透、歌词随播放进度变色。

A floating, always-on-top synced lyrics overlay for Apple Music on macOS, with karaoke-style progress highlighting.

## 功能

- 悬浮在所有窗口和全屏应用之上，可拖动，锁定后鼠标点击会穿透
- 歌词随播放进度从左到右变色
  - LRCLIB 提供逐词时间轴的歌曲：按真实的逐词时间变色
  - 其他歌曲：按每行时长估算，匀速变色
- 自动搜索歌词，中日韩歌曲优先网易云（带中文翻译），其他歌曲优先 LRCLIB
- 样式可调：字体、字重、字号、颜色和配色预设、阴影或描边、对齐、宽度、背景透明度、第二行显示翻译或下一句、切换淡入淡出
- 歌词时间偏移可手动微调
- 菜单栏应用，不占 Dock

## 构建和运行

需要 macOS 13 或更新版本，以及 Xcode 命令行工具（`xcode-select --install`）。

```bash
./build.sh
```

```bash
open build/FloatingLyrics.app
```

第一次运行时，系统会询问是否允许 FloatingLyrics 控制“音乐”，需要点允许，否则读不到播放信息。之后可以在 系统设置 › 隐私与安全性 › 自动化 里修改。

`build.sh` 使用临时签名（ad-hoc），所以每次重新编译后系统可能会再次询问这个权限。

## 使用

所有操作都在菜单栏的图标里：

| 菜单项 | 作用 |
| --- | --- |
| 显示歌词 | 显示或隐藏歌词条 |
| 锁定（鼠标穿透） | 锁定位置并隐藏背景，鼠标点击会穿过歌词条 |
| 歌词提前 / 延后 0.5 秒 | 歌词和歌曲对不上时微调 |
| 歌词样式… | 打开样式设置窗口 |
| 重新搜索歌词 | 清掉当前歌曲的缓存重新搜索 |

## 工作原理

| 部分 | 实现 | 文件 |
| --- | --- | --- |
| 播放信息 | 通过 AppleScript 读取 Music.app 的歌曲和播放位置，并监听 `com.apple.Music.playerInfo` 通知 | `Sources/App.swift` |
| 歌词搜索和解析 | LRCLIB 和网易云，按歌名、歌手、时长打分匹配 | `Sources/Lyrics.swift` |
| 悬浮窗和绘制 | 无边框 `NSPanel`，自绘的进度变色标签 | `Sources/App.swift` |
| 设置 | SwiftUI 表单，存在 `UserDefaults` | `Sources/Settings.swift` |

调试歌词搜索可以不启动界面：

```bash
build/FloatingLyrics.app/Contents/MacOS/FloatingLyrics --fetch "Yellow" "Coldplay" 267
```

## 隐私

为了搜索歌词，应用会把当前播放歌曲的歌名、歌手、专辑名和时长发送给 [LRCLIB](https://lrclib.net) 和网易云音乐。除此之外不收集、不上传任何数据。

## 已知限制

- Apple Music 自带的逐字歌词没有公开接口，本项目的歌词全部来自第三方，可能匹配错误或时间轴有偏差
- 网易云使用的是非官方接口，可能随时失效；它的逐字歌词在加密接口里，目前没有接入，所以中文歌的进度变色是估算的
- 没有开机自启
- 歌词只缓存在内存里，重启应用后会重新搜索

## 声明

本项目与 Apple、网易云音乐、LRCLIB 均无关联。歌词版权归各自的权利人所有，本项目不存储、不分发任何歌词内容，仅供个人学习和使用。

## 许可

[MIT](LICENSE)
