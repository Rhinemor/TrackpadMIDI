import Foundation
import Combine
import AVFAudio

enum MixRoute: String, Hashable {
    case trackpad, speaker

    var title: String { self == .trackpad ? "触控板" : "扬声器" }
}

struct OutputMix {
    var trackpad = InstrumentMix()
    var speaker = InstrumentMix()

    subscript(route: MixRoute) -> InstrumentMix {
        get { route == .trackpad ? trackpad : speaker }
        set {
            switch route {
            case .trackpad: trackpad = newValue
            case .speaker: speaker = newValue
            }
        }
    }
}

enum PlaybackOutput: Hashable {
    case steam, steamAndSpeaker
    var usesSteam: Bool { self == .steam || self == .steamAndSpeaker }
    case builtInTrackpad, externalTrackpad, speaker
    case builtInTrackpadAndSpeaker, externalTrackpadAndSpeaker

    var usesSpeaker: Bool {
        self == .steamAndSpeaker || self == .speaker || self == .builtInTrackpadAndSpeaker || self == .externalTrackpadAndSpeaker
    }

    var usesTrackpad: Bool { self != .speaker }

    var mixRoutes: [MixRoute] {
        if usesTrackpad && usesSpeaker { return [.trackpad, .speaker] }
        return usesTrackpad ? [.trackpad] : [.speaker]
    }
}

final class Playback {
    private let queue = DispatchQueue(label: "TrackpadMIDI.playback", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var trackpad: HapticOutput?
    private var speaker: AVMIDIPlayer?
    private var levels = HapticLevels()
    private var trackpadNotice: String?
    private var speakerNotice: String?
    private var updateRouteMix: ((MixRoute, InstrumentMix) -> Void)?
    private var trackpadEpoch: TimeInterval?
    private var startPosition = 0.0
    private var duration = 0.0

    func setLevels(_ value: HapticLevels) {
        queue.async { self.levels = value }
    }

    func stop(at position: Double = 0) {
        queue.async { self.reset(at: position) }
    }

    func changeMix(_ mix: InstrumentMix, route: MixRoute) {
        queue.async { self.updateRouteMix?(route, mix) }
    }

    private var outputNotice: String? {
        speakerNotice ?? trackpadNotice.map {
            $0 + (speaker == nil ? "触觉输出已停用。" : "当前仅通过扬声器播放。")
        }
    }

    func pause(update: @escaping (Double) -> Void) {
        queue.async {
            let position = self.currentPosition
            self.reset(at: position)
            DispatchQueue.main.async { update(position) }
        }
    }

    private var currentPosition: Double {
        if let speaker {
            return min(duration, max(startPosition, speaker.currentPosition))
        }
        if let trackpadEpoch {
            return min(duration, max(startPosition, ProcessInfo.processInfo.systemUptime - trackpadEpoch))
        }
        return startPosition
    }

    private func reset(at position: Double) {
        timer?.cancel()
        timer = nil
        trackpad = nil
        trackpadEpoch = nil
        trackpadNotice = nil
        speakerNotice = nil
        updateRouteMix = nil
        speaker?.stop()
        speaker = nil
        startPosition = position
    }

    // A nil offset continues from the transport clock, including a just-queued pause.
    func start(song: MIDISong, offset: Double?, output: PlaybackOutput, voices: Int, mix: OutputMix,
               update: @escaping (Double, Bool, String?) -> Void) {
        let report: (Double, Bool, String?) -> Void = { position, done, issue in
            DispatchQueue.main.async { update(position, done, issue) }
        }
        queue.async { [self] in
            let initialPosition = min(song.duration, max(0, offset ?? currentPosition))
            reset(at: initialPosition)
            duration = song.duration
            guard initialPosition < song.duration else {
                report(song.duration, true, nil)
                return
            }
            let finishSpeaker: (String?) -> Void = { report(song.duration, true, $0) }
            var frames = output.usesTrackpad ? song.trackpadFrames(for: mix.trackpad) : []
            do {
                let data = output.usesSpeaker ? try song.speakerMIDI(for: mix.speaker) : nil
                if output.usesTrackpad && (!frames.isEmpty || mix.trackpad.isDefault) {
                    try openTrackpad(for: song, output: output, voices: voices)
                }
                try replaceSpeaker(data: data, completion: finishSpeaker)
            } catch {
                reset(at: initialPosition)
                report(initialPosition, true, error.localizedDescription)
                return
            }

            var index = MIDISong.frameIndex(in: frames, at: initialPosition)
            var submittedUntil = initialPosition
            var lastUpdate = initialPosition - 1
            let timer = DispatchSource.makeTimerSource(queue: queue)
            self.timer = timer
            let interval = trackpad == nil ? 60 : 3
            timer.schedule(deadline: .now(), repeating: .milliseconds(interval), leeway: .milliseconds(1))
            updateRouteMix = { [weak self] route, newMix in
                guard let self else { return }
                switch route {
                case .speaker:
                    do {
                        try self.replaceSpeaker(data: song.speakerMIDI(for: newMix), completion: finishSpeaker)
                        self.speakerNotice = nil
                    } catch {
                        self.speakerNotice = "扬声器仍使用之前的设置。\(error.localizedDescription)"
                    }
                case .trackpad:
                    let newFrames = song.trackpadFrames(for: newMix)
                    let existingTrackpad = self.trackpad != nil
                    self.trackpadNotice = nil
                    do {
                        if newFrames.isEmpty {
                            self.trackpad = nil
                        } else if !existingTrackpad {
                            try self.openTrackpad(for: song, output: output, voices: voices)
                        }
                    } catch {
                        self.dropTrackpad(reason: error.localizedDescription)
                    }
                    let position = self.currentPosition
                    frames = newFrames
                    index = MIDISong.frameIndex(in: frames, at: position)
                    submittedUntil = existingTrackpad ? min(max(submittedUntil, position), position + 0.08) : position
                    self.timer?.schedule(deadline: .now(), repeating: .milliseconds(self.trackpad == nil ? 60 : 3))
                }
                report(self.currentPosition, false, self.outputNotice)
            }
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                let position = self.currentPosition
                if self.speaker == nil && position >= song.duration {
                    let notice = self.outputNotice
                    self.reset(at: song.duration)
                    report(song.duration, true, notice)
                    return
                }
                if position - lastUpdate >= 0.055 {
                    lastUpdate = position
                    report(position, false, self.outputNotice)
                }

                guard let trackpad = self.trackpad, position >= submittedUntil else { return }
                while index < frames.count, position >= frames[index].end { index += 1 }
                guard index < frames.count else { self.trackpad = nil; return }
                let frame = frames[index]
                let length = min(frame.end - position, 0.08)
                guard length >= 0.001 else { return }
                submittedUntil = frame.tones.isEmpty ? frame.end : position + length
                do {
                    try trackpad.sound(frame.tones.prefix(voices), length: length, levels: self.levels)
                } catch {
                    if output.usesSpeaker {
                        self.dropTrackpad(reason: error.localizedDescription)
                        self.timer?.schedule(deadline: .now(), repeating: .milliseconds(60))
                        report(position, false, self.outputNotice)
                    } else {
                        self.reset(at: position)
                        report(position, true, error.localizedDescription)
                    }
                }
            }
            timer.resume()
        }
    }

