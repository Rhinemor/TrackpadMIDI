import SwiftUI

struct WaterfallView: View {
    let lanes: [MIDISong.Lane]
    let position: Double
    private let timeZoom: Double
    private let pitchZoom: Double
    private let mix: OutputMix
    private let steam: Bool
    private let routes: [MixRoute]
    private let onMute: (InstrumentPart, MixRoute) -> Void
    private let onSolo: (InstrumentPart, MixRoute) -> Void

    init(lanes: [MIDISong.Lane], position: Double, timeZoom: Double = 1, pitchZoom: Double = 1,
         mix: OutputMix, routes: [MixRoute], steam: Bool = false, onMute: @escaping (InstrumentPart, MixRoute) -> Void,
         onSolo: @escaping (InstrumentPart, MixRoute) -> Void) {
        self.lanes = lanes
        self.position = position
        self.timeZoom = timeZoom.isFinite ? min(max(timeZoom, 0.25), 4) : 1
        self.pitchZoom = pitchZoom.isFinite ? min(max(pitchZoom, 0.75), 2) : 1
        self.mix = mix
        self.routes = routes
        self.steam = steam
        self.onMute = onMute
        self.onSolo = onSolo
    }

    private static let middleC = InstrumentPart.middleC

    private enum PianoStaff: String {
        case treble, bass

        var title: String { self == .treble ? "高音谱" : "低音谱" }

        func range(for lane: MIDISong.Lane) -> ClosedRange<Int> {
            switch self {
            case .treble: return middleC...max(middleC + 24, lane.pitchRange.upperBound)
            case .bass: return min(middleC - 24, lane.pitchRange.lowerBound)...middleC
            }
        }
    }

    private struct PitchScale {
        let pitches: ClosedRange<Int>
        let top: CGFloat
        let bottom: CGFloat

        private var span: CGFloat { CGFloat(max(12, pitches.upperBound - pitches.lowerBound)) }
        func noteHeight(piano: Bool) -> CGFloat {
            let semitoneHeight = (bottom - top) / span
            // A semitone of space keeps adjacent B3 and C4 bars distinguishable at the shared boundary.
            if piano { return min(4, max(1, semitoneHeight * 0.7)) }
            return min(7, max(2.5, semitoneHeight + 1.5))
        }

        func y(for pitch: Int) -> CGFloat {
            let middle = CGFloat(pitches.lowerBound + pitches.upperBound) / 2
            return (top + bottom) / 2 - (CGFloat(pitch) - middle) / span * (bottom - top)
        }

        var octaveGuides: [PitchGuide] {
            let firstC = ((pitches.lowerBound + 11) / 12) * 12
            return stride(from: firstC, through: pitches.upperBound, by: 12)
                .map { PitchGuide(pitch: $0, y: y(for: $0)) }
        }
    }

    private struct PitchGuide {
        let pitch: Int
        let y: CGFloat

        var name: String { "C\(pitch / 12 - 1)" }
        var isMiddleC: Bool { pitch == middleC }
        var isPrimary: Bool { isMiddleC || pitch == middleC - 12 }
    }

    private let labelWidth: CGFloat = 148
    private let pitchLabelWidth: CGFloat = 28
    private let baseRowHeight: CGFloat = 56
    private let rulerHeight: CGFloat = 25

    private let background = Color(red: 0.075, green: 0.100, blue: 0.130)
    private let header = Color(red: 0.105, green: 0.134, blue: 0.168)
    private let mint = Color(red: 0.51, green: 0.94, blue: 0.81)

    private static let palette: [Color] = [
        Color(red: 0.42, green: 0.91, blue: 0.77),
        Color(red: 0.41, green: 0.70, blue: 1.00),
        Color(red: 1.00, green: 0.73, blue: 0.40),
        Color(red: 0.83, green: 0.63, blue: 1.00),
        Color(red: 1.00, green: 0.54, blue: 0.66),
        Color(red: 0.72, green: 0.88, blue: 0.46),
        Color(red: 0.40, green: 0.85, blue: 0.96),
        Color(red: 0.99, green: 0.88, blue: 0.51)
    ]

