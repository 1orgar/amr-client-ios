import Accelerate
#if os(iOS)
import AVFAudio
#endif
import Foundation
import Observation

/// Pure Accelerate `vDSP` 8192-point Hann-windowed FFT & 31-band ISO 1/3-octave pink-noise analyzer
/// matching `AMRMac` `RoomAcousticService` and `26-room-acoustic-measurement.js`.
public enum RoomAcousticDSPAnalyzer {
    public static let fftSize: Int = 8192
    public static let log2FFTSize: vDSP_Length = 13

    /// Standard Harman-style gentle room target curve (`+3.2 dB` sub-bass shelf tapering above `1.2 kHz`).
    public static func defaultHarmanTargetCurveDB(bandsHz: [Double] = RoomAcousticState.iso31BandsHz) -> [Double] {
        bandsHz.map { f in
            if f <= 55.0 { return 3.2 }
            if f < 180.0 {
                let t = log10(f / 55.0) / log10(180.0 / 55.0)
                return 3.2 * (1.0 - t)
            }
            if f <= 1200.0 { return 0.0 }
            let oct = log2(f / 1200.0)
            return max(-3.0, -0.65 * oct)
        }
    }

    private static let cachedHannWindow: [Float] = {
        var w = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&w, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        return w
    }()

    /// Computes pink-noise-weighted linear power across the 31 ISO 1/3-octave bands (`20 Hz ... 20 kHz`)
    /// from an 8192-sample mono PCM buffer using Accelerate `vDSP`.
    public static func computeISO31BandPinkWeightedPowers(
        samples: [Float],
        sampleRate: Double,
        bandsHz: [Double] = RoomAcousticState.iso31BandsHz
    ) -> [Double]? {
        guard samples.count >= fftSize, sampleRate >= 8000 else { return nil }
        let n = fftSize
        let halfN = n / 2

        guard let fftSetup = vDSP_create_fftsetup(log2FFTSize, FFTRadix(kFFTRadix2)) else {
            return nil
        }
        defer { vDSP_destroy_fftsetup(fftSetup) }

        var windowed = [Float](repeating: 0, count: n)
        samples.withUnsafeBufferPointer { ptr in
            vDSP_vmul(ptr.baseAddress!, 1, cachedHannWindow, 1, &windowed, 1, vDSP_Length(n))
        }

        var realPart = [Float](repeating: 0, count: halfN)
        var imagPart = [Float](repeating: 0, count: halfN)
        var magSq = [Float](repeating: 0, count: halfN)

        realPart.withUnsafeMutableBufferPointer { rBuf in
            imagPart.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                windowed.withUnsafeBytes { rawBytes in
                    let cPtr = rawBytes.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(cPtr.baseAddress!, 2, &split, 1, vDSP_Length(halfN))
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2FFTSize, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magSq, 1, vDSP_Length(halfN))
            }
        }
        magSq[0] = 0

        let binHz = sampleRate / Double(n)
        let sixthOct = pow(2.0, 1.0 / 6.0)
        var powers = [Double](repeating: 1e-18, count: bandsHz.count)

        for (bIdx, fc) in bandsHz.enumerated() {
            let fLow = fc / sixthOct
            let fHigh = fc * sixthOct
            let kLow = max(1, Int(floor(fLow / binHz)))
            let kHigh = min(halfN - 1, Int(ceil(fHigh / binHz)))
            guard kLow <= kHigh else { continue }

            var sumPower = 0.0
            var weightSum = 0.0
            for k in kLow...kHigh {
                let fk = Double(k) * binHz
                let binLo = fk - 0.5 * binHz
                let binHi = fk + 0.5 * binHz
                let overlap = max(0.0, min(fHigh, binHi) - max(fLow, binLo)) / binHz
                let w = max(0.15, overlap)
                sumPower += Double(magSq[k]) * w
                weightSum += w
            }
            let expectedBins = max(0.5, (fHigh - fLow) / binHz)
            let bandPower = (sumPower / max(1e-9, weightSum)) * expectedBins
            powers[bIdx] = max(1e-18, bandPower)
        }
        return powers
    }

    /// Converts 31 linear band powers into midrange-referenced dB (`250 Hz ... 2 kHz` = `0 dB`) for live display.
    public static func normalizeRelativeCurveDB(
        powers: [Double],
        applyMEMSPreviewCompensation: Bool = true,
        bandsHz: [Double] = RoomAcousticState.iso31BandsHz
    ) -> [Double] {
        let rawDB = powers.map { 10.0 * log10(max(1e-18, $0)) }
        guard rawDB.count == bandsHz.count, !rawDB.isEmpty else { return rawDB }
        let midSlice: ArraySlice<Double> = rawDB.count > 11
            ? rawDB[11...min(20, rawDB.count - 1)]
            : rawDB[...]
        let midRef = midSlice.isEmpty ? 0.0 : (midSlice.reduce(0, +) / Double(midSlice.count))

        return rawDB.enumerated().map { idx, val in
            let f = bandsHz[idx]
            let comp = (applyMEMSPreviewCompensation && f < 55.0)
                ? min(5.5, 1.8 * log2(55.0 / max(20.0, f)))
                : 0.0
            return (val - midRef) + comp
        }
    }
}

