import CoreAudio
import Foundation

/// The default output device's volume and mute through CoreAudio, with property listeners
/// so the glyph follows changes made elsewhere (keyboard keys, Control Center).
final class AudioVolume {
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var onChange: (() -> Void)?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var listenedDevice = AudioObjectID(kAudioObjectUnknown)
    private let queue = DispatchQueue.main

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func defaultOutputDevice() -> AudioObjectID? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return err == noErr && id != kAudioObjectUnknown ? id : nil
    }

    static func deviceName(_ id: AudioObjectID) -> String? {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr, let n = name else { return nil }
        return n.takeRetainedValue() as String
    }

    /// Volume lives on the main element for most devices, or per channel (1, 2) for some.
    private static func volumeElements(_ id: AudioObjectID) -> [AudioObjectPropertyElement] {
        var main = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput)
        if AudioObjectHasProperty(id, &main) { return [kAudioObjectPropertyElementMain] }
        return [1, 2].filter { ch in
            var a = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: ch)
            return AudioObjectHasProperty(id, &a)
        }
    }

    static func volume(_ id: AudioObjectID) -> Float? {
        let elements = volumeElements(id)
        guard !elements.isEmpty else { return nil }
        var total: Float = 0
        for el in elements {
            var addr = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: el)
            var v: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v) == noErr else { return nil }
            total += v
        }
        return total / Float(elements.count)
    }

    static func canSetVolume(_ id: AudioObjectID) -> Bool {
        for el in volumeElements(id) {
            var addr = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: el)
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(id, &addr, &settable) == noErr, settable.boolValue { return true }
        }
        return false
    }

    static func setVolume(_ id: AudioObjectID, _ value: Float) {
        var v = Float32(max(0, min(1, value)))
        for el in volumeElements(id) {
            var addr = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: el)
            AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
        if v > 0, isMuted(id) == true { setMuted(id, false) }
    }

    static func isMuted(_ id: AudioObjectID) -> Bool? {
        var addr = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(id, &addr) else { return nil }
        var m: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &m) == noErr else { return nil }
        return m != 0
    }

    static func setMuted(_ id: AudioObjectID, _ muted: Bool) {
        var addr = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(id, &addr) else { return }
        var m: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    // MARK: Instance API used by the tray item

    struct State {
        var volume: Float
        var muted: Bool
        var settable: Bool
        var deviceName: String?
    }

    func state() -> State? {
        guard let id = AudioVolume.defaultOutputDevice() else { return nil }
        return State(volume: AudioVolume.volume(id) ?? 1,
                     muted: AudioVolume.isMuted(id) ?? false,
                     settable: AudioVolume.canSetVolume(id),
                     deviceName: AudioVolume.deviceName(id))
    }

    func setVolume(_ v: Float) {
        guard let id = AudioVolume.defaultOutputDevice() else { return }
        AudioVolume.setVolume(id, v)
    }

    func toggleMute() {
        guard let id = AudioVolume.defaultOutputDevice() else { return }
        AudioVolume.setMuted(id, !(AudioVolume.isMuted(id) ?? false))
    }

    func start(_ onChange: @escaping () -> Void) {
        self.onChange = onChange
        var addr = AudioVolume.address(kAudioHardwarePropertyDefaultOutputDevice)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.attachDeviceListeners()
            self?.onChange?()
        }
        deviceListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue, block)
        attachDeviceListeners()
    }

    private func deviceAddresses(_ id: AudioObjectID) -> [AudioObjectPropertyAddress] {
        var list = AudioVolume.volumeElements(id).map {
            AudioVolume.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: $0)
        }
        list.append(AudioVolume.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput))
        return list
    }

    private func attachDeviceListeners() {
        if listenedDevice != kAudioObjectUnknown, let old = volumeListener {
            for var a in deviceAddresses(listenedDevice) {
                AudioObjectRemovePropertyListenerBlock(listenedDevice, &a, queue, old)
            }
        }
        guard let id = AudioVolume.defaultOutputDevice() else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange?() }
        volumeListener = block
        listenedDevice = id
        for var a in deviceAddresses(id) where AudioObjectHasProperty(id, &a) {
            AudioObjectAddPropertyListenerBlock(id, &a, queue, block)
        }
    }
}
