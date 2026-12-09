from pathlib import Path
import sys
import tempfile
import unittest

SCRIPTS_DIR = Path(__file__).resolve().parents[1]
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import app_store_subscription as submod


class FakeSubscriptionAPI:
    def __init__(self):
        self.calls = []
        self.group_locs = []
        self.sub_locs = []
        self.sub_attrs = {
            "name": "AiYue Pro Monthly",
            "productId": "com.luolihao.musicalsystem.pro.monthly",
            "state": "MISSING_METADATA",
            "subscriptionPeriod": "ONE_MONTH",
            "groupLevel": 1,
            "reviewNote": None,
        }
        self.screenshot = None
        self.availability = None
        self.versions = [{"id": "ver-023", "attributes": {"versionString": "0.2.3", "appStoreState": "READY_FOR_SALE"}}]

    def list_all(self, path):
        if path.startswith("apps/6806107359/subscriptionGroups"):
            return [{"id": "grp-1", "attributes": {"referenceName": "AiYue Pro"}}]
        if path.startswith("subscriptionGroups/grp-1/subscriptions"):
            return [{"id": "sub-1", "attributes": dict(self.sub_attrs)}]
        if path.startswith("subscriptionGroups/grp-1/subscriptionGroupLocalizations"):
            return list(self.group_locs)
        if path.startswith("subscriptions/sub-1/subscriptionLocalizations"):
            return list(self.sub_locs)
        if path.startswith("territories"):
            return [{"id": "USA"}, {"id": "CHN"}]
        if path.startswith("subscriptionAvailabilities/avail-1/availableTerritories"):
            return [{"id": "USA"}]
        if path.startswith("subscriptions/sub-1/prices"):
            return [{"id": "p-1", "attributes": {"startDate": None}}]
        if path.startswith("appAvailabilities/app-avail-1/territoryAvailabilities"):
            return [
                {"id": "ta-1", "attributes": {"available": True}, "relationships": {"territory": {"data": {"id": "USA"}}}},
                {"id": "ta-2", "attributes": {"available": True}, "relationships": {"territory": {"data": {"id": "CHN"}}}},
            ]
        if path.startswith("apps/6806107359/appStoreVersions"):
            return list(self.versions)
        raise AssertionError(f"Unexpected list_all: {path}")

    def call(self, path, method="GET", payload=None):
        self.calls.append((method, path, payload))
        if method == "GET" and path == "apps/6806107359":
            return {"data": {"id": "6806107359", "attributes": {"bundleId": "com.luolihao.musicalsystem"}}}
        if method == "GET" and path == "subscriptions/sub-1":
            return {"data": {"id": "sub-1", "attributes": dict(self.sub_attrs)}}
        if method == "GET" and path == "subscriptions/sub-1/appStoreReviewScreenshot":
            return {"data": self.screenshot}
        if method == "GET" and path == "subscriptions/sub-1/subscriptionAvailability":
            return {"data": self.availability}
        if method == "GET" and path == "apps/6806107359/appAvailabilityV2":
            return {"data": {"id": "app-avail-1", "attributes": {"availableInNewTerritories": True}}}
        if method == "GET" and path.startswith("v2/appAvailabilities/app-avail-1/territoryAvailabilities"):
            return {"data": [
                {"id": "ta-1", "attributes": {"available": True}, "relationships": {"territory": {"data": {"id": "USA"}}}},
                {"id": "ta-2", "attributes": {"available": True}, "relationships": {"territory": {"data": {"id": "CHN"}}}},
            ]}
        if method == "GET" and path.startswith("subscriptions/sub-1/prices"):
            return {
                "data": [
                    {
                        "id": "p-usa",
                        "attributes": {"startDate": None, "preserved": False},
                        "relationships": {"subscriptionPricePoint": {"data": {"id": "pp-usa"}}},
                    }
                ],
                "included": [
                    {
                        "id": "pp-usa",
                        "type": "subscriptionPricePoints",
                        "attributes": {"customerPrice": "9.9", "proceeds": "6.93"},
                    }
                ],
            }
        if method == "GET" and path.startswith("bundleIds/bid-1/profiles"):
            return {"data": [{"id": "prof-1", "attributes": {"name": "AiYue App Store", "profileType": "IOS_APP_STORE", "profileState": "ACTIVE"}}]}
        if method == "GET" and path.startswith("bundleIds"):
            return {
                "data": [{"id": "bid-1", "attributes": {"identifier": "com.luolihao.musicalsystem"}, "relationships": {"bundleIdCapabilities": {"data": [{"id": "cap-1"}]}}}],
                "included": [{"id": "cap-1", "attributes": {"capabilityType": "IN_APP_PURCHASE"}}],
            }
        if method == "GET" and path.startswith("apps/6806107359/reviewSubmissions"):
            return {"data": [], "included": []}
        if method == "POST" and path == "appStoreVersions":
            ver = {
                "id": "ver-024",
                "attributes": {
                    "versionString": payload["data"]["attributes"]["versionString"],
                    "appStoreState": "PREPARE_FOR_SUBMISSION",
                },
            }
            self.versions.append(ver)
            return {"data": ver}
        if method == "POST" and path == "subscriptionGroupLocalizations":
            loc = {"id": f"gloc-{len(self.group_locs) + 1}", "attributes": dict(payload["data"]["attributes"])}
            self.group_locs.append(loc)
            return {"data": loc}
        if method == "POST" and path == "subscriptionLocalizations":
            loc = {"id": f"sloc-{len(self.sub_locs) + 1}", "attributes": dict(payload["data"]["attributes"])}
            self.sub_locs.append(loc)
            return {"data": loc}
        if method == "POST" and path == "subscriptionAvailabilities":
            self.availability = {"id": "avail-1", "attributes": {"availableInNewTerritories": True}}
            return {"data": self.availability}
        if method == "PATCH" and path == "subscriptions/sub-1":
            self.sub_attrs.update(payload["data"]["attributes"])
            self.sub_attrs["state"] = "READY_TO_SUBMIT"
            return {"data": {"id": "sub-1", "attributes": dict(self.sub_attrs)}}
        if method == "POST" and path == "subscriptionAppStoreReviewScreenshots":
            return {"data": {"id": "shot-1", "attributes": {"uploadOperations": []}}}
        if method == "PATCH" and path == "subscriptionAppStoreReviewScreenshots/shot-1":
            self.screenshot = {"id": "shot-1", "attributes": {"fileName": "shot.png"}}
            return {"data": self.screenshot}
        raise AssertionError(f"Unexpected call: {method} {path}")


