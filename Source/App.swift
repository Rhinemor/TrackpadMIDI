import SwiftUI
import UniformTypeIdentifiers
import Darwin

@main
struct TrackpadMIDIApp: App {
    @StateObject private var player = Player()

    init() {
        let arguments = CommandLine.arguments
        // Carry over only the three UI preferences from the ad hoc builds.
        let prefs = UserDefaults.standard
        if !prefs.bool(forKey: "importedWaterfallPreferences"),
           let old = prefs.persistentDomain(forName: "io.trackpadmidi.player") {
            for key in ["showsMIDIWaterfall", "midiWaterfallTimeZoomPercent", "midiWaterfallPitchZoomPercent"]
                where prefs.object(forKey: key) == nil {
                if let value = old[key] as? NSNumber { prefs.set(value, forKey: key) }
            }
            prefs.set(true, forKey: "importedWaterfallPreferences")
        }
        if arguments.count == 3, arguments[1] == "--check-midi" {
            do {
                let song = try MIDISong(url: URL(fileURLWithPath: arguments[2]))
                print("\(song.noteCount) notes, \(song.duration) s, \(song.frames.count) frames, peak polyphony \(song.frames.map { $0.tones.count }.max() ?? 0)")
                exit(0)
            } catch {
                fputs(error.localizedDescription + "\n", stderr)
                exit(1)
            }
        }
        if arguments.count == 2, arguments[1] == "--steam-test" {
            do {
                let controller = try SteamController()
                let tones = [48,55,60,64].map { Tone(note: UInt8($0), velocity: 100) }
                try controller.sound(tones[...], length: 0.12, levels: HapticLevels())
                Thread.sleep(forTimeInterval: 0.12)
                try controller.sound([], length: 0, levels: HapticLevels())
                print("Steam Controller: four channels started and stopped")
            } catch { print(error.localizedDescription); exit(1) }
            exit(0)
        }
        if arguments.count == 2, arguments[1] == "--haptic-test" {
            do {
                let trackpad = try Trackpad(external: false)
                for note: UInt8 in [76, 79, 84] {
                    let tones = [Tone(note: note, velocity: 100)]
                    try trackpad.sound(tones[...], length: 0.08, strength: 0.4)
                    usleep(160_000)
                }
                print("Built-in trackpad accepted three tone commands.")
                exit(0)
            } catch {
                fputs(error.localizedDescription + "\n", stderr)
                exit(1)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            PlayerView(player: player)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开 MIDI…") { chooseMIDI(for: player) }.keyboardShortcut("o")
            }
        }
    }
}

private func chooseMIDI(for player: Player) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.midi]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url { player.load(url) }
}

