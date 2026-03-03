// ActiveShiftOverlay.swift
// Findsiter
//
// Floating action circle that appears during an active babysitting shift.
// Shows the counterpart's profile photo inside a progress ring that
// counts down and turns red on overtime. Draggable, tappable, and long-pressable.

import SwiftUI

struct ActiveShiftOverlay: View {

    @Environment(ShiftManager.self) private var shiftManager
    @Environment(\.layoutDirection) var layoutDirection

    var onTap: () -> Void = {}
    var onRequestCancel: () -> Void = {}
    var onEndShift: () -> Void = {}
    var onHide: () -> Void = {}

    // MARK: - Drag State

    @State private var position: CGPoint = .zero
    @State private var dragOffset: CGSize = .zero
    @State private var hasSetInitialPosition = false
    @State private var appeared = false

    // MARK: - Constants

    private let circleSize: CGFloat = 64
    private let ringLineWidth: CGFloat = 4
    private let totalSize: CGFloat = 72 // circle + ring padding

    var body: some View {
        GeometryReader { geo in
            let safeArea = geo.safeAreaInsets

            ZStack {
                // Only show when a shift is active
                if shiftManager.isActive {
                    shiftCircle
                        .contextMenu {
                            contextMenuContent
                        }
                        .position(
                            x: position.x + (layoutDirection == .rightToLeft ? -dragOffset.width : dragOffset.width),
                            y: position.y + dragOffset.height
                        )
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    dragOffset = value.translation
                                }
                                .onEnded { value in
                                    // Commit the drag (handling RTL inversion)
                                    let activeTranslationWidth = layoutDirection == .rightToLeft ? -value.translation.width : value.translation.width

                                    var newX = position.x + activeTranslationWidth
                                    var newY = position.y + value.translation.height

                                    // Clamp to safe area
                                    let halfSize = totalSize / 2
                                    let minX = halfSize
                                    let maxX = geo.size.width - halfSize
                                    let minY = safeArea.top + halfSize
                                    let maxY = geo.size.height - safeArea.bottom - halfSize

                                    newX = min(max(newX, minX), maxX)
                                    newY = min(max(newY, minY), maxY)

                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                                        let snapX = newX < geo.size.width / 2
                                            ? halfSize + 8
                                            : geo.size.width - halfSize - 8
                                        position = CGPoint(x: snapX, y: newY)
                                        dragOffset = .zero
                                    }
                                }
                        )
                        .onTapGesture {
                            onTap()
                        }
                        .onAppear {
                            if !hasSetInitialPosition {
                                // Start offscreen (left edge) for slide-in
                                position = CGPoint(
                                    x: -(totalSize / 2),
                                    y: geo.size.height - safeArea.bottom - totalSize / 2 - 80
                                )
                                hasSetInitialPosition = true

                                // Slide in after a short delay
                                withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.15)) {
                                    position = CGPoint(
                                        x: totalSize / 2 + 8,
                                        y: geo.size.height - safeArea.bottom - totalSize / 2 - 80
                                    )
                                    appeared = true
                                }
                            }
                        }
                        .opacity(appeared ? 1 : 0.3)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: shiftManager.isActive)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(shiftManager.isActive)
    }

    // MARK: - Context Menu

    @ViewBuilder
    private var contextMenuContent: some View {
        // Tap to open detail (always available)
        Button {
            onTap()
        } label: {
            Label("פרטי תיאום", systemImage: "info.circle")
        }

        Divider()

        if shiftManager.currentUserRole == .parent {
            // Parent side: request cancellation
            Button(role: .destructive) {
                onRequestCancel()
            } label: {
                Label("בקשה לסיום מוקדם", systemImage: "hand.raised.fill")
            }
        } else {
            // Sitter side: end shift
            Button(role: .destructive) {
                onEndShift()
            } label: {
                Label("סיום משמרת", systemImage: "stop.circle.fill")
            }
        }

        Divider()

        // Hide overlay (both roles)
        Button {
            onHide()
        } label: {
            Label("הסתר עיגול", systemImage: "eye.slash")
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var shiftCircle: some View {
        VStack(spacing: 4) {
            ZStack {
                // Background track ring
                Circle()
                    .stroke(Color.fsTertiaryFill, lineWidth: ringLineWidth)
                    .frame(width: circleSize + ringLineWidth, height: circleSize + ringLineWidth)

                // Animated progress ring — fills 0→1 over the shift, stays full (1.0) during overtime
                Circle()
                    .trim(from: 0, to: shiftManager.progress)
                    .stroke(
                        ringColor,
                        style: StrokeStyle(lineWidth: ringLineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: circleSize + ringLineWidth, height: circleSize + ringLineWidth)
                    .animation(.linear(duration: 1), value: shiftManager.progress)

                // Profile image
                profileImage
                    .frame(width: circleSize, height: circleSize)
                    .clipShape(Circle())
            }

            // Time label — shows elapsed normally, switches to overtime when over
            if shiftManager.isOvertime {
                HStack(spacing: 2) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8))
                    Text(shiftManager.overtimeFormatted)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.fsDestructive, in: Capsule())
            } else {
                Text(shiftManager.elapsedFormatted)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.fsLabel)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .fsShadow(.elevated)
    }

    private var ringColor: Color {
        if shiftManager.isOvertime {
            return Color.fsDestructive
        }
        let fraction = shiftManager.progress
        // Green when plenty of time → Orange getting close → Red almost done
        if fraction < 0.7 {
            return Color.fsSuccess    // Less than 70% elapsed — plenty of time
        } else if fraction < 0.9 {
            return Color.fsWarning    // 70–90% elapsed — getting close
        } else {
            return Color.fsDestructive // 90%+ elapsed — almost done
        }
    }

    @ViewBuilder
    private var profileImage: some View {
        if let url = shiftManager.counterpartImageURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                case .failure:
                    placeholderImage
                case .empty:
                    ProgressView()
                @unknown default:
                    placeholderImage
                }
            }
        } else {
            placeholderImage
        }
    }

    private var placeholderImage: some View {
        AvatarPlaceholder(size: 48)
    }
}

#Preview {
    @Previewable @State var sm = ShiftManager.shared

    ZStack {
        Color.fsBackground.ignoresSafeArea()
        Text("Main Content")
    }
    .overlay {
        ActiveShiftOverlay {
            print("Tapped!")
        }
        .environment(sm)
    }
}
