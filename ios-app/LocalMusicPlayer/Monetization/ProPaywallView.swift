import StoreKit
import SwiftUI

@MainActor
struct ProPaywallView: View {
    var highlightedFeature: ProFeature? = nil
    @Bindable var store: ProEntitlementStore = .shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heroHeader
                    featuresList
                    purchaseSection
                    footerLinks
                }
                .padding(20)
            }
            .background(RefreshBackdrop())
            .navigationTitle("爱乐之城 Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await store.loadProduct()
                await store.refreshEntitlements()
            }
        }
    }

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("终身买断 · 无自动续费", systemImage: "crown.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(PlayerTheme.accent, in: Capsule())
                Spacer()
            }
            Text("一次买断，永久解锁全部专业播放器功能")
                .font(.title2.bold())
            Text("涵盖专业音频均衡器、拟物磁带机皮肤与主题配色、双语歌词卡片及无限本地歌单管理工具。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var featuresList: some View {
        VStack(spacing: 12) {
            ForEach(ProFeature.allCases) { feature in
                let isHighlighted = highlightedFeature == feature
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: feature.systemImage)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isHighlighted ? .white : PlayerTheme.accent)
                        .frame(width: 42, height: 42)
                        .background(
                            isHighlighted ? AnyShapeStyle(PlayerTheme.accent) : AnyShapeStyle(PlayerTheme.accent.opacity(0.14)),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(feature.title)
                            .font(.headline)
                        Text(feature.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(PlayerTheme.accent, lineWidth: 1.5)
                    }
                }
            }
        }
    }

    private var purchaseSection: some View {
        VStack(spacing: 12) {
            if store.isPro {
                Label("已解锁爱乐之城 Pro 终身版", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(PlayerTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Button {
                    Task {
                        if await store.purchaseLifetime() {
                            ToastCenter.shared.show(String(localized: "已解锁爱乐之城 Pro 终身版"), systemImage: "crown.fill")
                            dismiss()
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if store.isPurchasing {
                            ProgressView().tint(.white)
                        }
                        Text(ctaTitle)
                            .font(.headline)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(PlayerTheme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(store.isPurchasing)
                .accessibilityIdentifier("pro.purchase.lifetime")
            }

            Button {
                Task {
                    if await store.restorePurchases() {
                        ToastCenter.shared.show(String(localized: "已恢复爱乐之城 Pro 终身版权限"), systemImage: "checkmark.circle.fill")
                        dismiss()
                    }
                }
            } label: {
                Text("恢复购买")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PlayerTheme.accent)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .disabled(store.isPurchasing)
            .accessibilityIdentifier("pro.restore")

            if let message = store.statusMessage, !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var ctaTitle: String {
        if let price = store.product?.displayPrice {
            return String(format: NSLocalizedString("立即终身买断（%@）", comment: ""), price)
        }
        return String(localized: "立即终身买断")
    }

    private var footerLinks: some View {
        HStack(spacing: 18) {
            Spacer()
            if let privacy = URL(string: "https://luolihao-ios.github.io/musical-system/privacy/") {
                Link("隐私政策", destination: privacy)
            }
            if let support = URL(string: "https://luolihao-ios.github.io/musical-system/support/") {
                Link("技术支持", destination: support)
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
