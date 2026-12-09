import Foundation
import Observation
import StoreKit

extension Notification.Name {
    static let proEntitlementChanged = Notification.Name("aiyue.pro.entitlement.changed")
}

enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case fullCatalog
    case cloudSources
    case equalizer
    case premiumSkins
    case lyricsPro
    case libraryPro

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullCatalog: String(localized: "完整无损在线曲库与实时电台")
        case .cloudSources: String(localized: "网盘、NAS 云曲库与 Apple Music")
        case .equalizer: String(localized: "10 段均衡器与倍速")
        case .premiumSkins: String(localized: "复古磁带机与自定义主题色")
        case .lyricsPro: String(localized: "双语歌词、字号与歌词卡片分享")
        case .libraryPro: String(localized: "无限歌单与自定义定时关闭")
        }
    }

    var subtitle: String {
        switch self {
        case .fullCatalog: String(localized: "只接入全曲可完整播放歌曲，集成 Audius 免费全曲与 Radio Browser 全球实时电台")
        case .cloudSources: String(localized: "直连 WebDAV / AList、Navidrome、Subsonic、Emby、飞牛、Jellyfin、Google Drive 与 MusicKit")
        case .equalizer: String(localized: "内置流行/摇滚/人声等 7 套预设，支持 0.5x–2.0x 变速不变调")
        case .premiumSkins: String(localized: "解锁拟物磁带机播放器皮肤与 5 套精选主题强调色")
        case .lyricsPro: String(localized: "双语译文同屏、四档歌词字号切换与高清海报卡片分享")
        case .libraryPro: String(localized: "突破 3 个自建歌单限制，支持 1–180 分钟任意定时")
        }
    }

    var systemImage: String {
        switch self {
        case .fullCatalog: "hifispeaker.2.fill"
        case .cloudSources: "externaldrive.connected.to.line.below"
        case .equalizer: "slider.vertical.3"
        case .premiumSkins: "recordingtape"
        case .lyricsPro: "text.quote"
        case .libraryPro: "infinity"
        }
    }
}

@MainActor
@Observable
final class ProEntitlementStore {
    static let shared = ProEntitlementStore()
    static let monthlySubscriptionProductID = "com.luolihao.musicalsystem.pro.monthly"
    static let freeCustomPlaylistLimit = 3
    /// Flip to `false` before formal App Store Review submission.
    static let enablesTestFlightPreviewToggle = true
    nonisolated static let proCacheKey = "monetization.pro.subscription.active"
    nonisolated static let previewProKey = "monetization.pro.testflight.preview"

    nonisolated static var isSandboxEnvironment: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    nonisolated static var cachedIsPro: Bool {
        UserDefaults.standard.bool(forKey: proCacheKey)
    }

    private(set) var isPro: Bool
    private(set) var isPreviewProEnabled: Bool
    private(set) var product: Product?
    private(set) var isLoadingProduct = false
    private(set) var isPurchasing = false
    private(set) var statusMessage: String?
    private(set) var lastProductLoadError: String?

    var isTestFlightPreviewAvailable: Bool {
        Self.enablesTestFlightPreviewToggle && Self.isSandboxEnvironment && !hasFixedOverride
    }

