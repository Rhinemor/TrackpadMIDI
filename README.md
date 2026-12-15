<p align="center">
  <img src="Source/AppIcon.png" width="116" alt="Trackpad MIDI app icon">
</p>
<h1 align="center">Trackpad MIDI</h1>
<p align="center">
  Play MIDI with a Mac trackpad, Steam Controller haptics, or speakers.<br>
  让触控板和 Steam 手柄随 MIDI 演奏，支持与扬声器同步播放。
</p>
<p align="center">
  <a href="README-zh.md">中文说明</a> ·
  <a href="https://github.com/Rhinemor/TrackpadMIDI/releases/latest">Download / 下载</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

**Apple silicon · macOS 13 or later · Simplified Chinese interface**

<p align="center">
  <img src="docs/player.png" width="480" alt="Trackpad MIDI playing the built-in demo with Steam Controller output, two strength sliders, and a color-coded piano roll">
</p>

## Try it in a minute

1. Download the [DMG](https://github.com/Rhinemor/TrackpadMIDI/releases/download/v1.2-build17/TrackpadMIDI-1.2-build17-arm64.dmg) and drag Trackpad MIDI to Applications, or use the [PKG installer](https://github.com/Rhinemor/TrackpadMIDI/releases/download/v1.2-build17/TrackpadMIDI-1.2-build17-arm64.pkg). You only need one.
2. Open the app and click **载入内置试听** to load the demo, or drop a MIDI file into the window.
3. Pick an output under **输出**. Press **Space** to play or pause. Enable **MIDI 瀑布流** to see instrument lanes and mixer controls.

The app is locally signed and has not been notarized by Apple. The PKG itself is unsigned. macOS may warn or block installation. Release assets include [SHA-256 checksums](https://github.com/Rhinemor/TrackpadMIDI/releases/download/v1.2-build17/SHA256SUMS.txt). You can also build from the published source.

## Choose an output

| Device | Playback |
| --- | --- |
| MacBook Force Touch trackpad or compatible Magic Trackpad | One or three pitches through the haptic actuator. Start at the default 40% strength. |
| Steam Controller (2026) | One, three, or four voices. Mono sends one pitch to all four actuators. Adjust pad and grip strength separately. Tested with the wireless Puck. |
| Speakers or headphones | Multi-instrument MIDI synthesis through the system audio output, including drums. |
| Haptics + speakers | Both follow one playback clock. Mute or solo instruments independently on each output. |

**Try a split arrangement.** Choose **Steam 手柄 + 扬声器**, enable the piano roll, and solo **高音谱** on the controller. Mute **高音谱** on the speakers. The controller now plays the treble part while the speakers handle the accompaniment.

The piano roll shows treble and bass on separate rows with one shared C4 line. Each pitched instrument has octave guides. Zoom time and pitch independently. Haptics prioritize higher MIDI velocity when voices run out. Drums go to the speakers only.

## Hardware and privacy

- The Mac trackpad driver uses the private macOS `MultitouchSupport` framework. Compatibility can change with macOS updates. Haptic playback produces mechanical tones, and loudness varies with pitch.
- Steam Controller mode can require **System Settings → Privacy & Security → Input Monitoring**. The HID code matches Valve devices `28DE:1302` and `28DE:1304` and checks incoming report IDs and sizes to locate an active controller. It does not decode keystrokes or mouse movements. Restart the app if prompted.
- MIDI files are processed locally. The app does not upload songs.

## Build from source

On an Apple silicon Mac with Xcode or Command Line Tools installed, run the following from the repository root.

```sh
bash Source/build.sh
open "Trackpad MIDI.app"
```

The build script creates an isolated local signing keychain in `~/Library/Application Support/TrackpadMIDI/Signing`. It reuses that signing identity for subsequent builds on the same Mac. Keep this directory private. A locally built copy can require its own Input Monitoring approval.

### Checks

```sh
bash Tests/run-steam-levels.sh
bash Tests/verify-signed-update.sh
"Trackpad MIDI.app/Contents/MacOS/TrackpadMIDI" --check-midi Source/Trackpad-Demo.mid
```

The first test uses a mock HID device. The second checks that a rebuilt app satisfies the same signing requirement. The last command parses the bundled demo without starting playback.

## Credits

- [nospeaker](https://github.com/os6/nospeaker) by Cody Collier informed the Force Touch implementation. [MIT notice](Source/LICENSE-nospeaker.txt)
- [SteamHapticsSinger](https://github.com/CrazyCritic89/SteamHapticsSinger) provided the reference for the Steam Controller haptic protocol. [BSD 3-Clause notice](Source/LICENSE-SteamHapticsSinger.txt)

## License

Trackpad MIDI's original code is available under the [MIT License](LICENSE). Keep the copyright and license notices when redistributing it. Third-party components retain the terms linked above.
