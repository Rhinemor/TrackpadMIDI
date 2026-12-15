import AudioToolbox
import Foundation

// The predicate must be false for one prefix and true for the remaining suffix.
private extension Array {
    func partitionIndex(where predicate: (Element) -> Bool) -> Int {
        var lower = startIndex
        var upper = endIndex
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if predicate(self[middle]) { upper = middle } else { lower = middle + 1 }
        }
        return lower
    }
}

enum PlayerError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum InstrumentPart: Hashable {
    case instrument(Int), treble(Int), bass(Int)

    static let middleC = 60

    static func isPiano(_ instrument: Int) -> Bool { (0...5).contains(instrument) }

    init(instrument: Int, pitch: Int) {
        if Self.isPiano(instrument) {
            self = pitch >= Self.middleC ? .treble(instrument) : .bass(instrument)
        } else {
            self = .instrument(instrument)
        }
    }
}

struct InstrumentMix: Equatable {
    var muted: Set<InstrumentPart> = []
    var solo: InstrumentPart?

    var isDefault: Bool { muted.isEmpty && solo == nil }

    func includes(_ part: InstrumentPart) -> Bool {
        if let solo { return solo == part }
        return !muted.contains(part)
    }
}

struct Tone: Equatable {
    let pitch: Int
    let velocity: UInt8

    var frequency: Double { 440 * pow(2, Double(pitch - 69) / 12) }
    var weight: Double { Double(velocity) / 127 }

    init(note: UInt8, velocity: UInt8) {
        var pitch = Int(note)
        while pitch < 43 { pitch += 12 }
        while pitch > 107 { pitch -= 12 }
        self.pitch = pitch
        self.velocity = velocity
    }
}

struct MIDISong {
    struct Note {
        let start: Double
        let end: Double
        let pitch: Int
        let velocity: UInt8
    }

    struct Lane: Identifiable {
        let id: Int
        var name: String { id == 128 ? "鼓组" : Self.instrumentNames[id] }
        let notes: [Note]
        let pitchRange: ClosedRange<Int>
        private let latestEnds: [Double]

        fileprivate init(id: Int, notes: [Note]) {
            self.id = id
            self.notes = notes.sorted { $0.start < $1.start }
            var low = 127
            var high = 0
            var latest = 0.0
            var ends = [Double]()
            ends.reserveCapacity(notes.count)
            for note in self.notes {
                low = min(low, note.pitch)
                high = max(high, note.pitch)
                latest = max(latest, note.end)
                ends.append(latest)
            }
            pitchRange = low...high
            latestEnds = ends
        }

        // Candidate slice. Short notes between two overlapping notes may have already ended.
        func notes(intersecting range: ClosedRange<Double>) -> ArraySlice<Note> {
            let first = latestEnds.partitionIndex { $0 >= range.lowerBound }
            let afterLast = notes.partitionIndex { $0.start > range.upperBound }
            return notes[first..<afterLast]
        }

        private static let instrumentNames = [
            "大钢琴", "明亮钢琴", "电声三角钢琴", "酒吧钢琴", "电钢琴 1", "电钢琴 2", "羽管键琴", "击弦古钢琴",
            "钢片琴", "钟琴", "八音盒", "颤音琴", "马林巴", "木琴", "管钟", "扬琴",
            "音栓风琴", "敲击风琴", "摇滚风琴", "教堂管风琴", "簧风琴", "手风琴", "口琴", "探戈手风琴",
            "尼龙弦吉他", "钢弦吉他", "爵士电吉他", "清音电吉他", "闷音电吉他", "过载吉他", "失真吉他", "吉他泛音",
            "原声贝斯", "指弹电贝斯", "拨片电贝斯", "无品贝斯", "击弦贝斯 1", "击弦贝斯 2", "合成贝斯 1", "合成贝斯 2",
            "小提琴", "中提琴", "大提琴", "低音提琴", "弦乐颤音", "弦乐拨奏", "竖琴", "定音鼓",
            "弦乐合奏 1", "弦乐合奏 2", "合成弦乐 1", "合成弦乐 2", "合唱啊声", "人声嘟唱", "合成人声", "乐队齐奏",
            "小号", "长号", "大号", "弱音小号", "圆号", "铜管合奏", "合成铜管 1", "合成铜管 2",
            "高音萨克斯", "中音萨克斯", "次中音萨克斯", "上低音萨克斯", "双簧管", "英国管", "巴松管", "单簧管",
            "短笛", "长笛", "竖笛", "排箫", "吹瓶", "尺八", "哨笛", "陶笛",
            "方波主音", "锯齿波主音", "汽笛风琴主音", "合成吹管主音", "查朗琴主音", "人声主音", "五度主音", "贝斯与主音",
            "新世纪音垫", "温暖音垫", "复音合成音垫", "合唱音垫", "弓弦音垫", "金属音垫", "光环音垫", "扫频音垫",
            "雨声", "电影音效", "水晶音效", "氛围音效", "明亮音效", "小妖音效", "回声音效", "科幻音效",
            "西塔琴", "班卓琴", "三味线", "日本筝", "卡林巴", "风笛", "民间提琴", "印度唢呐",
            "叮当铃", "阿戈戈铃", "钢鼓", "木鱼", "太鼓", "旋律通鼓", "合成鼓", "反向镲",
            "吉他擦弦声", "呼吸声", "海浪声", "鸟鸣", "电话铃", "直升机", "掌声", "枪声"
        ]
    }

