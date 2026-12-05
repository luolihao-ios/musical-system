import SwiftUI

@MainActor
struct CassettePlayerVisual: View {
    @Bindable var model: NowPlayingModel
    var onLongPressArtwork: (() -> Void)? = nil
    @State private var baseAngle: Double = 0
    @State private var spinStartDate: Date?

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 30.0,
                paused: !model.isRecordRotating
            )
        ) { context in
            let elapsed = (model.isRecordRotating ? spinStartDate : nil)
                .map { max(0, context.date.timeIntervalSince($0)) } ?? 0
            let angle = (baseAngle + elapsed * 36).truncatingRemainder(dividingBy: 360)
            cassetteShell(spoolAngle: angle)
        }
        .onAppear {
            if model.isRecordRotating && spinStartDate == nil {
                spinStartDate = .now
            }
        }
        .onChange(of: model.isRecordRotating) { _, rotating in
            if rotating {
                spinStartDate = .now
            } else {
                if let start = spinStartDate {
                    baseAngle = (baseAngle + max(0, Date().timeIntervalSince(start)) * 36)
                        .truncatingRemainder(dividingBy: 360)
                }
                spinStartDate = nil
            }
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.45) {
            onLongPressArtwork?()
        }
        .aspectRatio(1.42, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("磁带机")
    }

    private func cassetteShell(spoolAngle: Double) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.22, green: 0.23, blue: 0.26),
                            Color(red: 0.13, green: 0.14, blue: 0.16)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 1.5)
                }
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)

            VStack(spacing: 12) {
                HStack {
                    screwDot
                    Spacer()
                    Text("AIYUE C-90 · PRO DECK")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    screwDot
                }

                // 标签区与旋转磁带窗
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        ArtworkView(path: model.state.currentTrack?.artworkReference, cornerRadius: 6)
                            .frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.state.currentTrack?.title ?? String(localized: "未在播放"))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(red: 0.14, green: 0.14, blue: 0.16))
                                .lineLimit(1)
                            Text(model.state.currentTrack?.artist ?? "AiYue City")
                                .font(.caption2)
                                .foregroundStyle(Color(red: 0.36, green: 0.36, blue: 0.40))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Circle()
                            .fill(model.state.isPlaying ? Color.green : PlayerTheme.accent.opacity(0.45))
                            .frame(width: 8, height: 8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.96, green: 0.93, blue: 0.86), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 18) {
                        spoolWheel(angle: spoolAngle)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.black.opacity(0.65))
                            .frame(height: 22)
                            .overlay {
                                Capsule()
                                    .fill(PlayerTheme.accent.opacity(0.85))
                                    .frame(width: max(18, CGFloat(model.progress) * 76), height: 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 6)
                            }
                        spoolWheel(angle: spoolAngle)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.horizontal, 16)

                // 底部梯形卡带窗槽装饰
                HStack(spacing: 24) {
                    screwDot
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.black.opacity(0.55))
                        .frame(width: 88, height: 12)
                    screwDot
                }
            }
            .padding(14)
        }
    }

    private func spoolWheel(angle: Double) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.92))
                .frame(width: 36, height: 36)
            Circle()
                .stroke(Color.black.opacity(0.35), lineWidth: 2)
                .frame(width: 24, height: 24)
            ForEach(0..<3, id: \.self) { notch in
                Rectangle()
                    .fill(Color.black.opacity(0.65))
                    .frame(width: 3, height: 9)
                    .offset(y: -8)
                    .rotationEffect(.degrees(Double(notch) * 120 + angle))
            }
            Circle()
                .fill(Color(red: 0.18, green: 0.18, blue: 0.22))
                .frame(width: 10, height: 10)
        }
    }

    private var screwDot: some View {
        Circle()
            .fill(Color.white.opacity(0.25))
            .frame(width: 8, height: 8)
    }
}
