import CoreAudio
import Foundation

/// Routes everything macOS plays on one output device through the limiter.
///
/// A process tap (public, macOS 14.2+) copies the mix that apps send to the
/// device and mutes the original while it is read. A private aggregate device
/// combines that tap with the real output, and an IO callback writes the
/// boosted mix to it. Everything here belongs to this process: when it exits,
/// even with `kill -9`, macOS removes tap and aggregate and the original sound
/// comes back (measured in 0.3 s, see docs/measurements.md).
final class BoostTap {
    enum Failure: Error { case tap(OSStatus), aggregate(OSStatus), ioProc(OSStatus), start(OSStatus), noUID }

    let device: OutputDevice
    let limiter: Limiter
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let scratchCapacity = 16_384
    private let scratchL: UnsafeMutablePointer<Float>
    private let scratchR: UnsafeMutablePointer<Float>

    init(device: OutputDevice, gainDB: Double) throws {
        self.device = device
        scratchL = .allocate(capacity: scratchCapacity)
        scratchL.initialize(repeating: 0, count: scratchCapacity)
        scratchR = .allocate(capacity: scratchCapacity)
        scratchR.initialize(repeating: 0, count: scratchCapacity)

        // Everything bound for this device except this app's own sound (it plays none).
        let me = CA.processObject(for: getpid()).map { [NSNumber(value: $0)] } ?? []
        let description = CATapDescription(__excludingProcesses: me, andDeviceUID: device.uid, withStream: 0)
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.name = "Sound Boost"

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else {
            scratchL.deallocate(); scratchR.deallocate()
            throw Failure.tap(status)
        }
        let format = CA.get(tapID, CA.address(kAudioTapPropertyFormat), AudioStreamBasicDescription())
        limiter = Limiter(sampleRate: format?.mSampleRate ?? device.sampleRate ?? 48_000)
        limiter.gainDB = gainDB

        guard let tapUID = CA.string(tapID, kAudioTapPropertyUID) else {
            cleanUp()
            throw Failure.noUID
        }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Sound Boost",
            kAudioAggregateDeviceUIDKey: "local.soundboost.aggregate.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: device.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: device.uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUID]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else {
            cleanUp()
            throw Failure.aggregate(status)
        }

        let limiter = self.limiter, left = scratchL, right = scratchR, capacity = scratchCapacity
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, nil) { _, input, _, output, _ in
            BoostTap.render(input: input, output: output, limiter: limiter, left: left, right: right, capacity: capacity)
        }
        guard status == noErr else {
            cleanUp()
            throw Failure.ioProc(status)
        }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else {
            cleanUp()
            throw Failure.start(status)
        }
    }

    deinit {
        cleanUp()
        scratchL.deallocate()
        scratchR.deallocate()
    }

    func stop() { cleanUp() }

    private func cleanUp() {
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
            self.procID = nil
        }
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    /// Runs on the real-time audio thread: no allocation, no locks, no logging.
    private static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>,
                               limiter: Limiter, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
                               capacity: Int) {
        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outs = UnsafeMutableAudioBufferListPointer(output)
        guard let firstOut = outs.first, firstOut.mNumberChannels > 0 else { return }
        let outFrames = Int(firstOut.mDataByteSize) / (MemoryLayout<Float>.size * Int(firstOut.mNumberChannels))
        let frames = min(outFrames, capacity)

        // Gather the tap's stereo mix (interleaved in one buffer, or one buffer per channel).
        var gathered = 0
        if ins.count == 1, let data = ins[0].mData, ins[0].mNumberChannels > 0 {
            let channels = Int(ins[0].mNumberChannels)
            let source = data.assumingMemoryBound(to: Float.self)
            gathered = min(frames, Int(ins[0].mDataByteSize) / (MemoryLayout<Float>.size * channels))
            for f in 0..<gathered {
                left[f] = source[f * channels]
                right[f] = source[f * channels + (channels > 1 ? 1 : 0)]
            }
        } else if ins.count >= 2, let l = ins[0].mData, let r = ins[1].mData {
            gathered = min(frames, Int(ins[0].mDataByteSize) / MemoryLayout<Float>.size)
            left.update(from: l.assumingMemoryBound(to: Float.self), count: gathered)
            right.update(from: r.assumingMemoryBound(to: Float.self), count: gathered)
        }
        if gathered < frames {
            (left + gathered).update(repeating: 0, count: frames - gathered)
            (right + gathered).update(repeating: 0, count: frames - gathered)
        }
        limiter.process(left: left, right: right, count: frames)

        // Spread left and right over the device's channels.
        var channelIndex = 0
        for buffer in outs {
            guard let data = buffer.mData else { continue }
            let channels = Int(buffer.mNumberChannels)
            let target = data.assumingMemoryBound(to: Float.self)
            let bufferFrames = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * max(channels, 1)))
            for c in 0..<channels {
                let source = (channelIndex + c) % 2 == 0 ? left : right
                for f in 0..<bufferFrames { target[f * channels + c] = source[f] }
            }
            channelIndex += channels
        }
    }
}