class AppStoreSubscriptionTests(unittest.TestCase):
    def test_localization_strings_respect_apple_character_limits(self):
        submod.validate_localization_limits()
        self.assertEqual(set(submod.GROUP_LOCALIZATIONS), {"zh-Hans", "zh-Hant", "en-US", "fr-FR"})
        self.assertEqual(set(submod.SUBSCRIPTION_LOCALIZATIONS), {"zh-Hans", "zh-Hant", "en-US", "fr-FR"})

    def test_sync_subscription_is_idempotent_and_fills_all_required_fields(self):
        api = FakeSubscriptionAPI()
        with tempfile.TemporaryDirectory() as tmp:
            shot = Path(tmp) / "shot.png"
            shot.write_bytes(b"\x89PNG\r\n\x1a\nfake")
            first = submod.sync_subscription(api, apply=True, screenshot_path=shot)
            self.assertEqual(first["finalState"], "READY_TO_SUBMIT")
            self.assertEqual(len(first["groupLocalizations"]), 4)
            self.assertEqual(len(first["subscriptionLocalizations"]), 4)
            self.assertEqual(first["reviewScreenshot"]["action"], "uploaded")
            self.assertEqual(first["availability"]["action"], "created")
            self.assertTrue(first["availability"]["includesUSA"])
            self.assertFalse(first["availability"]["includesCHN"])
            self.assertEqual(first["prices"]["count"], 1)
            self.assertEqual(first["appAvailability"]["usaChn"]["USA"], True)
            self.assertTrue(first["bundleCapabilities"]["hasInAppPurchase"])
            self.assertEqual(first["draftVersion"]["action"], "created")
            self.assertEqual(first["draftVersion"]["versionString"], "0.2.4")
            self.assertFalse(first["submittedForReview"])

            second = submod.sync_subscription(api, apply=True, screenshot_path=shot)
            self.assertEqual(second["draftVersion"]["action"], "existing")
            self.assertTrue(all(item["action"] == "unchanged" for item in second["groupLocalizations"]))
            self.assertTrue(all(item["action"] == "unchanged" for item in second["subscriptionLocalizations"]))
            self.assertEqual(second["reviewScreenshot"]["action"], "existing")
            self.assertEqual(second["availability"]["action"], "existing")


if __name__ == "__main__":
    unittest.main()
