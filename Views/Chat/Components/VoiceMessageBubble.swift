// VoiceMessageBubble.swift
// Findsiter
//
// Bubble view for voice messages in the chat conversation.
// Shows play/pause button, waveform bars, and duration.
// Uses AVAudioPlayer for playback.

import AVFoundation
import SwiftUI

struct VoiceMessageBubble: View {
    let message: Message
    let isMine: Bool

    @State private var isPlaying = false
    @State private var currentTime: TimeInterval = 0
    @State private var duration: TimeInterval = 0
    @State private var player: AVAudioPlayer?
    @State private var playbackTimer: Timer?

    private var bubbleColor: Color {
        isMine ? Color.fsTint : Color(.systemGray5)
    }

    private var foregroundColor: Color {
        isMine ? .white : Color.fsLabel
    }

    private var secondaryColor: Color {
        isMine ? .white.opacity(0.7) : Color.fsTertiaryLabel
    }

    var body: some View {
        HStack(spacing: FSSpacing.xs) {
            // Play / Pause button
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(foregroundColor)
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(isMine ? Color.white.opacity(0.2) : Color.fsTertiaryFill)
                    )
            }

            // Waveform bars
            HStack(spacing: 2) {
                ForEach(0..<20, id: \.self) { index in
                    let height = waveformHeight(for: index)
                    let progress = duration > 0 ? currentTime / duration : 0

                    RoundedRectangle(cornerRadius: 1)
                        .fill(Double(index) / 20.0 <= progress
                              ? foregroundColor
                              : secondaryColor)
                        .frame(width: 2.5, height: height)
                }
            }
            .frame(height: 20)

            // Duration
            Text(isPlaying ? formatTime(currentTime) : (message.formattedAudioDuration))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(secondaryColor)
        }
        .padding(.horizontal, FSSpacing.sm)
        .padding(.vertical, FSSpacing.xs)
        .background(bubbleColor, in: BubbleShape(isMine: isMine))
        .onDisappear {
            stopPlayback()
        }
    }

    // MARK: - Waveform

    private func waveformHeight(for index: Int) -> CGFloat {
        // Generate a pseudo-random static waveform pattern based on index
        let patterns: [CGFloat] = [6, 10, 14, 8, 18, 12, 16, 6, 20, 10,
                                    14, 8, 18, 6, 12, 16, 10, 14, 8, 20]
        return patterns[index % patterns.count]
    }

    // MARK: - Playback

    private func togglePlayback() {
        if isPlaying {
            pausePlayback()
        } else {
            startPlayback()
        }
    }

    private func startPlayback() {
        guard let urlString = message.audioURI,
              let url = URL(string: urlString)
        else { return }

        // If we already have a player, resume
        if let existingPlayer = player, !existingPlayer.isPlaying {
            existingPlayer.play()
            isPlaying = true
            startTimer()
            return
        }

        // Download and play
        Task {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default)
                try session.setActive(true)

                let (data, _) = try await URLSession.shared.data(from: url)
                let newPlayer = try AVAudioPlayer(data: data)
                newPlayer.prepareToPlay()
                duration = newPlayer.duration
                newPlayer.play()

                player = newPlayer
                isPlaying = true
                startTimer()

                HapticManager.shared.impact(.light)
            } catch {
                print("[VoiceMessageBubble] Playback error: \(error)")
            }
        }
    }

    private func pausePlayback() {
        player?.pause()
        isPlaying = false
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    private func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    private func startTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            Task { @MainActor in
                guard let player else { return }
                if player.isPlaying {
                    currentTime = player.currentTime
                } else {
                    // Finished playing
                    isPlaying = false
                    currentTime = 0
                    playbackTimer?.invalidate()
                    playbackTimer = nil
                }
            }
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