    private var rowHeight: CGFloat { (baseRowHeight + (routes.count > 1 ? 18 : 0)) * pitchZoom }
    private var maxRowsHeight: CGFloat { 5.5 * baseRowHeight }
    private var timeSpan: Double { 6.6 / timeZoom }
    private var start: Double { position - timeSpan / 6 }
    private var visibleTime: ClosedRange<Double> { start...(start + timeSpan) }

    var body: some View {
        let rowCount = lanes.count + lanes.filter(isPiano).count
        Group {
            if CGFloat(rowCount) * rowHeight > maxRowsHeight {
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            rows
                        } header: {
                            ruler
                        }
                    }
                }
                .frame(height: rulerHeight + maxRowsHeight)
            } else {
                VStack(spacing: 0) {
                    ruler
                    rows
                }
            }
        }
        .background(background, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(0.10))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("MIDI 瀑布流")
    }

    private var rows: some View {
        ForEach(Array(lanes.enumerated()), id: \.element.id) { index, lane in
            laneRows(lane, color: color(at: index), alternate: !index.isMultiple(of: 2))
        }
    }

    private func isPiano(_ lane: MIDISong.Lane) -> Bool {
        InstrumentPart.isPiano(lane.id)
    }

    private var ruler: some View {
        HStack(spacing: 0) {
            Text("乐器")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
                .frame(width: labelWidth, alignment: .leading)
                .accessibilityHidden(true)
            Canvas { context, size in
                let playhead = x(at: position, width: size.width)
                for time in ticksInView {
                    let tick = x(at: time, width: size.width)
                    var label = context.resolve(
                        Text(clockLabel(time)).font(.system(size: 9, design: .monospaced))
                    )
                    if tick + label.measure(in: size).width + 4 < size.width {
                        label.shading = .color(.white.opacity(0.55))
                        context.draw(label, at: CGPoint(x: tick + 4, y: 10), anchor: .leading)
                    }
                    context.stroke(
                        verticalLine(at: tick, top: size.height - 4, bottom: size.height),
                        with: .color(.white.opacity(0.22))
                    )
                }
                let marker = Path { path in
                    path.move(to: CGPoint(x: playhead - 4, y: size.height - 8))
                    path.addLine(to: CGPoint(x: playhead + 4, y: size.height - 8))
                    path.addLine(to: CGPoint(x: playhead, y: size.height - 1))
                    path.closeSubpath()
                }
                context.fill(marker, with: .color(mint))
            }
            .accessibilityHidden(true)
        }
        .frame(height: rulerHeight)
        .background(header)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
        }
    }

    private func laneRows(_ lane: MIDISong.Lane, color: Color, alternate: Bool) -> some View {
        let piano = isPiano(lane)
        let percussion = lane.id == 128
        let height = piano ? 2 * rowHeight : rowHeight
        let pitchInset: CGFloat = 8 * pitchZoom
        let mainScale = PitchScale(pitches: mainPitchRange(for: lane, piano: piano, percussion: percussion),
                                   top: pitchInset, bottom: piano ? rowHeight : rowHeight - pitchInset)
        let bassScale = piano ? PitchScale(pitches: PianoStaff.bass.range(for: lane),
                                            top: rowHeight, bottom: height - pitchInset) : nil
        let guides = bassScale.map { pianoGuides(treble: mainScale, bass: $0) }
            ?? (percussion ? [] : mainScale.octaveGuides)
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                if piano {
                    laneLabel(lane, staff: .treble, showsGuides: true, color: color)
                    laneLabel(lane, staff: .bass, showsGuides: true, color: color)
                } else {
                    laneLabel(lane, staff: nil, showsGuides: !percussion, color: color)
                }
            }
            .overlay(alignment: .trailing) {
                if !guides.isEmpty {
                    pitchLabels(guides, piano: piano)
                }
            }
            Canvas { context, size in
                let playhead = x(at: position, width: size.width)
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: playhead, height: size.height)),
                    with: .color(.black.opacity(0.15))
                )
                for time in ticksInView {
                    context.stroke(
                        verticalLine(at: x(at: time, width: size.width), bottom: size.height),
                        with: .color(.white.opacity(0.085))
                    )
                }
                for guide in guides {
                    let line = Path { path in
                        path.move(to: CGPoint(x: 0, y: guide.y))
                        path.addLine(to: CGPoint(x: size.width, y: guide.y))
                    }
                    let opacity: Double = guide.isMiddleC ? 0.52 : (guide.isPrimary ? 0.36 : 0.17)
                    context.stroke(line, with: .color(.white.opacity(opacity)),
                                   style: StrokeStyle(lineWidth: 1, dash: guide.isPrimary ? [4, 3] : [2, 4]))
                }
                let range = visibleTime
                for note in lane.notes(intersecting: range) where note.end >= range.lowerBound {
                    let scale = note.pitch < Self.middleC ? bassScale ?? mainScale : mainScale
                    let part = InstrumentPart(instrument: lane.id, pitch: note.pitch)
                    let audible = routes.contains { canPlay(part, on: $0) && mix[$0].includes(part) }
                    draw(note, y: scale.y(for: note.pitch), height: scale.noteHeight(piano: piano),
                         color: color, audible: audible, context: context, size: size)
                }
                context.stroke(
                    verticalLine(at: playhead, bottom: size.height),
                    with: .color(mint.opacity(0.83)),
                    lineWidth: 1.25
                )
            }
            .clipped()
            .overlay(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.09)).frame(width: 1)
            }
            .accessibilityHidden(true)
        }
        .frame(height: height)
        .background {
            if piano {
                VStack(spacing: 0) {
                    Color.clear
                    Color.white.opacity(0.023)
                }
            } else if alternate {
                Color.white.opacity(0.023)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
        }
    }

    private func mainPitchRange(for lane: MIDISong.Lane, piano: Bool, percussion: Bool) -> ClosedRange<Int> {
        if piano { return PianoStaff.treble.range(for: lane) }
        if percussion { return lane.pitchRange }
        // Extend narrow ranges to their surrounding C notes so every pitched lane has a guide.
        let lowerC = lane.pitchRange.lowerBound / 12 * 12
        let upperC = (lane.pitchRange.upperBound + 11) / 12 * 12
        return lowerC...min(127, upperC)
    }

    private func laneLabel(_ lane: MIDISong.Lane, staff: PianoStaff?, showsGuides: Bool, color: Color) -> some View {
        let id = String(lane.id) + (staff.map { "-" + $0.rawValue } ?? "")
        let part = staff.map { $0 == .treble ? InstrumentPart.treble(lane.id) : .bass(lane.id) }
            ?? .instrument(lane.id)
        let name = staff.map { "\(lane.name) \($0.title)" } ?? lane.name
        let partRoutes = routes.filter { canPlay(part, on: $0) }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Circle()
                    .fill(color.opacity(partRoutes.contains { mix[$0].includes(part) } ? 1 : 0.33))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(lane.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if routes.count > 1, let staff {
                    Text(staff.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .help(name)
            .accessibilityLabel(name)
            .accessibilityIdentifier("waterfall-instrument-\(id)")
            ForEach(partRoutes, id: \.self) { route in
                HStack(spacing: 4) {
                    if let label = routes.count > 1 ? (steam && route == .trackpad ? "手柄" : route.title) : staff?.title {
                        Text(label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    let help = "\((steam && route == .trackpad ? "手柄" : route.title)) · \(name)"
                    mixButton("静音", help: help, id: "waterfall-\(route.rawValue)-mute-\(id)",
                              selected: mix[route].muted.contains(part), accent: .orange) { onMute(part, route) }
                    mixButton("独奏", help: help, id: "waterfall-\(route.rawValue)-solo-\(id)",
                              selected: mix[route].solo == part, accent: mint) { onSolo(part, route) }
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, showsGuides ? pitchLabelWidth : 8)
        .frame(width: labelWidth, height: rowHeight, alignment: .leading)
    }

    private func canPlay(_ part: InstrumentPart, on route: MixRoute) -> Bool {
        part != .instrument(128) || route == .speaker
    }

    private func mixButton(_ title: String, help: String, id: String, selected: Bool,
                           accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? accent : .secondary)
                .frame(width: 28, height: 16)
                .background(selected ? accent.opacity(0.18) : .white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.borderless)
        .help("\(title) \(help)")
        .accessibilityLabel("\(title) \(help)")
        .accessibilityValue(selected ? "开启" : "关闭")
        .accessibilityIdentifier(id)
    }

    private func pianoGuides(treble: PitchScale, bass: PitchScale) -> [PitchGuide] {
        treble.octaveGuides + bass.octaveGuides.filter { !$0.isMiddleC }
    }

    private func pitchLabels(_ guides: [PitchGuide], piano: Bool) -> some View {
        Canvas { context, size in
            var labeledPositions = [CGFloat]()
            for guide in guides.filter(\.isPrimary) + guides.filter({ !$0.isPrimary }) {
                guard labeledPositions.allSatisfy({ abs($0 - guide.y) >= 11 }) else { continue }
                var text = context.resolve(
                    Text(guide.name).font(.system(size: 9, weight: .medium, design: .monospaced))
                )
                text.shading = .color(.white.opacity(guide.isPrimary ? 0.9 : 0.54))
                context.draw(text, at: CGPoint(x: size.width - 6, y: guide.y), anchor: .trailing)
                labeledPositions.append(guide.y)
            }
        }
        .frame(width: pitchLabelWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(piano ? "高低音谱共用的 C4 基准线" : "C 音基准线 \(guides.map(\.name).joined(separator: "、"))")
    }

    private func draw(_ note: MIDISong.Note, y: CGFloat, height: CGFloat, color: Color, audible: Bool,
                      context: GraphicsContext, size: CGSize) {
        let left = max(-2, x(at: note.start, width: size.width))
        let right = min(size.width + 2, x(at: note.end, width: size.width))
        let rect = CGRect(x: left, y: y - height / 2, width: max(2, right - left), height: height)
        let bar = Path(roundedRect: rect, cornerRadius: min(2, height / 2))
        let velocity = Double(note.velocity) / 127
        let active = audible && note.start <= position && note.end > position
        let opacity = active ? 1 : (note.end <= position ? 0.31 : 0.61 + velocity * 0.24)
        context.fill(bar, with: .color(color.opacity(audible ? opacity : opacity * 0.27)))
        if active {
            context.stroke(bar, with: .color(.white.opacity(0.48)), lineWidth: min(0.75, height * 0.25))
        }
    }

    private var ticksInView: [Double] {
        let step = [0.25, 0.5, 1, 2, 5].first { $0 >= timeSpan / 8 } ?? 5
        let first = Int(ceil(max(0, visibleTime.lowerBound) / step))
        let last = Int(floor(visibleTime.upperBound / step))
        guard first <= last else { return [] }
        return (first...last).map { Double($0) * step }
    }

    private func x(at time: Double, width: CGFloat) -> CGFloat {
        (time - start) / timeSpan * width
    }

    private func verticalLine(at x: CGFloat, top: CGFloat = 0, bottom: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: x, y: top))
            path.addLine(to: CGPoint(x: x, y: bottom))
        }
    }

    private func clockLabel(_ time: Double) -> String {
        let seconds = Int(time)
        let clock = String(format: "%d:%02d", seconds / 60, seconds % 60)
        let hundredths = Int(((time - Double(seconds)) * 100).rounded())
        return hundredths == 0 ? clock : clock + String(format: ".%02d", hundredths)
    }

    private func color(at index: Int) -> Color {
        if index < Self.palette.count { return Self.palette[index] }
        let hue = (Double(index) * 0.61803398875).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: 0.53, brightness: 0.91)
    }
}
