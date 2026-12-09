import SwiftUI

@MainActor
struct MusicSourcesView: View {
    @Bindable var library: LibraryModel
    @Bindable var sourceStore: MusicSourceStore = .shared
    @Bindable var proStore: ProEntitlementStore = .shared
    @State private var lanDiscovery = LANDiscoveryService()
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                lanDiscoverySection
                Divider()
                sourceGridSection(title: String(localized: "音乐源"), kinds: serverSources)
                sourceGridSection(title: String(localized: "云盘音乐"), kinds: cloudSources)
                if !proStore.isPro {
                    proHintCard
                }
                supportFooter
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
        .onDisappear {
            lanDiscovery.stop()
        }
    }

    private var lanDiscoverySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("局域网发现")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Button {
                    lanDiscovery.scan()
                } label: {
                    Group {
                        if lanDiscovery.isScanning {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(sourceGreen)
                        }
                    }
                    .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("刷新局域网设备")
                .accessibilityIdentifier("sources.lan.refresh")
            }

            if !lanDiscovery.devices.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(lanDiscovery.devices) { device in
                            Button {
                                guard proStore.isPro else {
                                    showPaywall = true
                                    return
                                }
                                configTarget = MusicSourceSelection(kind: device.suggestedKind, prefilledURL: device.suggestedURL)
                            } label: {
                                Label(device.name, systemImage: device.suggestedKind.systemImage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.regularMaterial, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            } else if let statusNote = lanDiscovery.statusNote {
                Text(statusNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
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
                    Text("$9.9/月 · 直连 WebDAV、Navidrome、飞牛与 Apple Music")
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

    private var supportFooter: some View {
        HStack {
            Spacer()
            if let url = URL(string: "https://luolihao-ios.github.io/musical-system/support/") {
                Link("申请支持更多平台音乐源！", destination: url)
                    .font(.footnote)
                    .underline()
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.top, 8)
    }
}

private struct MusicSourceSelection: Identifiable {
    let kind: MusicSourceKind
    let prefilledURL: String?
    var id: String { "\(kind.rawValue)-\(prefilledURL ?? "")" }
}