/// Fixed-capacity ring collector feeding `AVAudioEngine` microphone tap buffers into 8192-sample frames
/// without heap reallocations or `O(N)` shifts on CoreAudio's real-time input tap thread.
final class AudioSampleRingCollector: @unchecked Sendable {
    private static let capacity = RoomAcousticDSPAnalyzer.fftSize * 3
    private let lock = NSLock()
    private var ring = [Float](repeating: 0, count: AudioSampleRingCollector.capacity)
    private var writeIndex: Int = 0
    private var validCount: Int = 0
    private var sampleRate: Double = 48000

    func append(channelSamples: UnsafePointer<Float>, count: Int, sampleRate: Double) {
        guard count > 0 else { return }
        let cap = Self.capacity
        let copyLen = min(count, cap)
        let srcOffset = count - copyLen
        lock.lock()
        self.sampleRate = sampleRate
        for i in 0..<copyLen {
            ring[writeIndex] = channelSamples[srcOffset + i]
            writeIndex += 1
            if writeIndex >= cap { writeIndex = 0 }
        }
        validCount = min(cap, validCount + copyLen)
        lock.unlock()
    }

    func latestWindow() -> (samples: [Float], sampleRate: Double)? {
        let win = RoomAcousticDSPAnalyzer.fftSize
        let cap = Self.capacity
        lock.lock()
        defer { lock.unlock() }
        guard validCount >= win else { return nil }
        var out = [Float](repeating: 0, count: win)
        var idx = (writeIndex - win + cap) % cap
        for i in 0..<win {
            out[i] = ring[idx]
            idx += 1
            if idx >= cap { idx = 0 }
        }
        return (out, sampleRate)
    }

    func reset() {
        lock.lock()
        writeIndex = 0
        validCount = 0
        lock.unlock()
    }
}