private struct PlayerView: View {
    @ObservedObject var player: Player
    @AppStorage("showsMIDIWaterfall") private var showsWaterfall = false
    @AppStorage("midiWaterfallTimeZoomPercent") private var timeZoomPercent = 100
    @AppStorage("midiWaterfallPitchZoomPercent") private var pitchZoomPercent = 100
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let background = Color(red: 0.07, green: 0.09, blue: 0.11)
    private let panel = Color(red: 0.11, green: 0.14, blue: 0.17)
    private let accent = Color(red: 0.51, green: 0.94, blue: 0.81)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: player.output.usesSteam ? "gamecontroller" : player.output.usesTrackpad ? "trackpad" : "speaker.wave.2")
                    .font(.system(size: 27)).foregroundStyle(accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Trackpad MIDI").font(.system(size: 22, weight: .semibold))
                    Text("触控板、Steam 手柄与扬声器").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("打开 MIDI…") { chooseMIDI(for: player) }
            }

            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 12) {
                    Text(player.loading ? "正在读取 MIDI…" : (player.song?.title ?? "拖入 MIDI 文件"))
                        .font(.system(size: 19, weight: .medium)).lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Toggle("MIDI 瀑布流", isOn: $showsWaterfall)
                        .toggleStyle(.checkbox)
                        .fixedSize()
                        .accessibilityIdentifier("midi-waterfall-toggle")
                }
                if let song = player.song {
                    Slider(value: Binding(get: { player.displayedPosition }, set: player.changeProgress),
                           in: 0...song.duration, onEditingChanged: player.editProgress)
                    .disabled(player.loading)
                    .accessibilityLabel("播放进度")
                    .accessibilityValue(time(player.displayedPosition))
                    HStack {
                        Text(time(player.displayedPosition))
                        Spacer()
                        Text(time(song.duration))
                    }
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                } else {
                    Button("载入内置试听") {
                        if let url = Bundle.main.url(forResource: "Trackpad-Demo", withExtension: "mid") {
                            player.load(url)
                        }
                    }
                    .buttonStyle(.link)
                }
            }
            .padding(17)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .background(panel, in: RoundedRectangle(cornerRadius: 13))

            HStack(spacing: 12) {
                Button {
                    player.toggle()
                } label: {
                    Label(player.playing ? "暂停" : "播放",
                          systemImage: player.playing ? "pause.fill" : "play.fill")
                        .padding(.horizontal, 7)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])
                .disabled(player.song == nil || player.loading)

                Button { player.stop() } label: {
                    Label("停止", systemImage: "stop.fill")
                }
                .disabled(player.song == nil)
                Spacer()
                if player.output.usesSteam {
                    VStack(alignment: .trailing, spacing: 6) {
                        steamSlider("触控板力度", value: $player.levels.steamPads, id: "steam-pads")
                        steamSlider("握把力度", value: $player.levels.steamGrips, id: "steam-grips")
                    }
                    .controlSize(.regular)
                } else if player.output.usesTrackpad {
                    Text("强度").foregroundStyle(.secondary)
                    Slider(value: $player.levels.macTrackpad, in: 0...1)
                        .frame(width: 94)
                        .accessibilityLabel("震动强度")
                    Text(player.levels.macTrackpad.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(.caption, design: .monospaced))
                        .frame(width: 35, alignment: .trailing)
                } else {
                    Text("音量由系统控制").font(.callout).foregroundStyle(.secondary)
                }
            }
            .controlSize(.large)

            HStack(spacing: 15) {
                Picker("输出", selection: $player.output) {
                    Text("内建触控板").tag(PlaybackOutput.builtInTrackpad)
                    Text("外接 Magic Trackpad").tag(PlaybackOutput.externalTrackpad)
                    Text("Steam Controller").tag(PlaybackOutput.steam)
                    Text("Steam 手柄 + 扬声器").tag(PlaybackOutput.steamAndSpeaker)
                    Text("系统扬声器 / 耳机").tag(PlaybackOutput.speaker)
                    Text("内建触控板 + 扬声器").tag(PlaybackOutput.builtInTrackpadAndSpeaker)
                    Text("外接触控板 + 扬声器").tag(PlaybackOutput.externalTrackpadAndSpeaker)
                }
                if player.output.usesTrackpad {
                    Picker("声部", selection: $player.voices) {
                        Text("单音").tag(1).help(player.output.usesSteam ? "四个震动马达同时演奏同一个音符" : "演奏一个音符")
                        Text("三音和弦").tag(3)
                        if player.output.usesSteam { Text("四音和弦").tag(4) }
                    }
                    .disabled(player.playing)
                }
            }

            if player.output.usesSteam && player.needsSteamAccess {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Steam 手柄需要输入监控权限", systemImage: "hand.raised")
                        .foregroundStyle(.orange)
                    Text("用于识别已连接的手柄。请允许当前版本访问，按系统提示重新打开应用。")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("请求授权…") { requestSteamAccess() }
                            .accessibilityIdentifier("steam-request-access")
                        Button("输入监控设置…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        Button("在 Finder 中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                    }
                    .controlSize(.small)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(panel, in: RoundedRectangle(cornerRadius: 10))
            }
            if let error = player.error, !(player.needsSteamAccess && error.contains("输入监控")) {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.orange)
            }

            if showsWaterfall, let song = player.song, !player.loading {
                VStack(alignment: .leading, spacing: 8) {
                    waterfallZoomControls
                    TimelineView(.animation(minimumInterval: 1.0 / 30,
                                            paused: !player.playing || player.isScrubbing || reduceMotion)) { _ in
                        WaterfallView(lanes: song.lanes,
                                      position: reduceMotion ? player.displayedPosition : player.waterfallPosition,
                                      timeZoom: Double(timeZoomPercent) / 100,
                                      pitchZoom: Double(pitchZoomPercent) / 100,
                                      mix: player.outputMix, routes: player.output.mixRoutes, steam: player.output.usesSteam,
                                      onMute: player.toggleMute, onSolo: player.toggleSolo)
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(background)
        .preferredColorScheme(.dark)
        .tint(accent)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, ["mid", "midi", "smf"].contains(url.pathExtension.lowercased()) else { return false }
            player.load(url)
            return true
        }
        .onAppear {
            if CommandLine.arguments.contains("--setup-steam") && !player.steamSetupStarted {
                player.steamSetupStarted = true
                player.output = .steam
                if let demo = Bundle.main.url(forResource: "Trackpad-Demo", withExtension: "mid") {
                    player.load(demo)
                }
                DispatchQueue.main.async { requestSteamAccess() }
            }
        }
        .onChange(of: player.output) { _ in refreshSteamAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSteamAccess()
        }
        .onOpenURL { player.load($0) }
        .onDisappear { player.stop() }
    }

    private func refreshSteamAccess() {
        player.needsSteamAccess = player.output.usesSteam && !CGPreflightListenEventAccess()
        if player.output.usesSteam && !player.needsSteamAccess {
            player.clearSteamPermissionNotice()
        }
    }

    private func requestSteamAccess() {
        if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
        refreshSteamAccess()
    }

    private func steamSlider(_ title: String, value: Binding<Double>, id: String) -> some View {
        let percent = value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))
        return HStack(spacing: 8) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.82))
                .fixedSize()
                .accessibilityHidden(true)
            // Round to whole percentages without drawing 101 tick marks.
            Slider(value: Binding(get: { value.wrappedValue }, set: {
                value.wrappedValue = ($0 * 100).rounded() / 100
            }), in: 0...1)
                .frame(width: 116)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
                .help("\(title)调到 0% 可关闭这组马达")
            Text(percent)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 36, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private var waterfallZoomControls: some View {
        HStack(spacing: 16) {
            Spacer(minLength: 0)
            Picker("时间缩放", selection: $timeZoomPercent) {
                ForEach([25, 50, 75, 100, 150, 200, 300, 400], id: \.self) { percent in
                    Text("\(percent)%").tag(percent)
                }
            }
            .fixedSize()
            .accessibilityIdentifier("waterfall-time-zoom")

            Picker("音高缩放", selection: $pitchZoomPercent) {
                ForEach([75, 100, 125, 150, 200], id: \.self) { percent in
                    Text("\(percent)%").tag(percent)
                }
            }
            .fixedSize()
            .accessibilityIdentifier("waterfall-pitch-zoom")
        }
        .pickerStyle(.menu)
        .controlSize(.small)
    }

    private func time(_ seconds: Double) -> String {
        let whole = Int(min(seconds, 3_600_000))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
