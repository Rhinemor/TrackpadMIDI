import Foundation
import CoreGraphics
import IOKit

struct HapticLevels {
    var macTrackpad = 0.4
    var steamPads = 0.4
    var steamGrips = 0.4
}

protocol HapticOutput: AnyObject {
    func sound(_ tones: ArraySlice<Tone>, length: Double, levels: HapticLevels) throws
}

extension Trackpad: HapticOutput {
    func sound(_ tones: ArraySlice<Tone>, length: Double, levels: HapticLevels) throws {
        try sound(tones, length: length, strength: levels.macTrackpad)
    }
}

final class SteamController: HapticOutput {
    private let device: UnsafeMutableRawPointer
    private let channels: [Int32] = [4, 3, 1, 0]
    private var active = Set<Int32>()

    private let mono: Bool

    init(mono: Bool = false) throws {
        self.mono = mono
        var status: Int32 = 0
        guard let handle = steamConnect(&status) else {
            let authorized = CGPreflightListenEventAccess()
            NSLog("Steam HID open status %08X, input access %d", status, authorized ? 1 : 0)
            if status != 1 && !authorized && (status == 2 || status == kIOReturnNotPermitted || status == kIOReturnNotPrivileged || status == kIOReturnNotOpen) {
                throw PlayerError.message("请为 Trackpad MIDI 开启输入监控，退出并重新打开应用后再播放。")
            }
            switch status {
            case 1: throw PlayerError.message("未找到 Steam Controller，请连接 Puck 或 USB 数据线。")
            case kIOReturnExclusiveAccess: throw PlayerError.message("手柄被独占，请关闭占用手柄的程序后重试。")
            case 2: throw PlayerError.message("未收到手柄数据，请开机并确认配对后重试。")
            default: throw PlayerError.message(String(format: "无法打开手柄（%08X），请重新连接。", status))
            }
        }
        device = handle
    }

    deinit {
        for channel in active { _ = steamSend(device, channel, 0, 0) }
        steamDisconnect(device)
    }

    func sound(_ tones: ArraySlice<Tone>, length: Double, levels: HapticLevels) throws {
        // Preserve the MIDI engine's voice order for all pitches. In mono
        // each actuator plays the same voice, with its own group's gain.
        for (index, channel) in channels.enumerated() {
            let code: Int32
            let isGrip = channel >= 3
            let strength = isGrip ? levels.steamGrips : levels.steamPads
            let voice = mono ? 0 : index
            if voice < tones.count && strength > 0 {
                let tone = tones[tones.startIndex + voice]
                let frequency = tone.frequency * (isGrip ? 1.15 : 1)
                let gain = -128 + 255 * min(1, strength) * (0.25 + 0.75 * tone.weight)
                active.insert(channel)
                code = steamSend(device, channel, Int32(frequency.rounded()), Int32(gain.rounded()))
            } else if active.contains(channel) {
                code = steamSend(device, channel, 0, 0)
                if code == 0 { active.remove(channel) }
            } else { continue }
            if code != 0 { throw PlayerError.message(String(format: "Steam 手柄震动写入失败（%08X），请重新连接。", code)) }
        }
    }
}