#if os(iOS)
/// Live `@MainActor` coordinator for iPhone / iPad Room Auto-PEQ microphone calibration.
@MainActor
@Observable
public final class RoomMicrophoneCalibrator {
    public enum Phase: Equatable, Sendable {
        case idle
        case requestingPermission
        case warmingUp(progress: Double)
        case averaging(progress: Double, remainingSeconds: Double)
        case submitting
        case failed(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var liveMeasuredCurveDB: [Double]?
    public private(set) var isExternalUSBMic: Bool = false

    private var audioEngine: AVAudioEngine?
    private let collector = AudioSampleRingCollector()
    private var captureTask: Task<Void, Never>?
    private var sessionTeardownTask: Task<Void, Never>?

    public init() {}

    public var isRunning: Bool {
        switch phase {
        case .requestingPermission, .warmingUp, .averaging, .submitting:
            return true
        default:
            return false
        }
    }

    public func startCalibration(using session: AMRSessionStore, customProfileName: String? = nil) {
        guard !isRunning else { return }
        captureTask?.cancel()
        captureTask = Task { [weak self] in
            await self?.runCalibrationFlow(session: session, customProfileName: customProfileName)
        }
    }

    public func cancelCalibration(using session: AMRSessionStore) {
        captureTask?.cancel()
        captureTask = nil
        teardownAudioEngine(restoringSessionFor: session)
        liveMeasuredCurveDB = nil
        phase = .idle
        Task {
            await session.stopRoomTestSignal()
        }
    }

    private func runCalibrationFlow(session: AMRSessionStore, customProfileName: String?) async {
        // Demo Mode simulated live sweep so App Store reviewers can test Room Auto-PEQ without a Mac speaker!
        if session.isDemoMode {
            await runSimulatedDemoSweep(session: session, customProfileName: customProfileName)
            return
        }

        // Wait for any previous AVAudioSession deactivation to finish before activating `.record`.
        if let pendingTeardown = sessionTeardownTask {
            await pendingTeardown.value
        }
        guard !Task.isCancelled else {
            phase = .idle
            return
        }

        phase = .requestingPermission
        let granted = await AVAudioApplication.requestRecordPermission()
        guard !Task.isCancelled else {
            phase = .idle
            return
        }
        guard granted else {
            phase = .failed(
                AMRLocalization.string(
                    "room.mic_denied",
                    en: "Microphone permission is required for Room Auto-PEQ calibration.",
                    ru: "Для калибровки Room Auto-PEQ необходим доступ к микрофону."
                )
            )
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: [.allowBluetoothHFP])
            try audioSession.setPreferredSampleRate(48_000)
            try audioSession.setActive(true, options: [])
            isExternalUSBMic = audioSession.currentRoute.inputs.contains { $0.portType == .usbAudio }

            collector.reset()
            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                teardownAudioEngine(restoringSessionFor: session)
                phase = .failed(
                    AMRLocalization.string(
                        "room.mic_unavailable",
                        en: "Microphone input is unavailable.",
                        ru: "Вход микрофона недоступен."
                    )
                )
                return
            }

            let ring = self.collector
            Self.installMicrophoneTap(on: inputNode, format: format, ring: ring)
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
        } catch {
            teardownAudioEngine(restoringSessionFor: session)
            phase = .failed(error.localizedDescription)
            return
        }

        // Start calibrated pink noise on Mac
        await session.startRoomTestSignal(duration: 12.0)
        guard !Task.isCancelled else {
            await session.stopRoomTestSignal()
            teardownAudioEngine(restoringSessionFor: session)
            liveMeasuredCurveDB = nil
            phase = .idle
            return
        }

        let warmupDuration = 1.5
        let totalDuration = 8.0
        let startedAt = ContinuousClock.now
        var bandPowerSums = [Double](repeating: 0.0, count: RoomAcousticState.iso31BandsHz.count)
        var accumulatedFrames = 0

        while !Task.isCancelled {
            let elapsedDuration = ContinuousClock.now - startedAt
            let elapsed = Double(elapsedDuration.components.seconds) + Double(elapsedDuration.components.attoseconds) * 1e-18
            let progress = min(1.0, max(0.0, elapsed / totalDuration))

            if elapsed < warmupDuration {
                phase = .warmingUp(progress: progress)
            } else {
                if let window = collector.latestWindow(),
                   let instantPowers = await Task.detached(priority: .userInitiated, operation: {
                       RoomAcousticDSPAnalyzer.computeISO31BandPinkWeightedPowers(
                           samples: window.samples,
                           sampleRate: window.sampleRate
                       )
                   }).value {
                    for i in bandPowerSums.indices {
                        bandPowerSums[i] += instantPowers[i]
                    }
                    accumulatedFrames += 1
                    liveMeasuredCurveDB = RoomAcousticDSPAnalyzer.normalizeRelativeCurveDB(
                        powers: instantPowers,
                        applyMEMSPreviewCompensation: !isExternalUSBMic
                    )
                }
                let remaining = max(0.0, totalDuration - elapsed)
                phase = .averaging(progress: progress, remainingSeconds: remaining)
            }

            if elapsed >= totalDuration {
                break
            }
            try? await Task.sleep(for: .milliseconds(85))
        }

        await session.stopRoomTestSignal()
        teardownAudioEngine(restoringSessionFor: session)

        guard !Task.isCancelled else {
            liveMeasuredCurveDB = nil
            phase = .idle
            return
        }

        guard accumulatedFrames > 0 else {
            liveMeasuredCurveDB = nil
            phase = .failed(
                AMRLocalization.string(
                    "room.no_frames",
                    en: "No acoustic signal captured from microphone.",
                    ru: "Не удалось получить аудиосигнал с микрофона."
                )
            )
            return
        }

