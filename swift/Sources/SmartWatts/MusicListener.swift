import CoreAudio
import Foundation
import os
import TuyaKit

/// Listens to whatever the Mac is playing (a Core Audio tap, not the microphone) and reports
/// beats. Audio is analysed in memory and dropped, never stored or sent. Without the
/// System Audio Recording permission macOS delivers silence, so there are simply no beats.
final class MusicListener: @unchecked Sendable {
    private static let log = Logger(subsystem: "dev.smartwatts.menubar", category: "music")
    private let queue = DispatchQueue(label: "smartwatts.music", qos: .userInteractive)
    private let lock = NSLock()
    private var beatPending = false
    private var lastBeat = Date.distantPast

    // Touched on `queue` only.
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var stopped = false

    /// True once per beat.
    func takeBeat() -> Bool {
        lock.withLock { defer { beatPending = false }; return beatPending }
    }

    var hearsMusic: Bool { lock.withLock { Date().timeIntervalSince(lastBeat) < 4 } }

    func start() {
        guard #available(macOS 14.2, *) else { return }
        // Off the main thread: the first start can wait on the permission prompt.
        queue.async { [self] in
            guard !stopped else { return }
            do { try open() } catch {
                Self.log.error("can't listen for music: \(String(describing: error), privacy: .public)")
                close()
            }
        }
    }

    func stop() {
        queue.async { [self] in stopped = true; close() }
    }

    private struct AudioError: Error, CustomStringConvertible {
        let step: String, status: OSStatus
        var description: String { "\(step) failed (\(status))" }
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw AudioError(step: step, status: status) }
    }

    @available(macOS 14.2, *)
    private func open() throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "SmartWatts music"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "create tap")

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format), "read format")

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "SmartWatts music",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device), "create device")

        var detector = BeatDetector(sampleRate: format.mSampleRate)
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { [weak self] _, input, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let buffer = buffers.first, let data = buffer.mData else { return }
            let channels = max(Int(buffer.mNumberChannels), 1)
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let samples = data.assumingMemoryBound(to: Float.self)
            for i in stride(from: 0, to: count, by: channels) where detector.process(samples[i]) {
                self?.gotBeat()
            }
        }, "attach reader")
        try check(AudioDeviceStart(device, proc), "start")
    }

    private func gotBeat() {
        lock.withLock { beatPending = true; lastBeat = Date() }
    }

    private func close() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
            self.proc = nil
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device); device = AudioObjectID(kAudioObjectUnknown) }
        if tap != kAudioObjectUnknown {
            if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tap) }
            tap = AudioObjectID(kAudioObjectUnknown)
        }
    }
}
