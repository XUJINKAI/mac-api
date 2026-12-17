import AudioToolbox
import CoreAudio
import Foundation
import Hummingbird

struct Volume: Codable, Equatable, Sendable {
    let device: String
    let outputID: String?
    let icon: String?
    let value: Int?
    let muted: Bool?
    let canSet: Bool
    let canMute: Bool
}

struct AudioOutput {
    private var id: AudioObjectID = AudioObjectID(kAudioObjectSystemObject)
    private let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    private let mute = kAudioDevicePropertyMute

    init(id: AudioObjectID) { self.id = id }

    init() throws {
        var device: AudioObjectID = 0
        guard
            read(
                kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal,
                into: &device),
            device != kAudioObjectUnknown
        else { throw HTTPError(.serviceUnavailable, message: "No audio output") }
        id = device
    }

    private func address(_ key: UInt32, _ scope: UInt32 = kAudioDevicePropertyScopeOutput)
        -> AudioObjectPropertyAddress
    {
        .init(mSelector: key, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func read<T>(_ key: UInt32, scope: UInt32 = kAudioDevicePropertyScopeOutput, into value: inout T)
        -> Bool
    {
        var property = address(key, scope)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0) == noErr
        }
    }

    private func writable(_ key: UInt32, scope: UInt32 = kAudioDevicePropertyScopeOutput) -> Bool {
        var property = address(key, scope)
        var flag = DarwinBoolean(false)
        return AudioObjectHasProperty(id, &property)
            && AudioObjectIsPropertySettable(id, &property, &flag) == noErr && flag.boolValue
    }

    func write<T>(_ key: UInt32, _ value: T, scope: UInt32 = kAudioDevicePropertyScopeOutput) throws {
        var property = address(key, scope)
        guard writable(key, scope: scope) else {
            throw HTTPError(.conflict, message: "Control unavailable for this output")
        }
        let result = withUnsafePointer(to: value) {
            AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }
        guard result == noErr else { throw HTTPError(.badGateway, message: "Core Audio rejected the change") }
    }

    func stringProperty(_ key: UInt32) -> String? {
        var value: Unmanaged<CFString>?
        guard read(key, scope: kAudioObjectPropertyScopeGlobal, into: &value) else { return nil }
        return value?.takeRetainedValue() as String?
    }

    func state(settings: OutputSettings = OutputSettings()) -> Volume {
        let uid = outputID
        let name = stringProperty(kAudioObjectPropertyName) ?? "Mac"
        let display = uid.map { settings.display(OutputDevice(id: $0, name: name)) }
        var gain: Float32 = 0
        var silent: UInt32 = 0
        let hasGain = read(volume, into: &gain) && gain.isFinite
        let hasMute = read(mute, into: &silent)
        return Volume(
            device: display?.name ?? name,
            outputID: uid, icon: display?.icon,
            value: hasGain ? Int((min(1, max(0, gain)) * 100).rounded()) : nil,
            muted: hasMute ? silent != 0 : nil, canSet: hasGain && writable(volume),
            canMute: hasMute && writable(mute))
    }

    func change(_ action: String, value: Int?, settings: OutputSettings) throws -> Volume {
        switch action {
        case "set":
            guard let value, (0...100).contains(value) else { throw HTTPError(.badRequest) }
            try write(volume, Float32(value) / 100)
        case "mute", "unmute": try write(mute, UInt32(action == "mute" ? 1 : 0))
        case "up", "down":
            guard let current = state().value else { throw HTTPError(.conflict) }
            return try change("set", value: max(0, min(100, current + (action == "up" ? 5 : -5))), settings: settings)
        default: throw HTTPError(.notFound)
        }
        return state(settings: settings)
    }
}
