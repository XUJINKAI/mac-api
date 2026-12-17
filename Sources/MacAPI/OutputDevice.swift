import CoreAudio
import CryptoKit
import Foundation
import Hummingbird

struct OutputDevice: Codable, Equatable, Sendable {
    let id: String
    let name: String

    var icon: String?
}

struct OutputOverride: Decodable, Sendable {
    let id: String
    var name: String?
    var icon: String?
}

struct OutputInfo: Encodable, Sendable {
    let id, name, systemName: String
    let icon: String?
    let hidden, current: Bool
}

struct OutputSettings: Sendable {
    var overrides: [OutputOverride] = []
    var hidden: Set<String> = []

    func display(_ device: OutputDevice) -> OutputDevice {
        guard let entry = overrides.first(where: { $0.id == device.id }) else { return device }
        return OutputDevice(id: device.id, name: entry.name ?? device.name, icon: entry.icon)
    }

    func inventory(_ devices: [OutputDevice], current: OutputDevice?) -> [OutputInfo] {
        // Enumerate independently of menu visibility, preserving the original Core Audio names.
        OutputSettings().available(devices, current: current).map { device in
            let entry = display(device)
            return OutputInfo(id: device.id, name: entry.name, systemName: device.name, icon: entry.icon,
                              hidden: hidden.contains(device.id), current: device.id == current?.id)
        }
    }

    func available(_ devices: [OutputDevice], current: OutputDevice? = nil) -> [OutputDevice] {
        var online = Dictionary(devices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if let current { online[current.id] = current }
        // Configured devices first, followed by newly connected devices in system order.
        let ids = overrides.map(\.id) + devices.map(\.id)
        var result = ids.compactMap { id -> OutputDevice? in
            guard !hidden.contains(id), let device = online.removeValue(forKey: id) else { return nil }
            return display(device)
        }
        if let current, online[current.id] != nil { result.append(display(current)) }
        return result
    }
}

extension AudioOutput {
    // Avoid exposing raw hardware UIDs (which can include Bluetooth addresses).
    var outputID: String? {
        guard let uid = stringProperty(kAudioDevicePropertyDeviceUID) else { return nil }
        return SHA256.hash(data: Data(uid.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    private static func connected() throws -> [(AudioObjectID, OutputDevice)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &bytes) == noErr else {
            throw HTTPError(.serviceUnavailable, message: "无法枚举音频设备")
        }
        if bytes == 0 { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(bytes) / MemoryLayout<AudioObjectID>.stride)
        guard ids.withUnsafeMutableBytes({ AudioObjectGetPropertyData(system, &address, 0, nil, &bytes, $0.baseAddress!) }) == noErr
        else { throw HTTPError(.serviceUnavailable, message: "无法读取音频设备") }
        return ids.compactMap { id in
            let device = AudioOutput(id: id)
            var alive: UInt32 = 0, eligible: UInt32 = 0
            guard device.read(kAudioDevicePropertyDeviceIsAlive, scope: kAudioObjectPropertyScopeGlobal, into: &alive),
                alive != 0, device.read(kAudioDevicePropertyDeviceCanBeDefaultDevice, into: &eligible),
                eligible != 0, let uid = device.outputID, let name = device.stringProperty(kAudioObjectPropertyName)
            else { return nil }
            return (id, OutputDevice(id: uid, name: name))
        }
    }

    private static var currentDevice: OutputDevice? {
        (try? AudioOutput()).flatMap { device in
            device.outputID.map { OutputDevice(id: $0, name: device.stringProperty(kAudioObjectPropertyName) ?? "Mac") }
        }
    }

    static func inventory(settings: OutputSettings) throws -> [OutputInfo] {
        settings.inventory(try connected().map(\.1), current: currentDevice)
    }

    static func outputs(settings: OutputSettings = OutputSettings()) throws -> [OutputDevice] {
        settings.available(try connected().map(\.1), current: currentDevice)
    }

    static func select(_ uid: String, settings: OutputSettings) throws {
        let devices = try connected()
        guard !settings.hidden.contains(uid),
              let target = devices.first(where: { $0.1.id == uid }) else {
            throw HTTPError(.conflict, message: "设备已断开或不在可选列表中")
        }
        if try AudioOutput().outputID == uid { return }
        let system = AudioOutput(id: AudioObjectID(kAudioObjectSystemObject))
        try system.write(kAudioHardwarePropertyDefaultOutputDevice, target.0, scope: kAudioObjectPropertyScopeGlobal)
    }
}
