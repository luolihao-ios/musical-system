import SwiftUI

enum PlayerAccentPalette: String, CaseIterable, Identifiable, Sendable {
    case teal
    case indigo
    case amber
    case crimson
    case ocean

    static let storageKey = "player.accentPalette"

    var id: String { rawValue }

    var requiresPro: Bool { self != .teal }

    var title: LocalizedStringKey {
        switch self {
        case .teal: "翡翠青"
        case .indigo: "星夜紫"
        case .amber: "琥珀金"
        case .crimson: "绛红莓"
        case .ocean: "深海蓝"
        }
    }

    var color: Color {
        switch self {
        case .teal: Color(red: 0.00, green: 0.54, blue: 0.51)
        case .indigo: Color(red: 0.36, green: 0.32, blue: 0.85)
        case .amber: Color(red: 0.85, green: 0.50, blue: 0.12)
        case .crimson: Color(red: 0.82, green: 0.22, blue: 0.35)
        case .ocean: Color(red: 0.12, green: 0.45, blue: 0.84)
        }
    }

    static func resolved(rawValue: String?, isPro: Bool) -> PlayerAccentPalette {
        guard let rawValue, let candidate = PlayerAccentPalette(rawValue: rawValue) else {
            return .teal
        }
        if candidate.requiresPro && !isPro {
            return .teal
        }
        return candidate
    }
}

enum PlayerTheme {
    static let background = Color(red: 0.055, green: 0.05, blue: 0.07)
    static let panel = Color(red: 0.10, green: 0.09, blue: 0.12)
    static var accent: Color {
        let raw = UserDefaults.standard.string(forKey: PlayerAccentPalette.storageKey)
        return PlayerAccentPalette.resolved(rawValue: raw, isPro: ProEntitlementStore.cachedIsPro).color
    }
    static let muted = Color(red: 0.60, green: 0.57, blue: 0.62)
}

enum PlayerAppearance: String, CaseIterable, Identifiable {
    case gradient, light, dark
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .gradient: "渐变"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

enum PlayerVisualMode: String, CaseIterable, Identifiable {
    case cover, vinyl, classic, cassette
    var id: String { rawValue }
    var requiresPro: Bool { self == .cassette }
    var title: LocalizedStringKey {
        switch self {
        case .cover: "封面"
        case .vinyl: "黑胶"
        case .classic: "iPod"
        case .cassette: "磁带机"
        }
    }
}

struct RefreshBackdrop: View {
    @AppStorage("player.appearance") private var appearance = PlayerAppearance.gradient

    var body: some View {
        Group {
            switch appearance {
            case .gradient:
                LinearGradient(colors: [
                    Color(red: 0.82, green: 0.91, blue: 1),
                    Color(red: 0.93, green: 0.90, blue: 0.99),
                    Color(red: 0.99, green: 0.93, blue: 0.94)
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .light, .dark:
                Color(uiColor: .systemGroupedBackground)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

@MainActor
struct PlayerPersonalizationView: View {
    @AppStorage("player.appearance") private var appearance = PlayerAppearance.gradient
    @AppStorage("player.visualMode") private var visualMode = PlayerVisualMode.cover
    @AppStorage(PlayerAccentPalette.storageKey) private var accentRaw = PlayerAccentPalette.teal.rawValue
    @Bindable var proStore: ProEntitlementStore = .shared
    @State private var showPaywall = false

    var body: some View {
        Form {
            Section("界面主题") {
                Picker("界面主题", selection: $appearance) {
                    ForEach(PlayerAppearance.allCases) { item in Text(item.title).tag(item) }
                }
                .pickerStyle(.segmented)
            }
            Section("主题强调色") {
                ForEach(PlayerAccentPalette.allCases) { palette in
                    let active = PlayerAccentPalette.resolved(rawValue: accentRaw, isPro: proStore.isPro) == palette
                    Button {
                        if palette.requiresPro && !proStore.isPro {
                            showPaywall = true
                            return
                        }
                        accentRaw = palette.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(palette.color)
                                .frame(width: 24, height: 24)
                            Text(palette.title)
                                .foregroundStyle(.primary)
                            if palette.requiresPro && !proStore.isPro {
                                Text("PRO")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(PlayerTheme.accent, in: Capsule())
                            }
                            Spacer()
                            if active {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(palette.color)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Section("播放器外观") {
                PlayerSkinCardsRow(visualMode: $visualMode)
                    .padding(.vertical, 6)
            }
        }
        .navigationTitle("主题与个性化")
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(highlightedFeature: .premiumSkins, store: proStore)
        }
    }
}
