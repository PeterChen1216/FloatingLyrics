<div align="center">

# FloatingLyrics

Mac 上 Apple Music 的悬浮歌词

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
![License: MIT](https://img.shields.io/badge/License-MIT-blue)

<img src="docs/hero.png" alt="悬浮歌词效果" width="820">

</div>

Mac 版 Apple Music 一直没有桌面歌词，我就自己写了一个。它是个菜单栏小工具，放歌的时候会自动去找歌词，在屏幕上显示一条歌词，切到别的窗口或者全屏也不会被挡住。

<div align="center">
<img src="docs/demo.gif" alt="歌词随进度变色" width="720">
</div>

## 功能

- 当前这句歌词会跟着播放进度从左到右变色
- 一直显示在最上层，全屏的时候也在
- 锁定之后鼠标能直接穿过歌词，不影响点下面的窗口
- 日文、韩文歌一般能带上中文翻译，没有翻译就显示下一句
- 歌词和歌对不上的话，可以在菜单里把歌词调早或调晚
- 字体、字号、颜色、描边、对齐、宽度都能改

自带六种配色，也可以自己挑颜色：

<div align="center">
<img src="docs/themes.png" alt="六种配色" width="820">
</div>

样式都在这个窗口里调，改了马上能看到效果：

<div align="center">
<img src="docs/settings.png" alt="歌词样式设置窗口" width="340">
</div>

## 和 LyricFever、LyricsX 比

Mac 上做歌词的开源软件，比较有名的是 [LyricFever](https://github.com/aviwadhwa2003/LyricFever) 和 [LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)。先说结论：这两个都比我这个成熟，功能也多得多。如果你只是想找个好用的歌词软件，直接装它们就行。

| | FloatingLyrics | LyricFever | LyricsX |
| --- | --- | --- | --- |
| 播放器 | 只支持 Apple Music | Spotify 和 Apple Music | 支持很多种 |
| 歌词来源 | LRCLIB、网易云 | Spotify、LRCLIB、网易云 | 更多，还能用 Musixmatch |
| 菜单栏歌词 | 没有 | 有 | 有 |
| 全屏歌词 | 没有 | 有 | 没有 |
| 翻译 | 只有歌词源自带的 | 用系统翻译 | 系统翻译，也能接 AI |
| 歌词缓存 | 没有，每次重新搜 | 有 | 可以导入导出歌词文件 |
| 安装 | 有安装包，但没做公证 | 有安装包，也能用 Homebrew | 有安装包，也能用 Homebrew |
| 自动更新 | 没有 | 有 | 有 |
| 系统要求 | macOS 13 | macOS 15 | macOS 12 |
| 数据统计 | 没有 | 用了 Amplitude | 没看到说明 |

上面的信息来自这两个项目 2026 年 11 月的 README，以后可能会变。LyricsX 原作者的[仓库](https://github.com/ddddxxx/LyricsX)从 2022 年起就没再发新版了，表里说的是别人接手维护的版本。

那这个项目还有什么用？我觉得有这么几点：

- 代码很少，一共就几个文件，也没用任何第三方库。想知道它在你电脑上干了什么，翻一遍代码就清楚了。
- 不带统计，不用登录，平时不联网，只有搜歌词的时候才会发请求。
- 好改。想加功能或者换个样子，改完重新编译一下就能用。想自己做一个歌词软件的话，拿它当起点比较省事。
- macOS 13 就能跑，LyricFever 要 15。

缺点也很明显：

- 只能配 Apple Music 用。
- 安装包没做苹果的公证，第一次打开要去系统设置里手动放行。也不支持 Intel 的 Mac。
- 歌词来源只有两个，冷门的歌容易搜不到。
- 中文歌的变色不太准。英文歌大多能拿到每个词的时间，中文歌只知道每句从什么时候开始，中间是按字数估的，碰到拖长音就会对不上。
- 没有菜单栏歌词、开机自启、快捷键这些功能。
- 刚写出来没多久，只在我自己的电脑上用过。

## 安装

需要 Apple 芯片的 Mac，系统 macOS 13 以上，不支持 Intel。

### 直接下载

到 [Releases](https://github.com/PeterChen1216/FloatingLyrics/releases/latest) 页面下载 zip，解压后把 `FloatingLyrics.app` 拖进“应用程序”文件夹。

这个安装包没有做苹果的公证，第一次双击打开会被系统拦下来，说无法验证开发者。这时候打开 系统设置 › 隐私与安全性，往下翻，能看到一行关于 FloatingLyrics 的提示，点旁边的“仍要打开”就行，只需要这么做一次。

嫌麻烦的话，也可以在终端里运行这一行，效果一样：

```bash
xattr -dr com.apple.quarantine /Applications/FloatingLyrics.app
```

### 自己编译

不放心下载的安装包，可以自己编译。没装过 Xcode 的话，先装一下苹果的命令行工具：

```bash
xcode-select --install
```

然后把代码下载下来编译：

```bash
git clone https://github.com/PeterChen1216/FloatingLyrics.git
```

```bash
cd FloatingLyrics && ./build.sh
```

编译完打开：

```bash
open build/FloatingLyrics.app
```

### 第一次打开

系统会问要不要允许它控制“音乐”，要点允许，不然它不知道现在在放哪首歌。之后在 Apple Music 里放歌，歌词就会出现在屏幕下方。

## 用法

歌词条可以直接用鼠标拖到想放的位置。其他操作都在菜单栏的气泡图标里：

| 菜单项 | 作用 |
| --- | --- |
| 显示歌词 | 显示或者隐藏歌词 |
| 锁定（鼠标穿透） | 固定位置，去掉背景，鼠标可以穿过去 |
| 歌词提前 / 延后 0.5 秒 | 歌词和歌对不上的时候用 |
| 歌词样式… | 改字体、颜色这些 |
| 重新搜索歌词 | 歌词不对或者没搜到的时候再试一次 |

## 几点说明

歌词不是从 Apple Music 拿的，它不开放歌词接口。歌词来自 [LRCLIB](https://lrclib.net) 和网易云音乐，中日韩的歌先搜网易云，其他的先搜 LRCLIB。其中网易云用的不是官方接口，哪天失效了也不奇怪。

搜歌词的时候，歌名、歌手、专辑名和时长会发给这两个网站。除此之外不会上传别的东西。

应用没有苹果的开发者签名，所以每次换新版本或者重新编译之后，系统都会再问一遍控制“音乐”的权限。

这页的图是用程序里画歌词的那段代码生成的（`FloatingLyrics --snapshot docs`），不是截屏。图里的歌词是我随手编的，不是哪首歌。

这个项目和 Apple、网易云音乐、LRCLIB、LyricFever、LyricsX 都没有关系。歌词的版权属于各自的权利人，程序不保存也不分发歌词。

## 许可

[MIT](LICENSE)