        phase = .submitting
        let meanPowers = bandPowerSums.map { $0 / Double(accumulatedFrames) }
        let rawBandsDB = meanPowers.map { 10.0 * log10(max(1e-18, $0)) }
        let profileName = Self.makeDefaultProfileName(session: session, custom: customProfileName)

        let ok = await session.submitRoomMeasurement(
            name: profileName,
            bandsDB: rawBandsDB,
            memsCompensation: !isExternalUSBMic
        )
        liveMeasuredCurveDB = nil
        phase = ok ? .idle : .failed(
            AMRLocalization.string(
                "room.submit_failed",
                en: "Could not save room profile on Mac.",
                ru: "Не удалось сохранить профиль АЧХ на Mac."
            )
        )
    }

    private func runSimulatedDemoSweep(session: AMRSessionStore, customProfileName: String?) async {
        await session.startRoomTestSignal(duration: 8.0)
        let totalSteps = 32
        for step in 0...totalSteps {
            if Task.isCancelled { break }
            let progress = Double(step) / Double(totalSteps)
            if progress < 0.22 {
                phase = .warmingUp(progress: progress)
            } else {
                let rem = max(0, (1.0 - progress) * 4.5)
                phase = .averaging(progress: progress, remainingSeconds: rem)
                let simulated = RoomAcousticState.iso31BandsHz.enumerated().map { idx, f -> Double in
                    let modePeak = 6.2 * exp(-pow((log2(f / 63.0)) / 0.35, 2))
                    let dip = -3.4 * exp(-pow((log2(f / 160.0)) / 0.4, 2))
                    let hfTilt = f > 2000 ? -0.7 * log2(f / 2000.0) : 0
                    let jitter = sin(Double(step) * 0.6 + Double(idx) * 0.5) * 0.45 * (1.0 - progress * 0.5)
                    return modePeak + dip + hfTilt + jitter
                }
                liveMeasuredCurveDB = simulated
            }
            try? await Task.sleep(for: .milliseconds(90))
        }
        await session.stopRoomTestSignal()
        guard !Task.isCancelled else {
            liveMeasuredCurveDB = nil
            phase = .idle
            return
        }
        phase = .submitting
        let finalBands = liveMeasuredCurveDB ?? Array(repeating: 0.0, count: 31)
        let name = Self.makeDefaultProfileName(session: session, custom: customProfileName)
        _ = await session.submitRoomMeasurement(name: name, bandsDB: finalBands, memsCompensation: false)
        liveMeasuredCurveDB = nil
        phase = .idle
    }

    static func makeDefaultProfileName(session: AMRSessionStore, custom: String?) -> String {
        if let custom, !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return custom.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let outName = session.playerStatus.audioDeviceName
            ?? session.dspSettings?.outputDeviceName
            ?? AMRLocalization.string("room.default_label", en: "Listening Room", ru: "Комната")
        return "\(outName) (\(formatter.string(from: Date())))"
    }

    nonisolated private static func installMicrophoneTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        ring: AudioSampleRingCollector
    ) {
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            guard let channelData = buffer.floatChannelData?[0] else { return }
            ring.append(
                channelSamples: channelData,
                count: Int(buffer.frameLength),
                sampleRate: buffer.format.sampleRate
            )
        }
    }

    private func teardownAudioEngine(restoringSessionFor session: AMRSessionStore? = nil) {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        let previousTeardown = sessionTeardownTask
        sessionTeardownTask = Task.detached(priority: .utility) {
            if let previousTeardown {
                await previousTeardown.value
            }
            let audioSession = AVAudioSession.sharedInstance()
            try? audioSession.setActive(false, options: [.notifyOthersOnDeactivation])
            // Crucial: clear `.record` category so `AMRRemoteMediaController` can re-acquire `.playback` Now Playing!
            if audioSession.category == .record || audioSession.category == .playAndRecord {
                try? audioSession.setCategory(.ambient, mode: .default, options: [])
            }
            if let session {
                await MainActor.run {
                    session.onSystemMediaSyncRequested?(session)
                }
            }
        }
    }
}
#endif
