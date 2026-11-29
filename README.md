<div align="center">

<img src="docs/icon.png" alt="FloatingLyrics 图标" width="128">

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

- 当前这句歌词会跟着播放进度从左到右变色，大部分中文歌能精确到每个字
- 一直显示在最上层，全屏的时候也在
- 锁定之后鼠标能直接穿过歌词，不影响点下面的窗口；解锁后可以拖动位置、拉两端改长度
- 日文、韩文歌一般能带上中文翻译，没有翻译就显示下一句
- 也可以把当前这句显示在菜单栏上，和悬浮歌词各开各的
- 歌词条上可以直接切歌和暂停，不用切回“音乐”
- 歌词和歌对不上的话，可以在菜单里用滑块把歌词调早或调晚，0.05 秒一格；调过的歌会记住，下次自动套用
- 字体、字号、颜色、描边、对齐、长度都能改
- 有全局快捷键：显示/隐藏、锁定/解锁、歌词提前/延后，可以自己改
- 锁定时遇到间奏或者没搜到歌词，歌词条会自己淡出
- 接了多个显示器的话，可以让歌词条跟着鼠标所在的那块屏幕走
- 可以设成开机自动启动，也可以设成跟着“音乐”一起打开、一起退出

自带六种配色，也可以自己挑颜色：

<div align="center">
<img src="docs/themes.png" alt="六种配色" width="820">
</div>

设置分三页，常用的几项在第一页，字体、自定义颜色这些细的放在“更多”里，快捷键单独一页，改了马上能看到效果：

<div align="center">
<img src="docs/settings.png" alt="设置窗口：常用" width="320" valign="top">
<img src="docs/settings-more.png" alt="设置窗口：更多" width="320" valign="top">
</div>

快捷键默认是这四组，都要同时按 ⌃⌥⌘，一般不会和别的软件撞。程序启动时会检查有没有和系统自己的快捷键重复，或者已经被别的程序占用，有的话会在这一页标出来：

<div align="center">
<img src="docs/settings-shortcuts.png" alt="设置窗口：快捷键" width="320">
</div>

## 和 LyricFever、LyricsX 比

