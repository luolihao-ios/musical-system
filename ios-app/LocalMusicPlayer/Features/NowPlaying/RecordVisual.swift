import SwiftUI

/// 透明彩色黑胶唱盘主体（圆盘颜色渐变由封面主色主导，内圆封面比例按参考图 53% 呈现）。
struct VinylDiscView: View {
    let artworkPath: String?
    let palette: VinylColorPalette
    var rotationAngle: Double = 0
    var isGlowing: Bool = false
    var reduceMotion: Bool = false

    private static let coverRatio: CGFloat = 0.53

    var body: some View {
        GeometryReader { geometry in
            let discSize = min(geometry.size.width, geometry.size.height)
            let coverSize = discSize * Self.coverRatio

            ZStack {
                // 柔和外圈氛围光晕，随封面主色变化
                Circle()
                    .fill(palette.glow.color.opacity(0.32))
                    .blur(radius: reduceMotion ? discSize * 0.045 : discSize * 0.075)
                    .scaleEffect(isGlowing && !reduceMotion ? 1.03 : 0.98)
                    .animation(.easeInOut(duration: 0.6), value: isGlowing)

                // 透明彩色黑胶外盘（径向主色渐变 + 乳白柔和边缘）
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: palette.core.color.opacity(0.96), location: 0.48),
                                .init(color: palette.core.color.opacity(0.90), location: 0.62),
                                .init(color: palette.mid.color.opacity(0.82), location: 0.78),
                                .init(color: palette.outer.color.opacity(0.68), location: 0.91),
                                .init(color: palette.rim.color.opacity(0.42), location: 0.98),
                                .init(color: Color.white.opacity(0.22), location: 1.0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: discSize * 0.5
                        )
                    )
                    .shadow(color: palette.core.color.opacity(0.22), radius: 18, x: 0, y: 10)
                    .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 5)

                // 随唱片一同旋转的细密纹路与居中圆形专辑封面
                ZStack {
                    VinylGroovesLayer(
                        coverRatio: Self.coverRatio,
                        grooveDark: palette.grooveDark.color
                    )

                    ArtworkView(path: artworkPath, cornerRadius: coverSize * 0.5)
                        .frame(width: coverSize, height: coverSize)
                        .clipShape(Circle())
                        .overlay {
                            Circle()
                                .stroke(Color.white.opacity(0.45), lineWidth: 1.2)
                        }
                        .shadow(color: palette.grooveDark.color.opacity(0.18), radius: 6, y: 2)
                }
                .rotationEffect(.degrees(rotationAngle))

