import Foundation
import Observation
import StoreKit

enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case equalizer
    case premiumSkins
    case lyricsPro
    case libraryPro

    var id: String { rawValue }

    var title: String {
        switch self {
        case .equalizer: String(localized: "10 段均衡器与倍速")
        case .premiumSkins: String(localized: "复古磁带机与自定义主题色")
        case .lyricsPro: String(localized: "双语歌词、字号与歌词卡片分享")
        case .libraryPro: String(localized: "无限歌单与自定义定时关闭")
        }
    }

    var subtitle: String {
        switch self {
        case .equalizer: String(localized: "内置流行/摇滚/人声等 7 套预设，支持 0.5x–2.0x 变速不变调")
        case .premiumSkins: String(localized: "解锁拟物磁带机播放器皮肤与 4 款精选主题强调色")
        case .lyricsPro: String(localized: "双语译文同屏、四档歌词字号切换与高清海报卡片分享")
        case .libraryPro: String(localized: "突破 3 个自建歌单限制，支持 1–180 分钟任意定时")
        }
    }

    var systemImage: String {
        switch self {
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
    static let lifetimeProductID = "com.luolihao.musicalsystem.pro.lifetime"
    static let freeCustomPlaylistLimit = 3
    nonisolated static let proCacheKey = "monetization.pro.lifetime.unlocked"

    nonisolated static var cachedIsPro: Bool {
        UserDefaults.standard.bool(forKey: proCacheKey)
    }

    private(set) var isPro: Bool
    private(set) var product: Product?
    private(set) var isLoadingProduct = false
    private(set) var isPurchasing = false
    private(set) var statusMessage: String?

    private let defaults: UserDefaults
    private let hasFixedOverride: Bool
    private var isStarted = false
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, isProOverride: Bool? = nil) {
        self.defaults = defaults
        if let isProOverride {
            self.hasFixedOverride = true
            self.isPro = isProOverride
        } else {
            self.hasFixedOverride = false
            self.isPro = defaults.bool(forKey: Self.proCacheKey)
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
                   transaction.productID == Self.lifetimeProductID {
                    self.applyEntitlement(transaction.revocationDate == nil)
                    await transaction.finish()
                }
            }
        }
        Task { [weak self] in
            await self?.loadProduct()
            await self?.refreshEntitlements()
        }
    }

    func canUse(_ feature: ProFeature) -> Bool {
        _ = feature
        return isPro
    }

    func applyEntitlement(_ unlocked: Bool) {
        isPro = unlocked
        if !hasFixedOverride {
            defaults.set(unlocked, forKey: Self.proCacheKey)
        }
    }

    func loadProduct() async {
        guard !isLoadingProduct else { return }
        isLoadingProduct = true
        defer { isLoadingProduct = false }
        do {
            let products = try await Product.products(for: [Self.lifetimeProductID])
            product = products.first
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func refreshEntitlements() async {
        guard !hasFixedOverride else { return }
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.lifetimeProductID,
               transaction.revocationDate == nil {
                unlocked = true
                break
            }
        }
        applyEntitlement(unlocked)
    }

    @discardableResult
    func purchaseLifetime() async -> Bool {
        guard !isPurchasing else { return false }
        statusMessage = nil
        if product == nil {
            await loadProduct()
        }
        guard let product else {
            statusMessage = String(localized: "内购商品正在准备中，请稍后再试或使用“恢复购买”")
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
                    applyEntitlement(true)
                    await transaction.finish()
                    statusMessage = String(localized: "已解锁爱乐之城 Pro 终身版")
                    return true
                case .unverified:
                    statusMessage = String(localized: "购买凭证校验失败，请重试")
                    return false
                }
            case .userCancelled:
                return false
            case .pending:
                statusMessage = String(localized: "购买正在等待系统确认，完成后将自动生效")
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
                ? String(localized: "已恢复爱乐之城 Pro 终身版权限")
                : String(localized: "未查询到当前账号的买断记录")
            return isPro
        } catch {
            statusMessage = error.localizedDescription
            return false
        }
    }
}
