import CoreAudio
import Foundation

/// The real Mac. Volume through public Core Audio properties, the boost through `BoostTap`.
public final class SystemAudio: AudioSystem {
    private var tap: BoostTap?
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    public init() {}

    deinit {
        for (object, address, block) in listeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
    }

    // MARK: Devices

    public func defaultOutput() -> OutputDevice? {
        guard let id = CA.get(CA.system, CA.address(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0)),
              id != kAudioObjectUnknown else { return nil }
        return describe(id)
    }

    public func device(withUID uid: String) -> OutputDevice? {
        CA.objects(CA.system, CA.address(kAudioHardwarePropertyDevices))
            .lazy.compactMap { self.describe($0) }
            .first { $0.uid == uid }
    }

    private func describe(_ id: AudioObjectID) -> OutputDevice? {
        guard let uid = CA.string(id, kAudioDevicePropertyDeviceUID) else { return nil }
        let name = CA.string(id, kAudioObjectPropertyName) ?? "Output"
        let transport = CA.get(id, CA.address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0
        let kind: OutputDevice.Kind
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            // The headphone jack shows up as the same built-in device with another data source.
            let source = CA.get(id, CA.address(kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput), UInt32(0))
            kind = source == 0x6864706E /* 'hdpn' */ ? .headphones : .builtInSpeakers
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: kind = .bluetooth
        case kAudioDeviceTransportTypeAirPlay: kind = .airPlay
        default: kind = .other
        }
        let rate = CA.get(id, CA.address(kAudioDevicePropertyNominalSampleRate), Float64(0))
        let latency = CA.get(id, CA.address(kAudioDevicePropertyLatency, kAudioDevicePropertyScopeOutput), UInt32(0))
        let safety = CA.get(id, CA.address(kAudioDevicePropertySafetyOffset, kAudioDevicePropertyScopeOutput), UInt32(0))
        return OutputDevice(id: id, uid: uid, name: name, kind: kind, sampleRate: rate,
                            latencyFrames: latency.map { $0 + (safety ?? 0) })
    }

    // MARK: Volume

    /// The main element if the device has one, else the first two channels.
    private func volumeElements(_ device: OutputDevice) -> [AudioObjectPropertyElement] {
        let main = CA.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain)
        if CA.has(device.id, main) { return [kAudioObjectPropertyElementMain] }
        return [1, 2].filter { CA.has(device.id, CA.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, $0)) }
    }

    public func volume(of device: OutputDevice) -> Double? {
        let values = volumeElements(device).compactMap {
            CA.get(device.id, CA.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, $0), Float32(0))
        }
        guard let loudest = values.max() else { return nil }
        return Double(loudest)
    }

    public func volumeDecibels(of device: OutputDevice) -> Double? {
        let values = volumeElements(device).compactMap {
            CA.get(device.id, CA.address(kAudioDevicePropertyVolumeDecibels, kAudioDevicePropertyScopeOutput, $0), Float32(0))
        }
        return values.max().map(Double.init)
    }

    public func isMuted(_ device: OutputDevice) -> Bool {
        let mute = CA.get(device.id, CA.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), UInt32(0))
        return mute == 1
    }

    @discardableResult
    public func setVolume(_ value: Double, on device: OutputDevice) -> Bool {
        let elements = volumeElements(device)
        guard !elements.isEmpty else { return false }
        let scalar = Float32(min(max(value, 0), 1))
        return elements.map {
            CA.set(device.id, CA.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, $0), scalar)
        }.allSatisfy { $0 }
    }

    // MARK: Boost

    public func requestCaptureAccess(_ done: @escaping (Bool) -> Void) {
        CapturePermission.request(done)
    }

    public var boostedDevice: OutputDevice? { tap?.device }

    public func startBoost(on device: OutputDevice, gainDB: Double) -> Bool {
        if let tap, tap.device.uid == device.uid {
            tap.limiter.gainDB = gainDB
            return true
        }
        stopBoost()
        do {
            tap = try BoostTap(device: device, gainDB: gainDB)
            return true
        } catch {
            NSLog("SoundBoost: could not start the boost on %@: %@", device.name, "\(error)")
            return false
        }
    }

    public func setBoostGain(_ gainDB: Double) {
        tap?.limiter.gainDB = gainDB
    }

    public func stopBoost() {
        tap?.stop()
        tap = nil
    }

    public func takeMeters() -> LimiterMeters? {
        tap?.limiter.takeMeters()
    }

    /// Taps and aggregate devices this process can see. Private ones are visible
    /// only to the process that made them, which is what the self-test needs.
    public func ownAudioObjects() -> (taps: Int, devices: Int) {
        (CA.objects(CA.system, CA.address(kAudioHardwarePropertyTapList)).count,
         CA.objects(CA.system, CA.address(kAudioHardwarePropertyDevices)).count)
    }

    // MARK: Change notifications

    /// Calls `handler` on the main queue when the default output, or the volume
    /// or mute of any device, changes.
    public func observeChanges(_ handler: @escaping () -> Void) {
        // A new default output needs its own volume listeners.
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.observeDevice(handler)
            handler()
        }
        let systemAddresses = [
            CA.address(kAudioHardwarePropertyDefaultOutputDevice),
            CA.address(kAudioHardwarePropertyDevices),
        ]
        for address in systemAddresses {
            var address = address
            if AudioObjectAddPropertyListenerBlock(CA.system, &address, .main, block) == noErr {
                listeners.append((CA.system, address, block))
            }
        }
        observeDevice(handler)
    }

    private var observedDevice: AudioObjectID?

    /// Volume listeners follow the current default output.
    private func observeDevice(_ handler: @escaping () -> Void) {
        guard let device = defaultOutput(), device.id != observedDevice else { return }
        listeners.removeAll { entry in
            guard entry.0 == observedDevice else { return false }
            var address = entry.1
            AudioObjectRemovePropertyListenerBlock(entry.0, &address, .main, entry.2)
            return true
        }
        observedDevice = device.id
        let block: AudioObjectPropertyListenerBlock = { _, _ in handler() }
        var addresses = [CA.address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)]
        addresses += volumeElements(device).map {
            CA.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, $0)
        }
        for address in addresses where CA.has(device.id, address) {
            var address = address
            if AudioObjectAddPropertyListenerBlock(device.id, &address, .main, block) == noErr {
                listeners.append((device.id, address, block))
            }
        }
    }
}
