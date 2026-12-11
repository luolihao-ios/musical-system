import SwiftUI

@MainActor
struct MusicSourcesView: View {
    @Bindable var library: LibraryModel
    @Bindable var sourceStore: MusicSourceStore = .shared
    @Bindable var proStore: ProEntitlementStore = .shared
    @State private var configTarget: MusicSourceSelection?
    @State private var browseKind: MusicSourceKind?
    @State private var showPaywall = false

    private let sourceGreen = Color(red: 0.24, green: 0.67, blue: 0.42)
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var serverSources: [MusicSourceKind] {
        MusicSourceKind.allCases.filter { $0.isVisibleInUI && $0.section == .musicServers }
    }

    private var cloudSources: [MusicSourceKind] {
        MusicSourceKind.allCases.filter { $0.isVisibleInUI && $0.section == .cloudDrives }
    }

    private var streamingSources: [MusicSourceKind] {
        MusicSourceKind.allCases.filter { $0.isVisibleInUI && $0.section == .streaming }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                sourceGridSection(title: String(localized: "NAS 与音乐服务器"), kinds: serverSources)
                sourceGridSection(title: String(localized: "网盘与 WebDAV"), kinds: cloudSources)
                sourceGridSection(title: String(localized: "官方流媒体曲库"), kinds: streamingSources)
                if !proStore.isPro {
                    proHintCard
                }
            }
            .frame(maxWidth: 900)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity)
        }
        .background(RefreshBackdrop())
        .navigationTitle("音乐源管理")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $configTarget) { selection in
            SourceConfigSheet(kind: selection.kind, prefilledURL: selection.prefilledURL, store: sourceStore)
        }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(highlightedFeature: .cloudSources, store: proStore)
        }
        .navigationDestination(item: $browseKind) { kind in
            SourceBrowserView(kind: kind, library: library, store: sourceStore)
        }
    }

    private func sourceGridSection(title: String, kinds: [MusicSourceKind]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title3.bold())
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(kinds) { kind in
                    sourceCard(kind)
                }
            }
        }
    }

    private func sourceCard(_ kind: MusicSourceKind) -> some View {
        let connected = sourceStore.isConnected(kind)
        return Button {
            guard proStore.isPro else {
                showPaywall = true
                return
            }
            if connected {
                browseKind = kind
            } else {
                configTarget = MusicSourceSelection(kind: kind, prefilledURL: nil)
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: kind.systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(sourceGreen)
                    .frame(width: 34, height: 34)
                    .background(sourceGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer(minLength: 0)
                Text(kind.displayName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text(sourceStore.statusText(for: kind))
                    .font(.caption2)
                    .foregroundStyle(connected ? sourceGreen : .secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if connected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(sourceGreen.opacity(0.45), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if proStore.isPro {
                Button("配置连接") {
                    configTarget = MusicSourceSelection(kind: kind, prefilledURL: nil)
                }
            }
        }
        .accessibilityIdentifier("sources.card.\(kind.rawValue)")
    }

    private var proHintCard: some View {
        Button {
            showPaywall = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "crown.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(sourceGreen, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("订阅 Pro 解锁网盘与 NAS 云曲库")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("$9.99/月 · 直连多款 NAS、网盘 WebDAV 与 Apple Music")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct MusicSourceSelection: Identifiable {
    let kind: MusicSourceKind
    let prefilledURL: String?
    var id: String { "\(kind.rawValue)-\(prefilledURL ?? "")" }
}
