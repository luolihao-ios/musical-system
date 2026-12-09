import SwiftUI

struct PlayerAppearanceSheet: View {
    @Binding var visualMode: PlayerVisualMode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("选择播放页外观，随时可切换")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)

                PlayerSkinCardsRow(visualMode: $visualMode) {
                    dismiss()
                }
                .padding(.horizontal, 20)

                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .navigationTitle("播放器外观")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.fraction(0.42), .medium])
        .presentationDragIndicator(.visible)
    }
}

@MainActor
struct PlayerSkinCardsRow: View {
    @Binding var visualMode: PlayerVisualMode
    var onSelect: (() -> Void)? = nil
    @Bindable var proStore: ProEntitlementStore = .shared
    @State private var showPaywall = false

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(PlayerVisualMode.allCases) { mode in
                    let isLocked = mode.requiresPro && !proStore.isPro
                    let selected = visualMode == mode && !isLocked
                    Button {
                        if isLocked {
                            showPaywall = true
                            return
                        }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            visualMode = mode
                        }
                        onSelect?()
                    } label: {
                        VStack(spacing: 10) {
                            previewGraphic(for: mode)
                                .frame(width: 96, height: 112)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(selected ? PlayerTheme.accent : Color.clear, lineWidth: 2.5)
                                }
                                .overlay(alignment: .topTrailing) {
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.body)
                                            .foregroundStyle(PlayerTheme.accent)
                                            .background(Color.white, in: Circle())
                                            .padding(6)
                                    } else if isLocked {
                                        Text("PRO")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(PlayerTheme.accent, in: Capsule())
                                            .padding(6)
                                    }
                                }

                            Text(mode.title)
                                .font(.caption.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? PlayerTheme.accent : .primary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("player.skin.\(mode.rawValue)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(highlightedFeature: .premiumSkins, store: proStore)
        }
    }

    @ViewBuilder
    private func previewGraphic(for mode: PlayerVisualMode) -> some View {
        switch mode {
        case .cover:
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.indigo, PlayerTheme.accent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 58, height: 58)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                Capsule()
                    .fill(Color.secondary.opacity(0.3))
                    .frame(width: 54, height: 4)
            }
        case .vinyl:
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.94, green: 0.62, blue: 0.38),
                                Color(red: 0.97, green: 0.77, blue: 0.60),
                                Color(red: 0.99, green: 0.92, blue: 0.86)
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 34
                        )
                    )
                    .frame(width: 66, height: 66)
                    .overlay {
                        Circle().stroke(Color.white.opacity(0.45), lineWidth: 0.8).padding(7)
                    }
                    .overlay {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.25, green: 0.34, blue: 0.42), Color(red: 0.88, green: 0.56, blue: 0.30)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 35, height: 35)
                            .overlay {
                                Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.8)
                            }
                    }
                    .offset(x: -5)
                Path { path in
                    path.move(to: CGPoint(x: 75, y: 26))
                    path.addQuadCurve(to: CGPoint(x: 56, y: 78), control: CGPoint(x: 72, y: 58))
                }
                .stroke(Color(white: 0.78), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                Circle()
                    .fill(Color(red: 0.99, green: 0.94, blue: 0.90))
                    .frame(width: 11, height: 11)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .position(x: 75, y: 26)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Color(red: 0.99, green: 0.94, blue: 0.90))
                    .frame(width: 8, height: 12)
                    .rotationEffect(.degrees(38))
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                    .position(x: 54, y: 80)
            }
        case .classic:
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(red: 0.90, green: 0.95, blue: 0.92))
                    .frame(width: 44, height: 30)
                    .overlay {
                        RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.25), lineWidth: 1)
                    }
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 38, height: 38)
                        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    Circle()
                        .fill(Color.gray.opacity(0.35))
                        .frame(width: 14, height: 14)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(red: 0.80, green: 0.82, blue: 0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .cassette:
            VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(red: 0.96, green: 0.93, blue: 0.86))
                    .frame(width: 56, height: 14)
                HStack(spacing: 12) {
                    Circle().fill(.white).frame(width: 16, height: 16)
                    Circle().fill(.white).frame(width: 16, height: 16)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(10)
            .background(Color(red: 0.20, green: 0.21, blue: 0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