    private func openTrackpad(for song: MIDISong, output: PlaybackOutput, voices: Int) throws {
        guard song.noteCount > 0 else {
            let reason = "这首 MIDI 没有可供触觉设备播放的旋律音符。"
            guard output.usesSpeaker else { throw PlayerError.message(reason + "请切换到扬声器。") }
            dropTrackpad(reason: reason)
            return
        }
        do {
            if output.usesSteam { trackpad = try SteamController(mono: voices == 1); return }
            trackpad = try Trackpad(external: output == .externalTrackpad || output == .externalTrackpadAndSpeaker)
        } catch {
            guard output.usesSpeaker else { throw error }
            dropTrackpad(reason: error.localizedDescription)
        }
    }

    private func dropTrackpad(reason: String) {
        trackpad = nil
        trackpadNotice = reason
    }

    private func replaceSpeaker(data: Data?, completion: @escaping (String?) -> Void) throws {
        let player = try data.map { try AVMIDIPlayer(data: $0, soundBankURL: nil) }
        player?.prepareToPlay()
        let position = currentPosition
        let previous = speaker
        speaker = position < duration ? player : nil
        previous?.stop()
        startPosition = position
        trackpadEpoch = ProcessInfo.processInfo.systemUptime - position
        guard let player = speaker else { return }
        player.currentPosition = min(position, player.duration)
        player.play { [weak self, weak player] in
            guard let self, let player else { return }
            self.queue.async {
                // stop() also fires this completion after a pause, seek or output switch.
                guard self.speaker === player else { return }
                let notice = self.outputNotice
                self.reset(at: self.duration)
                completion(notice)
            }
        }
    }
}