                // 固定光源的对角线珠光高光（不随唱片旋转，还原亚克力彩胶质感）
                Circle()
                    .fill(
                        AngularGradient(
                            stops: [
                                .init(color: .white.opacity(0.02), location: 0.00),
                                .init(color: .white.opacity(0.36), location: 0.11),
                                .init(color: .white.opacity(0.06), location: 0.25),
                                .init(color: .clear, location: 0.42),
                                .init(color: .white.opacity(0.04), location: 0.50),
                                .init(color: .white.opacity(0.32), location: 0.62),
                                .init(color: .white.opacity(0.05), location: 0.76),
                                .init(color: .clear, location: 0.92),
                                .init(color: .white.opacity(0.02), location: 1.00)
                            ],
                            center: .center,
                            angle: .degrees(-55)
                        )
                    )
                    .mask {
                        ZStack {
                            Circle().fill(.white)
                            Circle()
                                .frame(width: coverSize, height: coverSize)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                    .allowsHitTesting(false)

                // 细腻外缘反光边
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.68),
                                palette.rim.color.opacity(0.28),
                                Color.white.opacity(0.55)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
                    .allowsHitTesting(false)
            }
            .frame(width: discSize, height: discSize)
            .position(x: geometry.size.width * 0.5, y: geometry.size.height * 0.5)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct VinylGroovesLayer: View {
    let coverRatio: CGFloat
    let grooveDark: Color

    var body: some View {
        Canvas { context, size in
            let diameter = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let innerRadius = diameter * (coverRatio * 0.5 + 0.015)
            let outerRadius = diameter * 0.486
            let grooveCount = 26

            for index in 0..<grooveCount {
                let progress = CGFloat(index) / CGFloat(max(1, grooveCount - 1))
                let radius = innerRadius + (outerRadius - innerRadius) * progress
                let rect = CGRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
                let isTrackGap = index == 8 || index == 17
                let isLightRing = index.isMultiple(of: 2)
                let color: Color = isTrackGap
                    ? Color.white.opacity(0.28)
                    : (isLightRing ? Color.white.opacity(0.18) : grooveDark.opacity(0.075))
                let lineWidth: CGFloat = isTrackGap ? 1.15 : 0.65
                context.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: lineWidth)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 留声机右侧弧形金属唱臂：播放时轻落唱片纹路，暂停与切歌（含自动切歌）时平滑外摆至旁侧。
struct VinylTonearm: View {
    var isPlaying: Bool = true
    var trackID: String? = nil
    var palette: VinylColorPalette = NowPlayingArtworkTheme.fallback.vinylPalette
    var reduceMotion: Bool = false

    @State private var isLiftedForTrackChange = false
    @State private var liftResetTask: Task<Void, Never>?

    private var isEngaged: Bool {
        isPlaying && !isLiftedForTrackChange
    }

    /// 播放时 0° 轻贴外圈彩胶纹路；暂停或切歌时逆时针外摆 -21° 离开唱片边缘。
    static func targetAngle(isPlaying: Bool, isLiftedForTrackChange: Bool) -> Double {
        (isPlaying && !isLiftedForTrackChange) ? 0 : -21
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let scale = min(width, height) / 300.0
            let pivot = CGPoint(x: width * 0.875, y: height * 0.145)
            let cartridge = CGPoint(x: width * 0.595, y: height * 0.805)
            let control1 = CGPoint(x: width * 0.835, y: height * 0.425)
            let control2 = CGPoint(x: width * 0.775, y: height * 0.675)

            let rodPath = Path { path in
                path.move(to: CGPoint(x: pivot.x - 1.5 * scale, y: pivot.y + 12 * scale))
                path.addCurve(to: cartridge, control1: control1, control2: control2)
            }

            let angle = Self.targetAngle(
                isPlaying: isPlaying,
                isLiftedForTrackChange: isLiftedForTrackChange
            )

            ZStack {
                // 1. 顶部配重尾杆
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.tonearmStub.color.opacity(0.92),
                                Color.white.opacity(0.88),
                                palette.tonearmStub.color.opacity(0.75)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 7.5 * scale, height: 28 * scale)
                    .overlay {
                        Capsule().stroke(Color.white.opacity(0.65), lineWidth: 0.7 * scale)
                    }
                    .rotationEffect(.degrees(17))
                    .position(x: pivot.x + 5.5 * scale, y: pivot.y - 19 * scale)
                    .shadow(color: Color.black.opacity(0.10), radius: 3 * scale, y: 2 * scale)

                // 2. 枢轴下方衔接套筒
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.tonearmPearl.color,
                                palette.tonearmStub.color.opacity(0.75)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 8.5 * scale, height: 18 * scale)
                    .rotationEffect(.degrees(16))
                    .position(x: pivot.x - 4.5 * scale, y: pivot.y + 18 * scale)

                // 3. 弧形金属唱臂杆（带立体高光与投影）
                rodPath
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(white: 0.76),
                                Color(white: 0.90),
                                Color(white: 0.68),
                                Color(white: 0.88)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: StrokeStyle(lineWidth: 5.2 * scale, lineCap: .round)
                    )
                    .shadow(
                        color: palette.grooveDark.color.opacity(isEngaged ? 0.22 : 0.14),
                        radius: isEngaged ? 6 * scale : 10 * scale,
                        x: 4 * scale,
                        y: isEngaged ? 7 * scale : 11 * scale
                    )

                rodPath
                    .stroke(
                        Color.white.opacity(0.92),
                        style: StrokeStyle(lineWidth: 1.7 * scale, lineCap: .round)
                    )
                    .offset(x: -0.9 * scale, y: -0.4 * scale)

                // 4. 末端圆角珠光唱头
                ZStack {
                    RoundedRectangle(cornerRadius: 2.2 * scale, style: .continuous)
                        .fill(palette.tonearmPearl.color.opacity(0.92))
                        .frame(width: 7 * scale, height: 7 * scale)
                        .offset(y: 19 * scale)

                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.97),
                                    palette.tonearmPearl.color.opacity(0.96),
                                    palette.outer.color.opacity(0.55)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 22 * scale, height: 34 * scale)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                                .stroke(Color.white.opacity(0.85), lineWidth: 1.0 * scale)
                        }
                }
                .rotationEffect(.degrees(44))
                .position(x: cartridge.x - 4 * scale, y: cartridge.y + 4 * scale)
                .shadow(
                    color: palette.grooveDark.color.opacity(isEngaged ? 0.24 : 0.16),
                    radius: isEngaged ? 8 * scale : 12 * scale,
                    x: 2 * scale,
                    y: isEngaged ? 6 * scale : 10 * scale
                )

