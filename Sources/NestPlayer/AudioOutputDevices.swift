import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isBluetooth: Bool

    /// Prefer an exact name and reject ambiguity rather than selecting the wrong speaker.
    static func matching(_ name: String, in devices: [Self]) throws -> Self {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw AudioOutputSelectionError.unavailable(name) }
        let exact = devices.filter { $0.name.caseInsensitiveCompare(query) == .orderedSame }
        let matches = exact.isEmpty ? devices.filter { $0.name.localizedCaseInsensitiveContains(query) } : exact
        guard matches.count == 1 else {
            if matches.isEmpty { throw AudioOutputSelectionError.unavailable(query) }
            throw AudioOutputSelectionError.ambiguous(query)
        }
        return matches[0]
    }

    static func available() -> [Self] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                mScope: kAudioObjectPropertyScopeGlobal,
                                                mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { device in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                      mScope: kAudioDevicePropertyScopeOutput,
                                                      mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            guard scalar(device, kAudioDevicePropertyDeviceIsAlive) != 0,
                  AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr, streamSize > 0,
                  let uid = string(device, kAudioDevicePropertyDeviceUID), !uid.isEmpty,
                  let name = string(device, kAudioObjectPropertyName) else { return nil }
            let transport = scalar(device, kAudioDevicePropertyTransportType)
            return Self(id: uid, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        isBluetooth: transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)
        }.sorted {
            if $0.isBluetooth != $1.isBluetooth { return $0.isBluetooth }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    static func defaultOutputUID() -> String? {
        let device = scalar(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        return device == 0 ? nil : string(device, kAudioDevicePropertyDeviceUID)
    }

    private static func scalar(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    private static func string(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

enum AudioOutputSelectionError: LocalizedError {
    case unavailable(String), ambiguous(String)
    var errorDescription: String? {
        switch self {
        case .unavailable(let name): "\(name) is not connected. Choose an output from Audio output."
        case .ambiguous(let name): "More than one output matches \(name). Choose a device from Audio output."
        }
    }
}

/// The callback only announces changes; the UI re-reads the connected outputs.
final class AudioOutputMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.htlin.nest-player.audio-devices")
    private let listener: AudioObjectPropertyListenerBlock

    init(changed: @escaping @Sendable () -> Void) {
        listener = { _, _ in changed() }
        var address = Self.address
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
    }

    deinit {
        var address = Self.address
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
    }

    private static var address: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
