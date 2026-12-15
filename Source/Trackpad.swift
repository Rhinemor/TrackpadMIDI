import Foundation
import Darwin

// The MultitouchSupport entry points and actuation dictionary were documented by
// Cody Collier in os6/nospeaker. See the accompanying MIT notice.
final class Trackpad {
    private typealias ListDevices = @convention(c) () -> Unmanaged<CFArray>?
    private typealias DeviceID = @convention(c) (UnsafeRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias IsBuiltIn = @convention(c) (UnsafeRawPointer) -> Bool
    private typealias MakeActuator = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenClose = @convention(c) (CFTypeRef) -> Int32
    private typealias MakeActuation = @convention(c) (CFDictionary, Int32) -> UnsafeMutableRawPointer?
    private typealias PlayActuation = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UInt32, Float, Float) -> Int32

    private let library: UnsafeMutableRawPointer
    private let actuator: CFTypeRef
    private let close: OpenClose
    private let make: MakeActuation
    private let play: PlayActuation

    init(external: Bool) throws {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let library = dlopen(path, RTLD_NOW) else {
            throw PlayerError.message("当前 macOS 无法加载触控板接口。")
        }
        var keepOpen = false
        defer { if !keepOpen { dlclose(library) } }

        func symbol<T>(_ name: String, _: T.Type) -> T? {
            guard let address = dlsym(library, name) else { return nil }
            return unsafeBitCast(address, to: T.self)
        }

        guard let list = symbol("MTDeviceCreateList", ListDevices.self),
              let getID = symbol("MTDeviceGetDeviceID", DeviceID.self),
              let isBuiltIn = symbol("MTDeviceIsBuiltIn", IsBuiltIn.self),
              let newActuator = symbol("MTActuatorCreateFromDeviceID", MakeActuator.self),
              let open = symbol("MTActuatorOpen", OpenClose.self),
              let close = symbol("MTActuatorClose", OpenClose.self),
              let make = symbol("MTActuationCreateFromDictionary", MakeActuation.self),
              let play = symbol("MTActuationActuate", PlayActuation.self) else {
            throw PlayerError.message("当前 macOS 缺少所需的触控板接口。")
        }

        guard let devices = list()?.takeRetainedValue() else {
            throw PlayerError.message("没有检测到触控板。")
        }
        var selected: CFTypeRef?
        for index in 0..<CFArrayGetCount(devices) {
            guard let device = CFArrayGetValueAtIndex(devices, index),
                  isBuiltIn(device) != external else { continue }
            var id: UInt64 = 0
            if getID(device, &id) == 0,
               let candidate = newActuator(id)?.takeRetainedValue(), open(candidate) == 0 {
                selected = candidate
                break
            }
        }
        guard let selected else {
            throw PlayerError.message(external
                ? "无法打开外接触控板。请连接支持 Force Touch 的 Magic Trackpad。"
                : "无法打开内建 Force Touch 触控板。")
        }
        self.library = library
        self.actuator = selected
        self.close = close
        self.make = make
        self.play = play
        keepOpen = true
    }

    deinit {
        _ = close(actuator)
        dlclose(library)
    }

    func sound(_ tones: ArraySlice<Tone>, length: Double, strength: Double) throws {
        guard let strongest = tones.first, strength > 0 else { return }
        let duration = min(max(length * 1000, 1), 85)
        let totalWeight = tones.reduce(0) { $0 + $1.weight }
        let components: [[String: Any]] = tones.map { tone in
            ["Type": "Sine", "Amplitude": tone.weight / totalWeight,
             "DurationMS": duration, "DelayMS": 0.0, "FrequencykHz": tone.frequency / 1000]
        }
        let shape: [String: Any] = [
            "BaseWaveform": ["Type": "Gaussian", "Amplitude": 0.0, "DurationMS": duration],
            "Tones": components
        ]
        guard let actuation = make(shape as CFDictionary, 0) else {
            throw PlayerError.message("触控板拒绝创建这个音符。")
        }
        defer { Unmanaged<AnyObject>.fromOpaque(actuation).release() }
        let pointer = Unmanaged.passUnretained(actuator).toOpaque()
        let level = Float(min(strength, 1) * (0.25 + 0.75 * strongest.weight))
        let status = play(actuation, pointer, 0, level, 0)
        if status != 0 { throw PlayerError.message("触控板播放失败（\(status)）。") }
    }
}