Mac 上做歌词的开源软件，比较有名的是 [LyricFever](https://github.com/aviwadhwa2003/LyricFever) 和 [LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)。先说结论：这两个都比我这个成熟，功能也多得多。如果你只是想找个好用的歌词软件，直接装它们就行。

| | FloatingLyrics | LyricFever | LyricsX |
| --- | --- | --- | --- |
| 播放器 | 只支持 Apple Music | Spotify 和 Apple Music | 支持很多种 |
| 歌词来源 | LRCLIB、酷狗、网易云 | Spotify、LRCLIB、网易云 | 更多，还能用 Musixmatch |
| 菜单栏歌词 | 有 | 有 | 有 |
| 全屏歌词 | 没有 | 有 | 没有 |
| 翻译 | 只有歌词源自带的 | 用系统翻译 | 系统翻译，也能接 AI |
| 歌词缓存 | 没有，每次重新搜 | 有 | 可以导入导出歌词文件 |
| 安装 | 有安装包，不支持 Homebrew | 有安装包，也能用 Homebrew | 有安装包，也能用 Homebrew |
| 自动更新 | 只提醒，不自动装 | 有 | 有 |
| 系统要求 | macOS 13 | macOS 15 | macOS 12 |
| 数据统计 | 没有 | 用了 Amplitude | 没看到说明 |

上面的信息来自这两个项目 2026 年 11 月的 README，以后可能会变。LyricsX 原作者的[仓库](https://github.com/ddddxxx/LyricsX)从 2022 年起就没再发新版了，表里说的是别人接手维护的版本。

那这个项目还有什么用？我觉得有这么几点：

- 代码很少，一共就几个文件，也没用任何第三方库。想知道它在你电脑上干了什么，翻一遍代码就清楚了。
- 不带统计，不用登录。联网只有两种情况：搜歌词，以及每天问一次 GitHub 有没有新版本（可以在设置里关掉）。
- 好改。想加功能或者换个样子，改完重新编译一下就能用。想自己做一个歌词软件的话，拿它当起点比较省事。
- macOS 13 就能跑，LyricFever 要 15。

缺点也很明显：

- 只能配 Apple Music 用。
- 不支持 Intel 的 Mac，也不能用 Homebrew 装。有新版本时菜单里会提醒，但还是要自己去下载。
- 歌词来源只有三个，冷门的歌容易搜不到。
- 变色不是每首歌都准。大部分歌能拿到每个字的真实时间，拿不到的只知道每句从什么时候开始，中间是按字数估的。另外歌词是自动匹配的，偶尔会配到别的版本，这时候可以在菜单里手动换一个来源。
- 没有全屏歌词，歌词也不缓存。
- 刚写出来没多久，只在我自己的电脑上用过。

## 安装

需要 Apple 芯片的 Mac，系统 macOS 13 以上，不支持 Intel。

### 直接下载

到 [Releases](https://github.com/PeterChen1216/FloatingLyrics/releases/latest) 页面下载 zip，解压后把 `FloatingLyrics.app` 拖进“应用程序”文件夹，双击打开就行。安装包有开发者签名，也通过了苹果的公证。

每个版本的发布页里还有一个同名的 `.sha256` 文件，是安装包的 SHA-256 校验值。想确认下载的文件没被改过，把两个文件放在同一个文件夹里，在那个文件夹里运行（文件名换成你下载的版本）：

```bash
shasum -a 256 -c FloatingLyrics-0.3.4.zip.sha256
```

显示 `OK` 就是一致的。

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

把鼠标移到歌词条上，右上角会出现一把锁。解锁的时候可以把歌词条拖到想放的位置，拖两端的小白条可以改长度，锁旁边的叉是把悬浮歌词关掉。锁上之后鼠标点的是后面的窗口，移到歌词上锁会再出现，点一下就解开。左上角还有上一首、播放/暂停、下一首三个按钮，锁没锁都能点。鼠标移开后这些按钮都会藏起来，不挡歌词。

<div align="center">
<img src="docs/lock.png" alt="解锁和锁定两种状态" width="820">
</div>

其他操作都在菜单栏的气泡图标里：

| 菜单项 | 作用 |
| --- | --- |
| 悬浮歌词 | 显示或者隐藏屏幕上的歌词条 |
| 菜单栏歌词 | 在菜单栏图标旁边显示当前这句 |
| 锁定 | 和歌词条上那把锁一样 |
| 歌词时间 | 歌词和歌对不上的时候用滑块调早或调晚，只对当前这首歌生效，会记住 |
| 歌词来源 | 自动选的不对时手动换一个（也会记住），或者重新搜一次 |
| 设置… | 改配色、字号、字体这些，开机自启、跟着“音乐”打开也在这里 |

## 几点说明

歌词不是从 Apple Music 拿的，它不开放歌词接口。歌词来自 [LRCLIB](https://lrclib.net)、酷狗音乐和网易云音乐。中日韩的歌主要用酷狗，它有每个字的时间，翻译用网易云的；其他的歌先搜 LRCLIB。酷狗和网易云用的都不是官方接口，哪天失效了也不奇怪。

酷狗的歌词是用户上传的，同一首歌常有好几份，有的时间整体偏了十几秒。所以每份酷狗歌词在用之前都要和网易云或 LRCLIB 的时间核对：对得上才用；整体差一个固定值的，挪过去再用；都不行就改用另一家的。没有东西可以核对时，菜单的“歌词来源”里会写明。

你给某首歌调过的歌词时间和手动选的来源，存在 `~/Library/Application Support/FloatingLyrics/songs.json` 里，是个普通的文本文件，可以直接打开看、改或者删掉。

搜歌词的时候，歌名、歌手、专辑名和时长会发给这几个网站。检查新版本只是读一下 GitHub 上最新的版本号，不带任何你的信息。除此之外不会上传别的东西。

打开“‘音乐’打开时跟着打开”之后，系统会在登录时启动一个很小的后台进程（十兆内存左右），它只做一件事：等“音乐”打开，然后把 FloatingLyrics 叫起来。系统会提示添加了一个后台项目，在 系统设置 › 通用 › 登录项 里能看到，也能关掉。不开这个选项就没有这个进程。它和“开机自动启动”只能开一个，开了一个另一个会自动关掉。

如果是自己编译的，没有开发者签名，每次重新编译之后系统都会再问一遍控制“音乐”的权限。下载的安装包没有这个问题。

这页的图是用程序里画歌词的那段代码生成的（`FloatingLyrics --snapshot docs`），不是截屏，图标也是（`FloatingLyrics --icon <目录>`）。图里的歌词是我随手编的，不是哪首歌。

这个项目和 Apple、网易云音乐、酷狗音乐、LRCLIB、LyricFever、LyricsX 都没有关系。歌词的版权属于各自的权利人，程序不保存也不分发歌词。

## 许可

[MIT](LICENSE)