final class Player: ObservableObject {
    @Published private(set) var song: MIDISong?
    @Published private(set) var position = 0.0
    @Published private var scrubPosition: Double?
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var outputMix = OutputMix()
    @Published var levels = HapticLevels() { didSet { playback.setLevels(levels) } }
    @Published var output: PlaybackOutput = .builtInTrackpad {
        didSet {
            guard output != oldValue else { return }
            if !output.usesSteam && voices == 4 { voices = 3 }
            error = nil
            if playing, let song {
                start(song)
            }
        }
    }
    @Published var voices = 3
    @Published var needsSteamAccess = false
    var steamSetupStarted = false

    private let playback = Playback()
    private var generation = 0
    private var loadGeneration = 0
    private var positionSampleTime: TimeInterval?

    func clearSteamPermissionNotice() {
        if error?.contains("输入监控") == true { error = nil }
    }

    func load(_ url: URL) {
        stop()
        error = nil
        loadGeneration += 1
        let request = loadGeneration
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try MIDISong(url: url) }
            DispatchQueue.main.async {
                guard self.loadGeneration == request else { return }
                self.loading = false
                switch result {
                case .success(let song):
                    self.outputMix = OutputMix()
                    self.song = song
                case .failure(let error):
                    self.error = error.localizedDescription
                }
            }
        }
    }

    func toggleMute(_ part: InstrumentPart, route: MixRoute) {
        var mix = outputMix[route]
        if mix.muted.remove(part) == nil {
            mix.muted.insert(part)
            if mix.solo == part { mix.solo = nil }
        }
        applyMix(mix, route: route)
    }

    func toggleSolo(_ part: InstrumentPart, route: MixRoute) {
        var mix = outputMix[route]
        mix.solo = mix.solo == part ? nil : part
        applyMix(mix, route: route)
    }

    private func applyMix(_ mix: InstrumentMix, route: MixRoute) {
        outputMix[route] = mix
        if playing, output.mixRoutes.contains(route) { playback.changeMix(mix, route: route) }
    }

    func toggle() {
        guard let song, !loading else { return }
        if playing {
            generation += 1
            let request = generation
            playing = false
            playback.pause { [weak self] time in
                guard let self, self.generation == request else { return }
                self.position = time
            }
            return
        }
        if position >= song.duration {
            position = 0
            start(song, at: 0)
        } else {
            start(song)
        }
    }

    var displayedPosition: Double { scrubPosition ?? position }
    var isScrubbing: Bool { scrubPosition != nil }

    var waterfallPosition: Double {
        guard playing, !isScrubbing, let song, let positionSampleTime else { return displayedPosition }
        // Smooth the display between transport updates without advancing the transport itself.
        let elapsed = ProcessInfo.processInfo.systemUptime - positionSampleTime
        return min(song.duration, position + min(elapsed, 0.06))
    }

    func changeProgress(to seconds: Double) {
        if scrubPosition != nil {
            scrubPosition = seconds
        } else {
            seek(to: seconds)
        }
    }

    func editProgress(_ editing: Bool) {
        if editing {
            scrubPosition = position
        } else if let target = scrubPosition {
            scrubPosition = nil
            seek(to: target)
        }
    }

    private func seek(to seconds: Double) {
        guard let song, !loading, seconds.isFinite else { return }
        position = min(max(seconds, 0), song.duration)
        if playing && position < song.duration {
            start(song, at: position)
        } else {
            cancel(at: position)
        }
    }

    private func start(_ song: MIDISong, at offset: Double? = nil) {
        error = nil
        positionSampleTime = nil
        playing = true
        generation += 1
        let request = generation
        playback.start(song: song, offset: offset, output: output, voices: voices,
                       mix: outputMix) { [weak self] time, done, issue in
            guard let self, self.generation == request else { return }
            self.positionSampleTime = ProcessInfo.processInfo.systemUptime
            self.position = time
            self.playing = !done
            self.error = issue
        }
    }

    func stop() {
        scrubPosition = nil
        cancel(at: 0)
        position = 0
    }

    private func cancel(at position: Double) {
        generation += 1
        playing = false
        playback.stop(at: position)
    }
}
