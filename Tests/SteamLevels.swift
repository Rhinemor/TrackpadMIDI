import Foundation

// Link with the in-memory HID recorder in run-steam-levels.sh.
@main
struct SteamLevelsTests {
    static func main() throws {
        func check(_ channels: [Int32: Int32], line: UInt = #line) {
            for id: Int32 in [0, 1, 3, 4] {
                let actual = recordedGain(id)
                let expected = channels[id] ?? -999
                precondition(actual == expected, "Line \(line) channel \(id): \(actual) vs \(expected)")
            }
        }
        let chord = [72, 48, 60, 55].map { Tone(note: UInt8($0), velocity: 127) }
        var levels = HapticLevels()
        do {
            let device = try SteamController()
            try device.sound(chord[...], length: 0.08, levels: levels)
            check([0: -26, 1: -26, 3: -26, 4: -26])
            precondition(recordedFrequency(1) == 262 && recordedFrequency(0) == 196)
            precondition(recordedFrequency(4) == 602 && recordedFrequency(3) == 150)
            levels.macTrackpad = 0
            levels.steamPads = 0.2
            levels.steamGrips = 0.6
            try device.sound(chord[...], length: 0.08, levels: levels)
            check([0: -77, 1: -77, 3: 25, 4: 25])
            levels.steamPads = 0
            try device.sound(chord[...], length: 0.08, levels: levels)
            check([3: 25, 4: 25])
            levels.steamPads = 1
            levels.steamGrips = 0
            try device.sound(chord[...], length: 0.08, levels: levels)
            check([0: 127, 1: 127])
            levels.steamGrips = 0.4
            try device.sound(chord[0...2], length: 0.08, levels: levels)
            check([1: 127, 3: -26, 4: -26])
            let high = [72, 76, 80].map { Tone(note: UInt8($0), velocity: 127) }
            try device.sound(high[...], length: 0.08, levels: levels)
            check([1: 127, 3: -26, 4: -26])
            let low = [48, 36, 40].map { Tone(note: UInt8($0), velocity: 127) }
            try device.sound(low[...], length: 0.08, levels: levels)
            check([1: 127, 3: -26, 4: -26])
            for pitch: UInt8 in [48, 59, 60, 61, 72] {
                let one = [Tone(note: pitch, velocity: 127)]
                try device.sound(one[...], length: 0.08, levels: levels)
                check([4: -26])
            }
            try device.sound(chord[1...3], length: 0.08, levels: levels)
            check([1: 127, 3: -26, 4: -26])
            precondition(recordedFrequency(4) == 150 && recordedFrequency(1) == 196)
            try device.sound([], length: 0.08, levels: levels)
            check([:])
        }
        do {
            let device = try SteamController(mono: true)
            try device.sound(chord.prefix(1), length: 0.08, levels: levels)
            check([0: 127, 1: 127, 3: -26, 4: -26])
            levels.steamGrips = 0
            try device.sound(chord.prefix(1), length: 0.08, levels: levels)
            check([0: 127, 1: 127])
            levels.steamPads = 0
            try device.sound(chord.prefix(1), length: 0.08, levels: levels)
            check([:])
            levels.steamGrips = 0.2
            try device.sound(chord.prefix(1), length: 0.08, levels: levels)
            check([3: -77, 4: -77])
            withExtendedLifetime(device) {}
        }
        check([:])
        print("PASS Steam levels, pitch-independent ordering, unison, independent mute, rests and teardown")
    }
}