    private struct EventPosition {
        let time: Double
        let track: UInt32
        let order: Int
    }

    private struct ProgramChange {
        let position: EventPosition
        let program: Int
    }

    private static func program(at onset: EventPosition, in changes: [ProgramChange]) -> Int {
        let next = changes.partitionIndex {
            ($0.position.time, $0.position.order) >= (onset.time, onset.order)
        }
        let preceding = next > 0 ? changes[next - 1] : nil
        if let preceding, preceding.position.time == onset.time { return preceding.program }
        // A separate setup track may set this channel's program on the very same tick.
        // A later program on the note's own track must only affect subsequent notes.
        let nextTrack = changes.partitionIndex {
            ($0.position.time, $0.position.track) > (onset.time, onset.track)
        }
        if nextTrack < changes.count, changes[nextTrack].position.time == onset.time {
            return changes[nextTrack].program
        }
        return preceding?.program ?? 0
    }

    struct Frame {
        let start: Double
        let end: Double
        let tones: [Tone]
    }

    private struct Edge {
        let time: Double
        let id: Int
        let tone: Tone
        let begins: Bool
    }

    let title: String
    let midiData: Data
    let frames: [Frame]
    let lanes: [Lane]
    let duration: Double
    let noteCount: Int
    private let eventParts: [Int: InstrumentPart]
    private let trackLengths: [UInt32: MusicTimeStamp]
    private let resolution: Int16

