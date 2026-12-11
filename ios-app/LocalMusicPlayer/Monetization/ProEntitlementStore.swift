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
        case .fullCatalog: String(localized: "解锁完整全曲播放与全球实时电台")
        case .cloudSources: String(localized: "直连个人 NAS、多款主流网盘 WebDAV 与 Apple Music 曲库")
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
    nonisolated static let proExpirationKey = "monetization.pro.subscription.expiration"
    nonisolated static let previewProKey = "monetization.pro.testflight.preview"
    nonisolated static let previewOverrideKey = "monetization.pro.testflight.override"

    /// TestFlight 沙盒预览覆盖模式：0 跟随真实订阅，1 强制 Pro，-1 强制免费版
    private enum TestFlightPreviewOverride: Int {
        case none = 0
        case forcePro = 1
        case forceFree = -1
    }

    nonisolated static var isSandboxEnvironment: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    nonisolated static var cachedIsPro: Bool {
        UserDefaults.standard.bool(forKey: proCacheKey)
    }

    private(set) var isPro: Bool
    private(set) var isPreviewProEnabled: Bool
    private(set) var hasActivePreviewOverride = false
    private(set) var hasRealSubscription = false
    private(set) var subscriptionExpirationDate: Date?
    private(set) var willAutoRenew: Bool?
    private(set) var sandboxDiagnosticLine: String?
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
    private var previewOverride: TestFlightPreviewOverride = .none
    private var lastConfirmedPurchaseDate: Date?
    private var isStarted = false
    private var isRefreshingEntitlements = false
    private var productLoadTask: Task<Product?, Never>?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var expirationTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, isProOverride: Bool? = nil) {
        self.defaults = defaults
        if let isProOverride {
            self.hasFixedOverride = true
            self.isPreviewProEnabled = false
            self.hasActivePreviewOverride = false
            self.previewOverride = .none
            self.isPro = isProOverride
        } else {
            self.hasFixedOverride = false
            let savedOverride = TestFlightPreviewOverride(rawValue: defaults.integer(forKey: Self.previewOverrideKey)) ?? .none
            let legacyPreview = defaults.bool(forKey: Self.previewProKey)
            let effectiveOverride: TestFlightPreviewOverride = (savedOverride != .none) ? savedOverride : (legacyPreview ? .forcePro : .none)
            self.previewOverride = effectiveOverride
            self.isPreviewProEnabled = (effectiveOverride == .forcePro)
            self.hasActivePreviewOverride = (effectiveOverride != .none)
            let cached = defaults.bool(forKey: Self.proCacheKey)
            let cachedExpTimestamp = defaults.double(forKey: Self.proExpirationKey)
            let cachedActiveExpiration: Date? = cachedExpTimestamp > 0
                ? {
                    let exp = Date(timeIntervalSince1970: cachedExpTimestamp)
                    return exp > Date() ? exp : nil
                }()
                : nil
            if let cachedActiveExpiration {
                self.subscriptionExpirationDate = cachedActiveExpiration
                self.hasStoreKitEntitlement = true
                self.hasRealSubscription = true
            } else if cached {
                self.hasStoreKitEntitlement = true
            }
            let cachedUnlocked = cached || (cachedActiveExpiration != nil)
            if Self.enablesTestFlightPreviewToggle && Self.isSandboxEnvironment {
                switch effectiveOverride {
                case .forcePro: self.isPro = true
                case .forceFree: self.isPro = false
                case .none: self.isPro = cachedUnlocked
                }
            } else {
                self.isPro = cachedUnlocked
            }
        }
    }

    isolated deinit {
        updatesTask?.cancel()
        expirationTask?.cancel()
    }

    func start() {
        guard !isStarted, !hasFixedOverride else { return }
        isStarted = true
        updatesTask = Task { [weak self] in
            for await verification in Transaction.updates {
                guard let self else { break }
                if case .verified(let transaction) = verification,
                   transaction.productID == Self.monthlySubscriptionProductID {
                    await transaction.finish()
                    // 不直接用单条历史/过期交易覆盖会员态，统一重算当前全部有效权益，避免沙盒续期瞬间把会员刷回免费版。
                    await self.refreshEntitlements()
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

    private func resolvedEntitlement() -> Bool {
        if isTestFlightPreviewAvailable {
            switch previewOverride {
            case .forcePro: return true
            case .forceFree: return false
            case .none: return hasStoreKitEntitlement
            }
        }
        return hasStoreKitEntitlement
    }

    private func clearPreviewOverride() {
        previewOverride = .none
        isPreviewProEnabled = false
        hasActivePreviewOverride = false
        defaults.set(false, forKey: Self.previewProKey)
        defaults.set(TestFlightPreviewOverride.none.rawValue, forKey: Self.previewOverrideKey)
    }

    func setTestFlightPreviewPro(_ enabled: Bool) {
        guard isTestFlightPreviewAvailable else { return }
        let override: TestFlightPreviewOverride = enabled ? .forcePro : .forceFree
        previewOverride = override
        isPreviewProEnabled = enabled
        hasActivePreviewOverride = true
        defaults.set(enabled, forKey: Self.previewProKey)
        defaults.set(override.rawValue, forKey: Self.previewOverrideKey)
        applyEntitlement(resolvedEntitlement())
    }

    func resetTestFlightPreviewOverride() {
        guard isTestFlightPreviewAvailable else { return }
        clearPreviewOverride()
        applyEntitlement(resolvedEntitlement())
    }

    private func scheduleExpirationCheck(for expirationDate: Date?) {
        expirationTask?.cancel()
        expirationTask = nil
        guard let expirationDate else { return }
        // StoreKit 2 在订阅自然到期时不会向 Transaction.updates 推送事件，因此按到期时间定点主动复查。
        let delay = max(1.0, expirationDate.timeIntervalSinceNow + 2.0)
        guard delay < 86_400 else { return }
        expirationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.refreshEntitlements()
        }
    }

    func loadProduct() async {
        if let existingTask = productLoadTask {
            _ = await existingTask.value
            return
        }
        isLoadingProduct = true
        lastProductLoadError = nil
        let task = Task<Product?, Never> { [weak self] in
            do {
                let products = try await Product.products(for: [Self.monthlySubscriptionProductID])
                let found = products.first
                self?.product = found
                return found
            } catch {
                let nsErr = error as NSError
                let formatted = "SK2 err=\(nsErr.domain)(\(nsErr.code)): \(error.localizedDescription)"
                self?.lastProductLoadError = formatted
                return nil
            }
        }
        productLoadTask = task
        _ = await task.value
        productLoadTask = nil
        isLoadingProduct = false
    }

    private struct StoreKitProbeSnapshot {
        var unlocked = false
        var sawDefinitiveInactive = false
        var latestExpiration: Date?
        var willAutoRenew: Bool?
        var diagParts: [String] = []
    }

    private func probeStoreKitSubscriptionState() async -> StoreKitProbeSnapshot {
        var snap = StoreKitProbeSnapshot()
        let now = Date()

        // 1) 检查本地 Transaction.currentEntitlements
        var curVerifiedCount = 0
        var curUnverifiedCount = 0
        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction):
                guard transaction.productID == Self.monthlySubscriptionProductID else { continue }
                curVerifiedCount += 1
                if Self.isTransactionActive(transaction, now: now) {
                    snap.unlocked = true
                    if let exp = transaction.expirationDate,
                       snap.latestExpiration == nil || exp > snap.latestExpiration! {
                        snap.latestExpiration = exp
                    }
                    if let subStatus = await transaction.subscriptionStatus,
                       case .verified(let renewalInfo) = subStatus.renewalInfo {
                        snap.willAutoRenew = renewalInfo.willAutoRenew
                    }
                } else {
                    snap.sawDefinitiveInactive = true
                }
            case .unverified(let transaction, _):
                if transaction.productID == Self.monthlySubscriptionProductID {
                    curUnverifiedCount += 1
                }
            }
        }
        snap.diagParts.append("cur=\(curVerifiedCount)\(curUnverifiedCount > 0 ? "(unv=\(curUnverifiedCount))" : "")")

        // 2) 检查 Product.SubscriptionInfo.status（Apple 官方推荐的订阅实时状态接口，冷启动更可靠）
        if product == nil {
            await loadProduct()
        }
        if let subscription = product?.subscription {
            do {
                let statuses = try await subscription.status
                var stateNames: [String] = []
                for status in statuses {
                    let stateName: String
                    switch status.state {
                    case .subscribed: stateName = "subscribed"
                    case .inGracePeriod: stateName = "grace"
                    case .inBillingRetryPeriod: stateName = "retry"
                    case .expired: stateName = "expired"
                    case .revoked: stateName = "revoked"
                    default: stateName = "other"
                    }
                    stateNames.append(stateName)

                    var renewalAuto: Bool?
                    if case .verified(let renewalInfo) = status.renewalInfo {
                        renewalAuto = renewalInfo.willAutoRenew
                    }
                    var txExpiration: Date?
                    var txMatchesProduct = true
                    if case .verified(let tx) = status.transaction {
                        txMatchesProduct = (tx.productID == Self.monthlySubscriptionProductID)
                        txExpiration = tx.expirationDate
                    }
                    guard txMatchesProduct else { continue }

                    if status.state == .subscribed || status.state == .inGracePeriod {
                        snap.unlocked = true
                        if let exp = txExpiration,
                           snap.latestExpiration == nil || exp > snap.latestExpiration! {
                            snap.latestExpiration = exp
                        }
                        if let renewalAuto {
                            snap.willAutoRenew = renewalAuto
                        }
                    } else if status.state == .expired || status.state == .revoked {
                        snap.sawDefinitiveInactive = true
                    }
                }
                snap.diagParts.append("sub=\(stateNames.isEmpty ? "empty" : stateNames.joined(separator: ","))")
            } catch {
                snap.diagParts.append("sub=err")
            }
        } else {
            snap.diagParts.append("sub=noProd")
        }

        // 3) 兜底检查 Transaction.latest(for:)
        if let latestResult = await Transaction.latest(for: Self.monthlySubscriptionProductID) {
            switch latestResult {
            case .verified(let latestTx):
                if Self.isTransactionActive(latestTx, now: now) {
                    snap.unlocked = true
                    if let exp = latestTx.expirationDate,
                       snap.latestExpiration == nil || exp > snap.latestExpiration! {
                        snap.latestExpiration = exp
                    }
                    snap.diagParts.append("latest=active")
                } else {
                    snap.sawDefinitiveInactive = true
                    snap.diagParts.append("latest=expired")
                }
            case .unverified:
                snap.diagParts.append("latest=unv")
            }
        } else {
            snap.diagParts.append("latest=nil")
        }

        return snap
    }

    func refreshEntitlements() async {
        guard !hasFixedOverride, !isRefreshingEntitlements else { return }
        isRefreshingEntitlements = true
        defer { isRefreshingEntitlements = false }

        var snap = await probeStoreKitSubscriptionState()
        let cachedExpTimestamp = defaults.double(forKey: Self.proExpirationKey)
        let cachedExp: Date? = cachedExpTimestamp > 0 ? Date(timeIntervalSince1970: cachedExpTimestamp) : nil

        // 冷启动杀后台重进时，StoreKit 守护进程可能尚未同步完本地交易缓存（三路全空且未明确返回过期），
        // 若本地记录的上次已验证订阅仍在有效期内，则短暂等待后复查一次，避免误判为未订阅。
        if !snap.unlocked && !snap.sawDefinitiveInactive,
           let cachedExp, cachedExp > Date() {
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled {
                snap = await probeStoreKitSubscriptionState()
            }
            if !snap.unlocked && !snap.sawDefinitiveInactive && cachedExp > Date() {
                snap.unlocked = true
                snap.latestExpiration = cachedExp
                snap.diagParts.append("graceCache=active")
            }
        }

        if !snap.unlocked,
           let confirmed = lastConfirmedPurchaseDate,
           Date().timeIntervalSince(confirmed) < 15 {
            snap.unlocked = true
        }

        hasStoreKitEntitlement = snap.unlocked
        hasRealSubscription = snap.unlocked
        subscriptionExpirationDate = snap.unlocked ? snap.latestExpiration : nil
        willAutoRenew = snap.unlocked ? snap.willAutoRenew : nil
        sandboxDiagnosticLine = snap.diagParts.joined(separator: " ")

        if snap.unlocked, let exp = snap.latestExpiration {
            defaults.set(exp.timeIntervalSince1970, forKey: Self.proExpirationKey)
        } else if !snap.unlocked {
            defaults.removeObject(forKey: Self.proExpirationKey)
        }

        // 检测到真实有效订阅时自动解除旧的「强制预览 Pro」锁，避免后续沙盒到期后被旧测试开关卡死在会员态。
        if snap.unlocked && previewOverride == .forcePro {
            clearPreviewOverride()
        }
        scheduleExpirationCheck(for: snap.unlocked ? snap.latestExpiration : nil)
        applyEntitlement(resolvedEntitlement())
    }

    @discardableResult
    func purchaseSubscription() async -> Bool {
        guard !isPurchasing else { return false }
        isPurchasing = true
        statusMessage = String(localized: "正在向 App Store 查询订阅商品…")
        defer { isPurchasing = false }

        if product == nil {
            await loadProduct()
        }
        guard let product else {
            let region = await Storefront.current?.countryCode ?? "?"
            let envLabel = await Self.appTransactionSummary()
            let sk1Detail = await StoreKit1ProductProbe.probe(
                productID: Self.monthlySubscriptionProductID,
                timeoutSeconds: 8
            )
            let base = String(
                format: NSLocalizedString("订阅商品暂未就绪（商店地区：%@），请确认 App Store 已登录美区账号或稍后重试", comment: ""),
                region
            )
            let sk2Label = lastProductLoadError ?? "SK2 products=0"
            let detail = [sk2Label, sk1Detail, envLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            statusMessage = detail.isEmpty ? base : "\(base)\n\(detail)"
            return false
        }
        statusMessage = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    let active = Self.isTransactionActive(transaction)
                    hasStoreKitEntitlement = active
                    hasRealSubscription = active
                    if active {
                        lastConfirmedPurchaseDate = Date()
                        subscriptionExpirationDate = transaction.expirationDate
                        if let exp = transaction.expirationDate {
                            defaults.set(exp.timeIntervalSince1970, forKey: Self.proExpirationKey)
                        }
                        // 真实订阅成功后清除所有 TestFlight 预览覆盖，确保完全跟随真实 StoreKit 到期与续费状态。
                        clearPreviewOverride()
                        scheduleExpirationCheck(for: transaction.expirationDate)
                    }
                    applyEntitlement(resolvedEntitlement())
                    await transaction.finish()
                    statusMessage = String(localized: "已开通爱乐之城 Pro 月度会员")
                    Task { [weak self] in
                        await self?.refreshEntitlements()
                    }
                    return true
                case .unverified:
                    statusMessage = String(localized: "购买凭证校验失败，请重试")
                    return false
                }
            case .userCancelled:
                // 当系统弹窗提示「你已订阅」且用户点「好」关闭时，StoreKit 也会返回 .userCancelled；此时立即复查权益。
                await refreshEntitlements()
                return isPro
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

    private static func appTransactionSummary() async -> String {
        do {
            let verification = try await AppTransaction.shared
            switch verification {
            case .verified(let tx):
                return "AppTx env=\(tx.environment.rawValue) appID=\(tx.appID ?? 0) bundle=\(tx.bundleID)"
            case .unverified(let tx, let err):
                return "AppTx unverified env=\(tx.environment.rawValue) err=\(err.localizedDescription)"
            }
        } catch {
            let nsErr = error as NSError
            return "AppTx err=\(nsErr.domain)(\(nsErr.code))"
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
            clearPreviewOverride()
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
    private var timeoutTask: Task<Void, Never>?
    private var selfRetain: StoreKit1ProductProbe?

    static func probe(productID: String, timeoutSeconds: Double = 8) async -> String? {
        await withCheckedContinuation { continuation in
            let probe = StoreKit1ProductProbe()
            probe.continuation = continuation
            probe.selfRetain = probe
            let req = SKProductsRequest(productIdentifiers: [productID])
            req.delegate = probe
            probe.request = req
            probe.timeoutTask = Task { @MainActor [weak probe] in
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                guard !Task.isCancelled else { return }
                probe?.request?.cancel()
                probe?.finish("SK1 timeout(\(Int(timeoutSeconds))s)")
            }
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
        let nsErr = error as NSError
        let desc = "\(nsErr.domain)(\(nsErr.code)): \(error.localizedDescription)"
        Task { @MainActor in
            self.finish("SK1 err=\(desc)")
        }
    }

    private func finish(_ message: String?) {
        guard let cont = continuation else { return }
        continuation = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        request?.delegate = nil
        request = nil
        selfRetain = nil
        cont.resume(returning: message)
    }
}