    private let defaults: UserDefaults
    private let hasFixedOverride: Bool
    private var hasStoreKitEntitlement = false
    private var isStarted = false
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, isProOverride: Bool? = nil) {
        self.defaults = defaults
        if let isProOverride {
            self.hasFixedOverride = true
            self.isPreviewProEnabled = false
            self.isPro = isProOverride
        } else {
            self.hasFixedOverride = false
            let preview = defaults.bool(forKey: Self.previewProKey)
            self.isPreviewProEnabled = preview
            let cached = defaults.bool(forKey: Self.proCacheKey)
            self.isPro = cached || (Self.enablesTestFlightPreviewToggle && Self.isSandboxEnvironment && preview)
        }
    }

    isolated deinit {
        updatesTask?.cancel()
    }

    func start() {
        guard !isStarted, !hasFixedOverride else { return }
        isStarted = true
        updatesTask = Task { [weak self] in
            for await verification in Transaction.updates {
                guard let self else { break }
                if case .verified(let transaction) = verification,
                   transaction.productID == Self.monthlySubscriptionProductID {
                    self.applyEntitlement(Self.isTransactionActive(transaction))
                    await transaction.finish()
                }
            }
        }
        Task { [weak self] in
            await self?.loadProduct()
            await self?.refreshEntitlements()
        }
    }

    nonisolated static func isTransactionActive(_ transaction: Transaction, now: Date = .now) -> Bool {
        guard transaction.revocationDate == nil else { return false }
        if let expirationDate = transaction.expirationDate {
            return expirationDate > now
        }
        return true
    }

    func canUse(_ feature: ProFeature) -> Bool {
        _ = feature
        return isPro
    }

    func applyEntitlement(_ unlocked: Bool) {
        let changed = isPro != unlocked
        isPro = unlocked
        if !hasFixedOverride {
            defaults.set(unlocked, forKey: Self.proCacheKey)
        }
        if changed {
            NotificationCenter.default.post(name: .proEntitlementChanged, object: nil)
        }
    }

    func setTestFlightPreviewPro(_ enabled: Bool) {
        guard isTestFlightPreviewAvailable else { return }
        isPreviewProEnabled = enabled
        defaults.set(enabled, forKey: Self.previewProKey)
        applyEntitlement(hasStoreKitEntitlement || enabled)
    }

    func loadProduct() async {
        guard !isLoadingProduct else { return }
        isLoadingProduct = true
        lastProductLoadError = nil
        defer { isLoadingProduct = false }
        do {
            let products = try await Product.products(for: [Self.monthlySubscriptionProductID])
            product = products.first
        } catch {
            lastProductLoadError = error.localizedDescription
            statusMessage = error.localizedDescription
        }
    }

    func refreshEntitlements() async {
        guard !hasFixedOverride else { return }
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.monthlySubscriptionProductID,
               Self.isTransactionActive(transaction) {
                unlocked = true
                break
            }
        }
        hasStoreKitEntitlement = unlocked
        applyEntitlement(unlocked || (isTestFlightPreviewAvailable && isPreviewProEnabled))
    }

    @discardableResult
    func purchaseSubscription() async -> Bool {
        guard !isPurchasing else { return false }
        statusMessage = nil
        if product == nil {
            await loadProduct()
        }
        guard let product else {
            let region = await Storefront.current?.countryCode ?? "?"
            let sk1Detail = await StoreKit1ProductProbe.probe(productID: Self.monthlySubscriptionProductID)
            let base = String(
                format: NSLocalizedString("订阅商品暂未就绪（商店地区：%@），请确认 App Store 已登录美区账号或稍后重试", comment: ""),
                region
            )
            let detail = [lastProductLoadError, sk1Detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " | ")
            if !detail.isEmpty {
                statusMessage = "\(base)\n\(detail)"
            } else {
                statusMessage = base
            }
            return false
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    applyEntitlement(Self.isTransactionActive(transaction))
                    await transaction.finish()
                    statusMessage = String(localized: "已开通爱乐之城 Pro 月度会员")
                    return true
                case .unverified:
                    statusMessage = String(localized: "购买凭证校验失败，请重试")
                    return false
                }
            case .userCancelled:
                return false
            case .pending:
                statusMessage = String(localized: "订阅正在等待系统确认，完成后将自动生效")
                return false
            @unknown default:
                return false
            }
        } catch {
            statusMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func restorePurchases() async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        statusMessage = nil
        defer { isPurchasing = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = isPro
                ? String(localized: "已恢复爱乐之城 Pro 月度会员权限")
                : String(localized: "未查询到当前账号的有效订阅")
            return isPro
        } catch {
            statusMessage = error.localizedDescription
            return false
        }
    }
}

@MainActor
private final class StoreKit1ProductProbe: NSObject, SKProductsRequestDelegate {
    private var continuation: CheckedContinuation<String?, Never>?
    private var request: SKProductsRequest?
    private var selfRetain: StoreKit1ProductProbe?

    static func probe(productID: String) async -> String? {
        await withCheckedContinuation { continuation in
            let probe = StoreKit1ProductProbe()
            probe.continuation = continuation
            probe.selfRetain = probe
            let req = SKProductsRequest(productIdentifiers: [productID])
            req.delegate = probe
            probe.request = req
            req.start()
        }
    }

    nonisolated func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        let count = response.products.count
        let invalid = response.invalidProductIdentifiers.joined(separator: ",")
        Task { @MainActor in
            self.finish("SK1 products=\(count) invalid=[\(invalid)]")
        }
    }

    nonisolated func request(_ request: SKRequest, didFailWithError error: Error) {
        let desc = error.localizedDescription
        Task { @MainActor in
            self.finish("SK1 error=\(desc)")
        }
    }

    private func finish(_ message: String?) {
        continuation?.resume(returning: message)
        continuation = nil
        request?.delegate = nil
        request = nil
        selfRetain = nil
    }
}