    init(url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        func check(_ status: OSStatus) throws {
            guard status == noErr else {
                throw PlayerError.message("无法读取 MIDI 文件（AudioToolbox \(status)）。")
            }
        }

        var sequenceRef: MusicSequence?
        try check(NewMusicSequence(&sequenceRef))
        guard let sequence = sequenceRef else { throw PlayerError.message("无法初始化 MIDI 读取器。") }
        defer { DisposeMusicSequence(sequence) }
        let midiData = try Data(contentsOf: url)
        try check(MusicSequenceFileLoadData(sequence, midiData as CFData, .midiType, []))

        func seconds(_ beats: MusicTimeStamp) throws -> Double {
            var seconds = 0.0
            try check(MusicSequenceGetSecondsForBeats(sequence, beats, &seconds))
            guard seconds.isFinite, seconds >= 0 else {
                throw PlayerError.message("MIDI 文件含有无效的时间戳。")
            }
            return seconds
        }

        var trackCount: UInt32 = 0
        try check(MusicSequenceGetTrackCount(sequence, &trackCount))
        func length(of track: MusicTrack) throws -> MusicTimeStamp {
            var beats: MusicTimeStamp = 0
            var size = UInt32(MemoryLayout<MusicTimeStamp>.size)
            try check(MusicTrackGetProperty(track, kSequenceTrackProperty_TrackLength, &beats, &size))
            return beats
        }

        var tempoTrack: MusicTrack?
        try check(MusicSequenceGetTempoTrack(sequence, &tempoTrack))
        var resolution: Int16 = 0
        if let tempoTrack {
            var size = UInt32(MemoryLayout<Int16>.size)
            try check(MusicTrackGetProperty(tempoTrack, kSequenceTrackProperty_TimeResolution, &resolution, &size))
        }
        var lastBeat = try tempoTrack.map(length) ?? 0
        var programChanges = Array(repeating: [ProgramChange](), count: 16)
        var pendingNotes = [(channel: Int, position: EventPosition, note: Note)]()
        var trackLengths = [UInt32: MusicTimeStamp]()
        var eventOrder = 0
        var noteCount = 0
        for index in 0..<trackCount {
            var track: MusicTrack?
            try check(MusicSequenceGetIndTrack(sequence, index, &track))
            guard let track else { continue }
            let trackLength = try length(of: track)
            trackLengths[index] = trackLength
            lastBeat = max(lastBeat, trackLength)
            var iteratorRef: MusicEventIterator?
            try check(NewMusicEventIterator(track, &iteratorRef))
            guard let iterator = iteratorRef else { continue }
            defer { DisposeMusicEventIterator(iterator) }

            var hasCurrent = DarwinBoolean(false)
            try check(MusicEventIteratorHasCurrentEvent(iterator, &hasCurrent))
            while hasCurrent.boolValue {
                var beat: MusicTimeStamp = 0
                var type: MusicEventType = 0
                var data: UnsafeRawPointer?
                var size: UInt32 = 0
                try check(MusicEventIteratorGetEventInfo(iterator, &beat, &type, &data, &size))
                // Core Audio rounds note timestamps to Float but preserves Double for program changes.
                // Compare on the source tick grid, or at shared precision for SMPTE-based sequences.
                let programTime = resolution > 0 ? (beat * Double(resolution)).rounded() : Double(Float(beat))
                let position = EventPosition(time: programTime, track: index, order: eventOrder)
                eventOrder += 1
                if type == kMusicEventType_MIDINoteMessage,
                   let data, size >= MemoryLayout<MIDINoteMessage>.size {
                    let note = data.load(as: MIDINoteMessage.self)
                    if note.channel < 16, note.note < 128, note.velocity > 0, note.channel == 9 || note.duration > 0 {
                        let start = try seconds(beat)
                        let end = try seconds(beat + Double(max(0, note.duration)))
                        let visualNote = Note(start: start, end: end, pitch: Int(note.note), velocity: note.velocity)
                        pendingNotes.append((Int(note.channel), position, visualNote))
                        if note.channel != 9, end > start {
                            noteCount += 1
                        }
                    }
                } else if type == kMusicEventType_MIDIChannelMessage,
                          let data, size >= MemoryLayout<MIDIChannelMessage>.size {
                    let message = data.load(as: MIDIChannelMessage.self)
                    if message.status & 0xf0 == 0xc0, message.data1 < 128 {
                        let channel = Int(message.status & 0x0f)
                        programChanges[channel].append(ProgramChange(position: position, program: Int(message.data1)))
                    }
                }
                try check(MusicEventIteratorNextEvent(iterator))
                try check(MusicEventIteratorHasCurrentEvent(iterator, &hasCurrent))
            }
        }

        let duration = try seconds(lastBeat)
        guard duration > 0, !pendingNotes.isEmpty else {
            throw PlayerError.message("文件里没有可播放的 MIDI 音符。")
        }
        for channel in programChanges.indices {
            programChanges[channel].sort {
                ($0.position.time, $0.position.order) < ($1.position.time, $1.position.order)
            }
        }
        var notesByInstrument = [Int: [Note]]()
        var eventParts = [Int: InstrumentPart]()
        eventParts.reserveCapacity(pendingNotes.count)
        for event in pendingNotes {
            let instrument = event.channel == 9 ? 128 : Self.program(at: event.position, in: programChanges[event.channel])
            notesByInstrument[instrument, default: []].append(event.note)
            eventParts[event.position.order] = InstrumentPart(instrument: instrument, pitch: event.note.pitch)
        }
        let lanes = notesByInstrument.map { Lane(id: $0.key, notes: $0.value) }.sorted { $0.id < $1.id }
        self.lanes = lanes
        self.title = url.deletingPathExtension().lastPathComponent
        self.midiData = midiData
        self.frames = Self.makeFrames(from: lanes, mix: InstrumentMix())
        self.duration = duration
        self.noteCount = noteCount
        self.eventParts = eventParts
        self.trackLengths = trackLengths
        self.resolution = resolution
    }

    func trackpadFrames(for mix: InstrumentMix) -> [Frame] {
        mix.isDefault ? frames : Self.makeFrames(from: lanes, mix: mix)
    }