                // 5. 顶部磨砂珠光圆形转轴底座
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.98),
                                palette.tonearmPearl.color.opacity(0.96),
                                palette.outer.color.opacity(0.58)
                            ],
                            center: UnitPoint(x: 0.35, y: 0.30),
                            startRadius: 2 * scale,
                            endRadius: 22 * scale
                        )
                    )
                    .frame(width: 36 * scale, height: 36 * scale)
                    .overlay {
                        Circle()
                            .stroke(Color.white.opacity(0.85), lineWidth: 1.1 * scale)
                    }
                    .shadow(color: palette.grooveDark.color.opacity(0.18), radius: 8 * scale, y: 4 * scale)
                    .position(pivot)
            }
            .rotationEffect(
                .degrees(angle),
                anchor: UnitPoint(
                    x: pivot.x / max(1, width),
                    y: pivot.y / max(1, height)
                )
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.80),
                value: angle
            )
        }
        .onChange(of: trackID) { oldID, newID in
            guard oldID != nil, newID != nil, oldID != newID else { return }
            liftResetTask?.cancel()
            guard !reduceMotion else {
                isLiftedForTrackChange = false
                return
            }
            withAnimation(.easeInOut(duration: 0.24)) {
                isLiftedForTrackChange = true
            }
            liftResetTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.46, dampingFraction: 0.78)) {
                    isLiftedForTrackChange = false
                }
            }
        }
        .onDisappear {
            liftResetTask?.cancel()
        }
    }
}

struct RecordVisual: View {
    @Bindable var model: NowPlayingModel
    var theme: NowPlayingArtworkTheme = .fallback
    var showTonearm: Bool = false

    @State private var baseAngle: Double = 0
    @State private var spinStartDate: Date?

    private static let degreesPerSecond: Double = 18

    var body: some View {
        let palette = theme.vinylPalette
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 30.0,
                paused: !model.isRecordRotating
            )
        ) { context in
            let elapsed = (model.isRecordRotating ? spinStartDate : nil)
                .map { max(0, context.date.timeIntervalSince($0)) } ?? 0
            let displayedAngle = (baseAngle + elapsed * Self.degreesPerSecond)
                .truncatingRemainder(dividingBy: 360)

            GeometryReader { geometry in
                let size = geometry.size
                let discDiameter = showTonearm
                    ? min(size.width * 0.90, size.height * 0.96)
                    : min(size.width, size.height)
                let discCenterX = showTonearm ? size.width * 0.42 : size.width * 0.5

                ZStack {
                    VinylDiscView(
                        artworkPath: model.state.currentTrack?.artworkReference,
                        palette: palette,
                        rotationAngle: displayedAngle,
                        isGlowing: model.isRecordRotating,
                        reduceMotion: model.reduceMotion
                    )
                    .frame(width: discDiameter, height: discDiameter)
                    .position(x: discCenterX, y: size.height * 0.5)

                    if showTonearm {
                        VinylTonearm(
                            isPlaying: model.state.isPlaying,
                            trackID: model.state.currentTrack?.id,
                            palette: palette,
                            reduceMotion: model.reduceMotion
                        )
                        .allowsHitTesting(false)
                    }
                }
            }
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
                    baseAngle = (baseAngle + max(0, Date().timeIntervalSince(start)) * Self.degreesPerSecond)
                        .truncatingRemainder(dividingBy: 360)
                }
                spinStartDate = nil
            }
        }
        .aspectRatio(showTonearm ? 1.05 : 1.0, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
