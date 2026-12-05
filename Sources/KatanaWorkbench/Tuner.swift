import SwiftUI
import AVFoundation
import AudioToolbox
import CoreAudio

struct TunerReading: Equatable {
    let note: String
    let octave: Int
    let cents: Int
    let frequency: Double

    static func from(frequency: Double) -> TunerReading? {
        guard frequency.isFinite, (45...1400).contains(frequency) else { return nil }
        let noteNumber = 69 + 12 * log2(frequency / 440)
        let nearest = Int(noteNumber.rounded())
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return TunerReading(note: names[(nearest % 12 + 12) % 12], octave: nearest / 12 - 1,
                            cents: Int(((noteNumber - Double(nearest)) * 100).rounded()), frequency: frequency)
    }
}

enum PitchDetector {
    static func frequency(_ samples: [Float], sampleRate: Double) -> Double? {
        guard samples.count >= 2048, sampleRate > 0 else { return nil }
        let step = max(1, Int((sampleRate / 11025).rounded()))
        let values = Swift.stride(from: 0, to: samples.count, by: step).map { Double(samples[$0]) }
        guard values.count >= 1024 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let signal = values.map { $0 - mean }
        let rms = sqrt(signal.reduce(0) { $0 + $1 * $1 } / Double(signal.count))
        guard rms > 0.002 else { return nil }
        let rate = sampleRate / Double(step)
        let minimumLag = max(2, Int(rate / 1000))
        let maximumLag = min(Int(rate / 55), signal.count / 2)
        guard minimumLag < maximumLag else { return nil }
        var difference = [Double](repeating: 0, count: maximumLag + 1)
        for lag in 1...maximumLag {
            var sum = 0.0
            for index in 0..<(signal.count - lag) {
                let delta = signal[index] - signal[index + lag]
                sum += delta * delta
            }
            difference[lag] = sum
        }
        var cumulative = 0.0
        var normalized = [Double](repeating: 1, count: maximumLag + 1)
        for lag in 1...maximumLag {
            let sum = difference[lag]
            cumulative += sum
            normalized[lag] = cumulative > 0 ? sum * Double(lag) / cumulative : 1
        }
        for lag in minimumLag..<maximumLag {
            if normalized[lag] < 0.16, normalized[lag] <= normalized[lag + 1] {
                var best = lag
                while best < maximumLag && normalized[best + 1] < normalized[best] { best += 1 }
                let left = normalized[max(1, best - 1)]
                let center = normalized[best]
                let right = normalized[min(maximumLag, best + 1)]
                let denominator = left - 2 * center + right
                let offset = abs(denominator) > 1e-12 ? 0.5 * (left - right) / denominator : 0
                return rate / (Double(best) + max(-1, min(1, offset)))
            }
        }
        return nil
    }
}

@MainActor
final class GuitarTuner: ObservableObject {
    @Published private(set) var reading: TunerReading?
    @Published private(set) var message = "Starting…"
    @Published private(set) var isListening = false
    private var queue: AudioQueueRef?
    private var lastSignal = Date.distantPast
    private var generation = 0
    nonisolated(unsafe) private var captureGeneration = 0
    nonisolated private let analysisQueue = DispatchQueue(label: "KatanaWorkbench.TunerAnalysis", qos: .userInitiated)