    private static func makeFrames(from lanes: [Lane], mix: InstrumentMix) -> [Frame] {
        var edges = [Edge]()
        for lane in lanes where lane.id != 128 {
            for note in lane.notes where note.end > note.start {
                guard mix.includes(InstrumentPart(instrument: lane.id, pitch: note.pitch)) else { continue }
                let tone = Tone(note: UInt8(note.pitch), velocity: note.velocity)
                let id = edges.count
                edges.append(Edge(time: note.start, id: id, tone: tone, begins: true))
                edges.append(Edge(time: note.end, id: id, tone: tone, begins: false))
            }
        }
        edges.sort { $0.time < $1.time }
        var active = [Int: [Int: Tone]]()
        var activePitches = [Int: Tone]()
        var frames = [Frame]()
        var cursor = 0.0
        var position = 0
        while position < edges.count {
            let time = edges[position].time
            if time > cursor {
                let tones = activePitches.values.sorted {
                    $0.velocity == $1.velocity ? $0.pitch > $1.pitch : $0.velocity > $1.velocity
                }
                frames.append(Frame(start: cursor, end: time, tones: Array(tones.prefix(4))))
                cursor = time
            }
            while position < edges.count, edges[position].time == time {
                let edge = edges[position]
                let tone = edge.tone
                if edge.begins {
                    active[tone.pitch, default: [:]][edge.id] = tone
                    if tone.velocity > (activePitches[tone.pitch]?.velocity ?? 0) {
                        activePitches[tone.pitch] = tone
                    }
                } else {
                    let pitch = tone.pitch
                    let removed = active[pitch]?.removeValue(forKey: edge.id)
                    if removed?.velocity == activePitches[pitch]?.velocity {
                        activePitches[pitch] = active[pitch]?.values.max { $0.velocity < $1.velocity }
                    }
                }
                position += 1
            }
        }

        return frames
    }

    func frameIndex(at seconds: Double) -> Int {
        Self.frameIndex(in: frames, at: seconds)
    }

    static func frameIndex(in frames: [Frame], at seconds: Double) -> Int {
        frames.partitionIndex { $0.end > seconds }
    }

    func speakerMIDI(for mix: InstrumentMix) throws -> Data? {
        guard !mix.isDefault else { return midiData }
        guard eventParts.values.contains(where: mix.includes) else { return nil }
        guard eventParts.values.contains(where: { !mix.includes($0) }) else { return midiData }

        func check(_ status: OSStatus) throws {
            guard status == noErr else {
                throw PlayerError.message("无法应用乐器静音或独奏（AudioToolbox \(status)）。")
            }
        }
        let failure = PlayerError.message("无法应用乐器静音或独奏。")
        var sequenceRef: MusicSequence?
        try check(NewMusicSequence(&sequenceRef))
        guard let sequence = sequenceRef else { throw failure }
        defer { DisposeMusicSequence(sequence) }
        try check(MusicSequenceFileLoadData(sequence, midiData as CFData, .midiType, []))

        // Keep tempo, controllers and program changes. Select note events by their original iteration order.
        var eventOrder = 0
        for index in trackLengths.keys.sorted() {
            var trackRef: MusicTrack?
            try check(MusicSequenceGetIndTrack(sequence, index, &trackRef))
            guard let track = trackRef, var length = trackLengths[index] else { throw failure }
            var iteratorRef: MusicEventIterator?
            try check(NewMusicEventIterator(track, &iteratorRef))
            guard let iterator = iteratorRef else { throw failure }
            defer { DisposeMusicEventIterator(iterator) }
            while true {
                var hasCurrent = DarwinBoolean(false)
                try check(MusicEventIteratorHasCurrentEvent(iterator, &hasCurrent))
                guard hasCurrent.boolValue else { break }
                if let part = eventParts[eventOrder], !mix.includes(part) {
                    try check(MusicEventIteratorDeleteEvent(iterator))
                } else {
                    try check(MusicEventIteratorNextEvent(iterator))
                }
                eventOrder += 1
            }
            try check(MusicTrackSetProperty(track, kSequenceTrackProperty_TrackLength, &length,
                                            UInt32(MemoryLayout<MusicTimeStamp>.size)))
        }
        var result: Unmanaged<CFData>?
        try check(MusicSequenceFileCreateData(sequence, .midiType, [], resolution, &result))
        guard let result else { throw failure }
        return result.takeRetainedValue() as Data
    }
}
