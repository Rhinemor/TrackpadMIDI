# Trackpad MIDI

[English](README.md) · [下载最新版](https://github.com/Rhinemor/TrackpadMIDI/releases/latest) · [校验文件](https://github.com/Rhinemor/TrackpadMIDI/releases/download/v1.2-build17/SHA256SUMS.txt)

**适用于 Apple 芯片 Mac，macOS 13 及以上。** 下载 DMG 后把应用拖进「应用程序」，或下载 PKG 按安装向导操作。两者任选其一。应用使用本地签名，未经 Apple 公证，PKG 安装包本身未签名，macOS 可能会提示或阻止安装。

<p align="center">
  <img src="docs/player.png" width="460" alt="手柄双力度滑条、钢琴高低音谱和分乐器 MIDI 瀑布流">
</p>

## 开始播放

双击打开 `Trackpad MIDI.app`，选择「打开 MIDI…」或把 `.mid` / `.midi` 文件拖进窗口，然后点击「播放」。没有文件时可点击「载入内置试听」，试听曲包含钢琴、弦乐、贝斯和鼓。空格键播放或暂停，「停止」回到开头。点击或拖动进度条可以跳到指定位置，暂停时跳转会保持暂停。默认输出到 MacBook 内建触控板，默认强度为 40%。播放中也可以切换输出。触控板声部可在暂停后切换。

要通过普通音频设备播放，在「输出」中选择「系统扬声器 / 耳机」。应用会按 MIDI 文件中的通道和乐器设置合成各个声部，包括和弦与 GM 鼓组。声音跟随 macOS 当前的音频输出，音量用系统音量键调节。应用内的「强度」只控制触控板振动。

若要两路同时发声，选择「内建触控板 + 扬声器」或「外接触控板 + 扬声器」。触控板跟随扬声器的播放进度，暂停、跳转和停止同时应用到两路。如果触控板无法工作，应用会显示原因，扬声器继续播放。

在「输出」中选择「Steam Controller」或「Steam 手柄 + 扬声器」可使用 Steam Controller（2026）。如果 macOS 提示需要输入监控，请只给你要使用的 Trackpad MIDI 应用授权，完全退出后重新打开。手柄需已开机并与 Puck 配对。

- 「触控板力度」控制手柄正面的左右触控板，「握把力度」控制左右握把。每次启动时两项均为 40%，播放中可独立调整。调到 0% 会停止对应的两个马达，其他输出保持原设置。切换输出、切换曲目时保留本次设置。
- 「单音」让四个马达演奏同一音符，两组仍各自使用自己的力度。三音与四音和弦按 MIDI 力度优先分配声部，手柄不会按 C4 划分音区。前两个声部使用握把，后续声部使用手柄触控板。力度由实际发声的马达组决定。
- 手柄 + 扬声器模式下，瀑布流的「手柄」和「扬声器」分别控制声部静音与独奏。两条力度滑块不会改变扬声器音量或 Mac 触控板的强度。

## 瀑布流与混音

勾选曲名旁的「MIDI 瀑布流」，即可查看随播放进度移动的音符。不同乐器和鼓组用颜色区分。所有有音高的乐器都显示各八度的 C 音基准线。钢琴分成高音谱和低音谱两行，中间共用一条 C4 基准线，中央 C（MIDI 60）的音符沿这条线显示。每行的音符位置表示音高，长度表示时值。暂停会停住画面，拖动进度条可以预览其他段落。

瀑布流上方的「时间缩放」调整横向可见时长，「音高缩放」调整各行高度和音符的纵向间距。两项可独立调整，回到 100% 可恢复原比例。

每行的「静音」会关闭该声部，「独奏」会只播放该声部。钢琴高音谱与低音谱可以分别控制，中央 C（C4）归高音谱。再次点击「独奏」会回到之前的静音组合。播放中也可调整，扬声器和触控板会从当前进度应用新设置。

组合输出时，每个声部各有「触控板」和「扬声器」两组控件。两路的静音和独奏独立设置。鼓组由扬声器播放，因此只提供扬声器控件。

使用触控板输出需要带 Force Touch 的 MacBook，或连接支持 Force Touch 的 Magic Trackpad。MIDI 文件在本机处理。

## 手柄输入监控与升级

从 Build 17 起使用独立的本地签名身份 `io.trackpadmidi.player.mac`。首次切换到 Steam 输出时，如果出现提示，点击「请求授权…」并在 macOS 中允许当前版本。系统如要求退出重开，请按提示操作。在「系统设置 → 隐私与安全性 → 输入监控」中看到同名旧条目时，可以使用应用内「在 Finder 中显示」定位当前版本，再将这份应用加入设置。旧版的授权与新版分开，不需要移除旧版授权。应用在手柄端只检查 Valve 的 0x1302 / 0x1304 设备，仅以指定报告判断接收器哪个通道有连接，不解析键鼠内容。通过无线 Puck 测试了 2026 款 Steam Controller，有线连接尚未实测。

## 触控板怎么发声

`nospeaker` 在用户态加载 macOS 的私有框架 `MultitouchSupport`。它先用 `MTDeviceCreateList` 枚举设备，按设备 ID 用 `MTActuatorCreateFromDeviceID` 获取执行器，再调用 `MTActuatorOpen` 打开马达。它把频率、相对振幅和持续时间写成波形描述，用 `MTActuationCreateFromDictionary` 生成振动指令，再用 `MTActuationActuate` 提交。马达带动触控板玻璃振动，玻璃发出的声音可以直接听到。这个流程复用系统现有触控板驱动，无需安装内核扩展或调整系统音频设备。

原项目为了让触控板说话，从系统语音中提取共振峰，再让马达模拟这些频率。MIDI 已经提供音高和时值，因此这里用 AudioToolbox 读取音符与速度变化，把音符转成频率，再由同一组私有接口提交正弦振动。MIDI 第 69 号音对应 440 Hz。超出约 98–3951 Hz 的音会移入该范围内的同名八度。强度随 MIDI 力度变化，同时出现多个音时保留力度最高的三个，并归一化相对振幅。可手动切到单音，避免和弦分摊强度。长音按最多约 80 毫秒的片段续播，方便停止和调整强度。

触控板的机械共振会改变不同音高的实际响度。输出为蜂鸣式音色，适合旋律和简单和弦。触控板模式跳过 GM 鼓组通道（第 10 通道），只转换音符与速度变化，音色、踏板和弯音等 MIDI 消息不会被转换。使用的触控板接口由 Apple 私有维护，系统更新可能影响兼容性。

## 源码与构建

在仓库根目录执行以下命令。

```sh
bash Source/build.sh
open "Trackpad MIDI.app"
```

`Source/build.sh` 使用本机 Xcode 或 Command Line Tools 编译。首次构建时，`Source/sign-local.sh` 会在本机用户专用的 `~/Library/Application Support/TrackpadMIDI/Signing` 建立签名钥匙串。后续构建重复使用同一份身份，不会更改系统证书信任或添加全局钥匙串。不要删除或共享此目录，也不要把它放进安装包。换机器或更换签名身份可能需要重新授权。构建结果与源码目录并列。可通过应用内置的诊断命令检查 MIDI 是否能解析，以及内建触控板是否接受三条简短的测试音指令。

```sh
"Trackpad MIDI.app/Contents/MacOS/TrackpadMIDI" --check-midi Source/Trackpad-Demo.mid
"Trackpad MIDI.app/Contents/MacOS/TrackpadMIDI" --haptic-test
```

## 致谢

Steam 手柄震动协议参考 [SteamHapticsSinger](https://github.com/CrazyCritic89/SteamHapticsSinger)，详见 [BSD 3-Clause 许可声明](Source/LICENSE-SteamHapticsSinger.txt)。

触控板接口的实现参考 [Cody Collier 的 nospeaker](https://github.com/os6/nospeaker/blob/main/nospeaker.swift)。其 MIT 许可随源码和应用附带。MIDI 时间换算使用 [Apple AudioToolbox 的速度轨](https://developer.apple.com/documentation/audiotoolbox/musicsequencegetsecondsforbeats(_:_:_:))。

## 许可证

Trackpad MIDI 的自有代码采用 [MIT 许可证](LICENSE)，可在保留版权与许可声明的前提下修改和再发布。第三方部分沿用上方列出的原始许可。