    func start() {
        stop()
        message = "Starting…"
        let currentGeneration = generation
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: openQueue(generation: currentGeneration)
        case .notDetermined:
            message = "Waiting for macOS audio permission…"
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
                Task { @MainActor in
                    guard let self, self.generation == currentGeneration else { return }
                    if allowed { self.openQueue(generation: currentGeneration) }
                    else { self.message = "Allow audio input in System Settings → Privacy & Security → Microphone." }
                }
            }
        default: message = "Allow audio input in System Settings → Privacy & Security → Microphone."
        }
    }

    func stop() {
        generation += 1
        captureGeneration = generation
        isListening = false
        reading = nil
        if let queue {
            AudioQueueStop(queue, true)
            AudioQueueDispose(queue, true)
            self.queue = nil
        }
    }

    private func openQueue(generation: Int) {
        guard self.generation == generation else { return }
        guard let deviceUID = Self.katanaDeviceUID() else {
            message = "Connect the Katana USB cable and turn on the amp."
            return
        }
        var format = AudioStreamBasicDescription(mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 16, mFramesPerPacket: 1, mBytesPerFrame: 16,
            mChannelsPerFrame: 4, mBitsPerChannel: 32, mReserved: 0)
        var newQueue: AudioQueueRef?
        let callback: AudioQueueInputCallback = { userData, audioQueue, buffer, _, _, _ in
            guard let userData else { return }
            let tuner = Unmanaged<GuitarTuner>.fromOpaque(userData).takeUnretainedValue()
            tuner.receive(buffer: buffer, queue: audioQueue)
        }
        let created = AudioQueueNewInput(&format, callback, Unmanaged.passUnretained(self).toOpaque(), nil, nil, 0, &newQueue)
        guard created == noErr, let newQueue else { message = "Could not open Katana audio (\(created))."; return }
        var uid: CFString = deviceUID as CFString
        let selected = withUnsafePointer(to: &uid) {
            AudioQueueSetProperty(newQueue, kAudioQueueProperty_CurrentDevice, $0, UInt32(MemoryLayout<CFString>.size))
        }
        guard selected == noErr else {
            AudioQueueDispose(newQueue, true)
            message = "Could not select Katana audio (\(selected))."
            return
        }
        for _ in 0..<3 {
            var buffer: AudioQueueBufferRef?
            let result = AudioQueueAllocateBuffer(newQueue, 8192 * 16, &buffer)
            guard result == noErr, let buffer, AudioQueueEnqueueBuffer(newQueue, buffer, 0, nil) == noErr else {
                AudioQueueDispose(newQueue, true)
                message = "Could not prepare Katana audio."
                return
            }
        }
        let started = AudioQueueStart(newQueue, nil)
        guard started == noErr else {
            AudioQueueDispose(newQueue, true)
            message = "Could not start Katana audio (\(started))."
            return
        }
        queue = newQueue
        captureGeneration = generation
        lastSignal = .distantPast
        isListening = true
        message = "Play one string"
    }

    nonisolated private func receive(buffer: AudioQueueBufferRef, queue: AudioQueueRef) {
        let generation = captureGeneration
        if buffer.pointee.mAudioDataByteSize > 0 {
            let frames = Int(buffer.pointee.mAudioDataByteSize) / 16
            let data = buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self)
            if frames >= 2048 {
                let dryLeft = (0..<frames).map { data[$0 * 4 + 2] }
                let dryRight = (0..<frames).map { data[$0 * 4 + 3] }
                analysisQueue.async { [weak self] in
                    let leftRMS = dryLeft.reduce(0.0) { $0 + Double($1 * $1) }
                    let rightRMS = dryRight.reduce(0.0) { $0 + Double($1 * $1) }
                    let frequency = PitchDetector.frequency(leftRMS >= rightRMS ? dryLeft : dryRight, sampleRate: 44100)
                    Task { @MainActor [weak self] in self?.update(frequency: frequency, generation: generation) }
                }
            }
        }
        AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
    }

    private func update(frequency: Double?, generation: Int) {
        guard self.generation == generation else { return }
        if let frequency, let newReading = TunerReading.from(frequency: frequency) {
            reading = newReading
            lastSignal = Date()
            message = abs(newReading.cents) <= 5 ? "In tune" : (newReading.cents < 0 ? "Tune up" : "Tune down")
        } else if Date().timeIntervalSince(lastSignal) > 0.6 {
            reading = nil
            message = "Play one string"
        }
    }

    private static func katanaDeviceUID() -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return nil }
        for device in devices {
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<CFString>.size)
            var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(device, &nameAddress, 0, nil, &nameSize, &name) == noErr,
                  let name, (name.takeUnretainedValue() as String).localizedCaseInsensitiveContains("KATANA") else { continue }
            var uid: Unmanaged<CFString>?
            var uidSize = UInt32(MemoryLayout<CFString>.size)
            var uidAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(device, &uidAddress, 0, nil, &uidSize, &uid) == noErr,
               let uid { return uid.takeUnretainedValue() as String }
        }
        return nil
    }
}

struct TunerPopover: View {
    @ObservedObject var connection: AmpConnection
    let showConnection: () -> Void
    @StateObject private var tuner = GuitarTuner()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Guitar tuner").font(.headline)
                Spacer()
                Text("A = 440 Hz").font(.caption).foregroundStyle(.secondary)
            }
            Text("Katana USB · dry guitar signal").font(.caption).foregroundStyle(.secondary)
            if let reading = tuner.reading {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(reading.note).font(.system(size: 52, weight: .bold, design: .rounded))
                    Text("\(reading.octave)").font(.title2).foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f Hz", reading.frequency)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                GeometryReader { geometry in
                    ZStack {
                        Capsule().fill(.quaternary).frame(height: 5)
                        Capsule().fill(abs(reading.cents) <= 5 ? .green : .orange)
                            .frame(width: 4, height: 24)
                            .offset(x: CGFloat(reading.cents) / 50 * (geometry.size.width / 2 - 3))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 28)
                HStack {
                    Text("♭ −50")
                    Spacer()
                    Text("\(reading.cents > 0 ? "+" : "")\(reading.cents) cents").fontWeight(.semibold)
                    Spacer()
                    Text("+50 ♯")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            } else {
                Text("—").font(.system(size: 52, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer().frame(height: 32)
            }
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: abs(tuner.reading?.cents ?? 100) <= 5 ? "checkmark.circle.fill" : "waveform")
                Text(tuner.message)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(abs(tuner.reading?.cents ?? 100) <= 5 ? .green : .secondary)
            .font(.callout)
            if connection.currentName == nil {
                Button("Open Connection") { showConnection() }
                    .controlSize(.small)
            }
        }
        .padding(18)
        .frame(width: 320)
        .onAppear { tuner.start() }
        .onDisappear { tuner.stop() }
    }
}
