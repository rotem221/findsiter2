// VoiceRecordingBar.swift
// Findsiter
//
// Recording UI that replaces the input bar while recording.
// Shows waveform animation, duration timer, and controls.
// After stopping, shows a preview with play/send/cancel.

import SwiftUI

struct VoiceRecordingBar: View {
    let recorder: AudioRecorderManager
    /// When true, Send button is disabled to prevent double-send.
    var isSending: Bool = false
    /// Called when user taps Send; bar passes the recorded file URL and duration at tap time.
    let onSend: (URL, TimeInterval) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()

            if recorder.isRecording {
                recordingState
            } else if recorder.hasRecordedAudio {
                previewState
            }
        }
        .background(Color.fsBackground)
    }

    // MARK: - Recording State

    private var recordingState: some View {
        HStack(spacing: FSSpacing.sm) {
            // Cancel button
            Button {
                recorder.cancelRecording()
                onCancel()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.fsSecondaryLabel)
            }

            // Waveform
            waveformView
                .frame(maxWidth: .infinity)

            // Duration
            Text(formatDuration(recorder.recordingDuration))
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(Color.fsDestructive)

            // Recording indicator dot
            Circle()
                .fill(Color.fsDestructive)
                .frame(width: 8, height: 8)
                .opacity(recorder.recordingDuration.truncatingRemainder(dividingBy: 2) < 1 ? 1 : 0.3)
                .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: recorder.recordingDuration)

            // Stop button
            Button {
                recorder.stopRecording()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.fsDestructive)
            }
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xs)
    }

    // MARK: - Preview State (after recording)

    private var previewState: some View {
        HStack(spacing: FSSpacing.sm) {
            // Delete recording
            Button {
                recorder.cleanup()
                onCancel()
            } label: {
                Image(systemName: "trash.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.fsDestructive)
            }

            // Play / Pause
            Button {
                if recorder.isPlayingPreview {
                    recorder.pausePreview()
                } else {
                    recorder.playPreview()
                }
            } label: {
                Image(systemName: recorder.isPlayingPreview ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.fsTint)
            }

            // Static waveform (from recorded samples)
            staticWaveform
                .frame(maxWidth: .infinity)

            // Duration
            Text(formatDuration(recorder.recordedDuration))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Color.fsSecondaryLabel)

            // Send button — pass URL and duration from this view so they're captured at tap time
            Button {
                guard !isSending, let url = recorder.recordedFileURL else { return }
                let duration = recorder.recordedDuration
                onSend(url, duration)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(isSending ? Color.fsTertiaryLabel : Color.fsTint)
            }
            .buttonStyle(.plain)
            .disabled(isSending)
        }
        .padding(.horizontal, FSSpacing.md)
        .padding(.vertical, FSSpacing.xs)
    }

    // MARK: - Waveform Views

    private var waveformView: some View {
        HStack(spacing: 2) {
            ForEach(0..<30, id: \.self) { index in
                let level: Float = index < recorder.meterSamples.count
                    ? recorder.meterSamples[index]
                    : 0.05

                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.fsTint)
                    .frame(width: 3, height: CGFloat(max(3, level * 24)))
                    .animation(.easeOut(duration: 0.1), value: level)
            }
        }
        .frame(height: 24)
    }

    private var staticWaveform: some View {
        HStack(spacing: 2) {
            let samples = recorder.meterSamples
            let displaySamples: [Float] = {
                if samples.isEmpty { return Array(repeating: 0.1, count: 30) }
                // Resample to 30 bars
                if samples.count <= 30 { return samples + Array(repeating: 0.05, count: 30 - samples.count) }
                let step = Double(samples.count) / 30.0
                return (0..<30).map { i in samples[min(Int(Double(i) * step), samples.count - 1)] }
            }()

            ForEach(0..<displaySamples.count, id: \.self) { index in
                let progress = recorder.recordedDuration > 0
                    ? recorder.previewCurrentTime / recorder.recordedDuration
                    : 0

                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Double(index) / Double(displaySamples.count) <= progress
                          ? Color.fsTint
                          : Color.fsTertiaryLabel)
                    .frame(width: 3, height: CGFloat(max(3, displaySamples[index] * 24)))
            }
        }
        .frame(height: 24)
    }

    // MARK: - Helpers

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
