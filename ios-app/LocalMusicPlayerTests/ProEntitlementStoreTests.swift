import XCTest
@testable import LocalMusicPlayer

@MainActor
final class ProEntitlementStoreTests: XCTestCase {
    func testMonthlySubscriptionGatesAllProFeaturesAndPersists() {
        let suite = "ProEntitlementTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ProEntitlementStore(defaults: defaults)
        XCTAssertEqual(ProEntitlementStore.monthlySubscriptionProductID, "com.luolihao.musicalsystem.pro.monthly")
        XCTAssertEqual(ProFeature.allCases.count, 6)
        XCTAssertFalse(store.isPro)
        for feature in ProFeature.allCases {
            XCTAssertFalse(store.canUse(feature))
        }

        store.applyEntitlement(true)
        let reloaded = ProEntitlementStore(defaults: defaults)
        XCTAssertTrue(reloaded.isPro)
        for feature in ProFeature.allCases {
            XCTAssertTrue(reloaded.canUse(feature))
        }
        XCTAssertEqual(ProEntitlementStore.freeCustomPlaylistLimit, 3)
    }

    func testAccentPaletteFallsBackToTealWhenNotPro() {
        XCTAssertEqual(PlayerAccentPalette.resolved(rawValue: "indigo", isPro: false), .teal)
        XCTAssertEqual(PlayerAccentPalette.resolved(rawValue: "indigo", isPro: true), .indigo)
        XCTAssertEqual(PlayerAccentPalette.resolved(rawValue: "teal", isPro: false), .teal)
        XCTAssertTrue(PlayerVisualMode.cassette.requiresPro)
        XCTAssertFalse(PlayerVisualMode.cover.requiresPro)
        XCTAssertFalse(PlayerVisualMode.vinyl.requiresPro)
        XCTAssertFalse(PlayerVisualMode.classic.requiresPro)
    }
}
