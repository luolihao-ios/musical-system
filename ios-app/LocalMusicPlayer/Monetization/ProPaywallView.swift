import StoreKit
import SwiftUI
import UIKit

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
                    subscriptionDisclosure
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
                if store.product == nil {
                    await store.loadProduct()
                }
                if !store.isPurchasing {
                    await store.refreshEntitlements()
                }
            }
        }
    }

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(
                    String(
                        format: NSLocalizedString("月度订阅 · %@/月", comment: ""),
                        store.product?.displayPrice ?? "$9.99"
                    ),
                    systemImage: "crown.fill"
                )
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(PlayerTheme.accent, in: Capsule())
                Spacer()
            }
            Text("订阅 Pro，畅听完整无损曲库与云端音乐源")
                .font(.title2.bold())
            Text("解锁全曲无损播放、全球实时电台、网盘与 NAS 云曲库、Apple Music、10 段均衡器与磁带机皮肤。")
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
                Label("爱乐之城 Pro 月度会员已生效", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(PlayerTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button("管理订阅") {
                    Task { await openManageSubscriptions() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PlayerTheme.accent)
            } else {
                Button {
                    Task {
                        if await store.purchaseSubscription() {
                            ToastCenter.shared.show(String(localized: "已开通爱乐之城 Pro 月度会员"), systemImage: "crown.fill")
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
                .accessibilityIdentifier("pro.purchase.subscription")
            }

            Button {
                Task {
                    if await store.restorePurchases() {
                        ToastCenter.shared.show(String(localized: "已恢复爱乐之城 Pro 月度会员权限"), systemImage: "checkmark.circle.fill")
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

            if store.isTestFlightPreviewAvailable {
                VStack(spacing: 8) {
                    if let sandboxNote = sandboxStatusSummary {
                        Text(sandboxNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    if let diag = store.sandboxDiagnosticLine, !diag.isEmpty {
                        Text(diag)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        let target = !store.isPro
                        store.setTestFlightPreviewPro(target)
                        ToastCenter.shared.show(
                            target ? String(localized: "已切换至 TestFlight Pro 预览模式") : String(localized: "已切回免费版预览模式"),
                            systemImage: target ? "crown.fill" : "arrow.uturn.backward.circle"
                        )
                        dismiss()
                    } label: {
                        Label(
                            store.isPro ? String(localized: "TestFlight 测试：切回免费版") : String(localized: "TestFlight 测试：立即预览 Pro 订阅版"),
                            systemImage: store.isPro ? "arrow.uturn.backward.circle" : "sparkles"
                        )
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pro.testflight.preview")

                    if store.hasActivePreviewOverride {
                        Button {
                            store.resetTestFlightPreviewOverride()
                            Task { await store.refreshEntitlements() }
                            ToastCenter.shared.show(String(localized: "已恢复跟随真实沙盒订阅状态"), systemImage: "arrow.triangle.2.circlepath")
                        } label: {
                            Text("恢复跟随真实沙盒订阅状态")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PlayerTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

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
            return String(format: NSLocalizedString("立即订阅 Pro（%@/月）", comment: ""), price)
        }
        return String(localized: "立即订阅 Pro（$9.99/月）")
    }

    private var subscriptionDisclosure: some View {
        Text(
            String(
                format: NSLocalizedString("订阅方案：爱乐之城 Pro 月度会员（1 个月自动续费，%@/月）。确认购买后将向 Apple ID 账户扣款；当前周期结束前 24 小时内自动续订，可随时在系统设置「Apple ID 订阅」中取消。", comment: ""),
                store.product?.displayPrice ?? "$9.99"
            )
        )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private var footerLinks: some View {
        HStack(spacing: 16) {
            Spacer()
            if let privacy = URL(string: "https://luolihao-ios.github.io/musical-system/privacy/") {
                Link("隐私政策", destination: privacy)
            }
            if let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                Link("使用条款", destination: terms)
            }
            if let support = URL(string: "https://luolihao-ios.github.io/musical-system/support/") {
                Link("技术支持", destination: support)
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var sandboxStatusSummary: String? {
        if store.hasActivePreviewOverride {
            return store.isPro
                ? String(localized: "当前为 TestFlight 强制预览 Pro（不会随沙盒到期自动降级）")
                : String(localized: "当前为 TestFlight 强制预览免费版（已屏蔽沙盒会员）")
        }
        guard store.hasRealSubscription else {
            return String(localized: "真实沙盒状态：当前无有效订阅")
        }
        if let exp = store.subscriptionExpirationDate {
            let formatter = DateFormatter()
            formatter.locale = Locale.current
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = "MM-dd HH:mm:ss"
            let timeText = formatter.string(from: exp)
            if store.willAutoRenew == false {
                return String(format: NSLocalizedString("真实沙盒状态：已取消续费，将于 %@ 到期自动变回免费版", comment: ""), timeText)
            }
            return String(format: NSLocalizedString("真实沙盒状态：生效中（预计 %@ 续期，取消续费后将到期）", comment: ""), timeText)
        }
        return String(localized: "真实沙盒状态：有效订阅生效中")
    }

    private func openManageSubscriptions() async {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }
        try? await AppStore.showManageSubscriptions(in: windowScene)
        await store.refreshEntitlements()
    }
}
