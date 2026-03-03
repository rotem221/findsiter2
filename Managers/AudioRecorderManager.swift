// AudioRecorderManager.swift
// Findsiter
//
// Manages voice recording using AVAudioRecorder and preview playback
// using AVAudioPlayer. Provides metering data for waveform animation.
// One instance per conversation (not a singleton).

import AVFoundation
import Observation
import SwiftUI

@Observable
@MainActor
final class AudioRecorderManager {

    // MARK: - State

    private(set) var isRecording = false
    private(set) var recordingDuration: TimeInterval = 0
    private(set) var meterLevel: Float = 0          // Normalized 0...1 for waveform
    private(set) var meterSamples: [Float] = []     // Rolling history for waveform bars

    private(set) var recordedFileURL: URL?
    private(set) var recordedDuration: TimeInterval = 0

    private(set) var isPlayingPreview = false
    private(set) var previewCurrentTime: TimeInterval = 0

    var hasRecordedAudio: Bool { recordedFileURL != nil }

    // MARK: - Private

    private var audioRecorder: AVAudioRecorder?
    private var audioPlayer: AVAudioPlayer?
    private var meteringTimer: Timer?
    private var durationTimer: Timer?
    private var previewTimer: Timer?

    private let maxDuration: TimeInterval = 60
    private let maxSamples = 30

    // MARK: - Recording

    func startRecording() {
        // Request permission
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard granted else {
                    print("[AudioRecorder] Microphone permission denied")
                    return
                }
                self?.beginRecording()
            }
        }
    }

    private func beginRecording() {
        // Configure audio session
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
        } catch {
            print("[AudioRecorder] Audio session error: \(error)")
            return
        }

        // Clean up any previous recording
        cleanup()

        // Create temp file
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            let recorder = try AVAudioRecorder(url: tempURL, settings: settings)
            recorder.isMeteringEnabled = true
            recorder.record()

            self.audioRecorder = recorder
            self.isRecording = true
            self.recordingDuration = 0
            self.meterSamples = []

            HapticManager.shared.impact(.medium)

            // Start metering timer (20fps)
            meteringTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.updateMetering()
                }
            }

            // Start duration timer (1 second)
            durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.recordingDuration += 1
                    if self.recordingDuration >= self.maxDuration {
                        self.stopRecording()
                    }
                }
            }
        } catch {
            print("[AudioRecorder] Failed to start recording: \(error)")
        }
    }

    private func updateMetering() {
        guard let recorder = audioRecorder, recorder.isRecording else { return }
        recorder.updateMeters()

        let power = recorder.averagePower(forChannel: 0)
        // Normalize: power ranges from -160 (silence) to 0 (max).
        // Map -50...0 → 0...1 for a usable range.
        let normalized = max(0, min(1, (power + 50) / 50))
        meterLevel = normalized

        meterSamples.append(normalized)
        if meterSamples.count > maxSamples {
            meterSamples.removeFirst()
        }
    }

    func stopRecording() {
        guard let recorder = audioRecorder, isRecording else { return }

        recorder.stop()
        meteringTimer?.invalidate()
        meteringTimer = nil
        durationTimer?.invalidate()
        durationTimer = nil

        isRecording = false
        recordedFileURL = recorder.url
        recordedDuration = recordingDuration
        audioRecorder = nil

        HapticManager.shared.impact(.medium)
    }

    func cancelRecording() {
        audioRecorder?.stop()
        meteringTimer?.invalidate()
        meteringTimer = nil
        durationTimer?.invalidate()
        durationTimer = nil

        // Delete temp file
        if let url = audioRecorder?.url {
            try? FileManager.default.removeItem(at: url)
        }

        audioRecorder = nil
        isRecording = false
        recordingDuration = 0
        meterLevel = 0
        meterSamples = []
        recordedFileURL = nil
        recordedDuration = 0

        HapticManager.shared.impact(.light)
    }

    // MARK: - Preview Playback

    func playPreview() {
        guard let url = recordedFileURL else { return }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            player.play()
            audioPlayer = player
            isPlayingPreview = true
            previewCurrentTime = 0

            previewTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let player = self.audioPlayer else { return }
                    if player.isPlaying {
                        self.previewCurrentTime = player.currentTime
                    } else {
                        self.isPlayingPreview = false
                        self.previewCurrentTime = 0
                        self.previewTimer?.invalidate()
                        self.previewTimer = nil
                    }
                }
            }
        } catch {
            print("[AudioRecorder] Preview playback error: \(error)")
        }
    }

    func pausePreview() {
        audioPlayer?.pause()
        isPlayingPreview = false
        previewTimer?.invalidate()
        previewTimer = nil
    }

    // MARK: - Cleanup

    func cleanup() {
        audioRecorder?.stop()
        audioPlayer?.stop()

        meteringTimer?.invalidate()
        durationTimer?.invalidate()
        previewTimer?.invalidate()
        meteringTimer = nil
        durationTimer = nil
        previewTimer = nil

        // Delete temp file
        if let url = recordedFileURL {
            try? FileManager.default.removeItem(at: url)
        }

        audioRecorder = nil
        audioPlayer = nil
        isRecording = false
        recordingDuration = 0
        meterLevel = 0
        meterSamples = []
        recordedFileURL = nil
        recordedDuration = 0
        isPlayingPreview = false
        previewCurrentTime = 0
    }
}
