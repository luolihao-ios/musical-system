"""iYue File Transfer 1.0.3 App Store Connect 版本发布资料与 36 张宣传图离线测试。"""
import importlib.util
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

spec = importlib.util.spec_from_file_location("filesend_103", ROOT / "scripts/filesend_release_103.py")
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class FakeAPI:
    def __init__(self, versions, existing_locales=None, existing_placements=None, builds=None, linked_build=None):
        self.versions = list(versions)
        self.locales = dict(existing_locales or {})
        self.placements = dict(existing_placements or {})
        self.builds = list(builds or [])
        self.linked_build = linked_build
        self.calls = []
        self.seq = 0

    def list_all(self, path):
        if path.startswith(f"apps/{release.APP}/appStoreVersions"):
            return list(self.versions)
        if "/appStoreVersionLocalizations" in path:
            vid = path.split("/")[1]
            return list(self.locales.get(vid, []))
        if "/placements" in path:
            lid = path.split("/")[1]
            items = list(self.placements.get(lid, []))
            if "filter[placementGroup]=" in path:
                group = path.split("filter[placementGroup]=")[1].split("&")[0]
                return [p for p in items if p["attributes"]["placementGroup"] == group]
            return items
        if path.startswith(f"builds?filter[app]={release.APP}"):
            return list(self.builds)
        raise AssertionError(path)

    def call(self, path, method="GET", payload=None):
        self.calls.append((method, path))
        if method == "PATCH" and path.startswith("appStoreVersions/") and path.endswith("/relationships/build"):
            self.linked_build = payload["data"]
            return {}
        if method == "GET" and path.startswith("appStoreVersions/") and path.endswith("/relationships/build"):
            return {"data": self.linked_build}
        if method == "GET" and path.endswith("/preReleaseVersion"):
            bid = path.split("/")[1]
            for b in self.builds:
                if b["id"] == bid:
                    return {"data": {"attributes": b["train"]}}
        if method == "PATCH" and path.startswith("appStoreVersions/"):
            vid = path.split("/")[1]
            for v in self.versions:
                if v["id"] == vid:
                    v["attributes"]["versionString"] = payload["data"]["attributes"]["versionString"]
                    return {"data": v}
        if method == "POST" and path == "appStoreVersions":
            self.seq += 1
            ver = {
                "id": f"ver-{self.seq}",
                "attributes": {**payload["data"]["attributes"], "appStoreState": "PREPARE_FOR_SUBMISSION"},
            }
            self.versions.append(ver)
            return {"data": ver}
        if method == "PATCH" and path.startswith("appStoreVersionLocalizations/"):
            lid = path.split("/")[1]
            for entries in self.locales.values():
                for e in entries:
                    if e["id"] == lid:
                        e["attributes"].update(payload["data"]["attributes"])
                        return {"data": e}
        if method == "POST" and path == "appStoreVersionLocalizations":
            self.seq += 1
            vid = payload["data"]["relationships"]["appStoreVersion"]["data"]["id"]
            loc = {"id": f"loc-{self.seq}", "attributes": dict(payload["data"]["attributes"])}
            self.locales.setdefault(vid, []).append(loc)
            return {"data": loc}
        if method == "DELETE" and path.startswith("appAssetLibraryPlacements/"):
            pid = path.split("/")[1]
            for lid, items in self.placements.items():
                self.placements[lid] = [p for p in items if p["id"] != pid]
            return {}
        if method == "POST" and path == "appAssetLibraryPlacements":
            self.seq += 1
            data = payload["data"]
            lid = data["relationships"]["appStoreVersionLocalization"]["data"]["id"]
            item = {
                "id": f"pl-{self.seq}",
                "attributes": dict(data["attributes"]),
                "relationships": {"image": data["relationships"]["image"]},
            }
            self.placements.setdefault(lid, []).append(item)
            return {"data": item}
        if method == "POST" and path == "appAssetLibraryPlacementOrderingRequests":
            data = payload["data"]
            lid = data["relationships"]["appStoreVersionLocalization"]["data"]["id"]
            group = data["attributes"]["placementGroup"]
            ordered_ids = [x["id"] for x in data["relationships"]["orderedPlacements"]["data"]]
            by_id = {p["id"]: p for p in self.placements.get(lid, []) if p["attributes"]["placementGroup"] == group}
            others = [p for p in self.placements.get(lid, []) if p["attributes"]["placementGroup"] != group]
            self.placements[lid] = others + [by_id[i] for i in ordered_ids]
            return {}
        raise AssertionError((method, path))


class FileSendRelease103Tests(unittest.TestCase):
    def test_campaign_manifest_and_localizations_are_valid(self):
        campaign = json.loads((ROOT / "marketing/file-send-2026-11-28/localizations/1.0.3.json").read_text(encoding="utf-8"))
        manifest, prepared = release.validate_campaign(campaign)
        self.assertEqual(len(manifest), 36)
        self.assertEqual(len(prepared), 36)
        for loc in release.LOCALES:
            loc_items = [m for m in manifest if m.get("locale") == loc]
            self.assertEqual(len(loc_items), 12)
            for group in ("iphone-medium", "iphone-duo", "ipad-13"):
                self.assertEqual(sum(release.entry_device_folder(m) == group for m in loc_items), 4)

    def test_rejects_trademarks_in_keywords(self):
        campaign = json.loads((ROOT / "marketing/file-send-2026-11-28/localizations/1.0.3.json").read_text(encoding="utf-8"))
        campaign["locales"]["en-US"]["keywords"] += ",iPhone"
        with self.assertRaises(ValueError):
            release.validate_campaign(campaign)

    def test_ensure_editable_version_creates_and_reuses_safely(self):
        api_create = FakeAPI([{"id": "v102", "attributes": {"versionString": "1.0.2", "appStoreState": "READY_FOR_SALE"}}])
        ver, action = release.ensure_editable_version(api_create, "1.0.3")
        self.assertEqual(action, "created")
        self.assertEqual(ver["attributes"]["versionString"], "1.0.3")

        api_reuse = FakeAPI([{"id": "v103", "attributes": {"versionString": "1.0.3", "appStoreState": "PREPARE_FOR_SUBMISSION"}}])
        ver, action = release.ensure_editable_version(api_reuse, "1.0.3")
        self.assertEqual(action, "reused")
        self.assertEqual(ver["id"], "v103")

        api_locked = FakeAPI([{"id": "v103", "attributes": {"versionString": "1.0.3", "appStoreState": "IN_REVIEW"}}])
        with self.assertRaises(ValueError):
            release.ensure_editable_version(api_locked, "1.0.3")

    def test_sync_localizations_per_locale_placements_and_build_link(self):
        campaign = json.loads((ROOT / "marketing/file-send-2026-11-28/localizations/1.0.3.json").read_text(encoding="utf-8"))
        api = FakeAPI(
            versions=[{"id": "v103", "attributes": {"versionString": "1.0.3", "appStoreState": "PREPARE_FOR_SUBMISSION"}}],
            existing_locales={"v103": [{"id": "loc-zh", "attributes": {"locale": "zh-Hans"}}]},
            existing_placements={
                "loc-zh": [
                    {
                        "id": "stale-1",
                        "attributes": {"placementType": "APP_SCREENSHOT", "placementGroup": "IPAD_13_PROFILE"},
                        "relationships": {"image": {"data": {"id": "old-img"}}},
                    }
                ]
            },
            builds=[
                {
                    "id": "build-116",
                    "attributes": {"version": "116", "processingState": "VALID", "expired": False},
                    "train": {"version": "1.0.3", "platform": "IOS"},
                },
                {
                    "id": "build-112",
                    "attributes": {"version": "112", "processingState": "VALID", "expired": False},
                    "train": {"version": "1.0.2", "platform": "IOS"},
                },
            ],
        )
        locs = release.sync_localizations(api, "v103", campaign)
        self.assertEqual({x["attributes"]["locale"] for x in locs}, set(release.LOCALES))
        selected = []
        for loc in release.LOCALES:
            for dev in ("iphone-medium", "iphone-duo", "ipad-13"):
                selected.append(({"locale": loc, "file": f"{loc}/{dev}/01.png"}, f"{loc}-{dev}-1"))

        for loc_res in locs:
            loc_code = loc_res["attributes"]["locale"]
            report = release.sync_placements_for_locale(api, loc_res, selected)
            self.assertTrue(all(report["groupsVerified"].values()))
            placed_ids = [
                p["relationships"]["image"]["data"]["id"]
                for p in api.placements[loc_res["id"]]
            ]
            self.assertEqual(len(placed_ids), 3)
            self.assertTrue(all(img.startswith(loc_code + "-") for img in placed_ids))

        linked = release.link_latest_valid_build(api, "v103", "1.0.3")
        self.assertEqual(linked["buildId"], "build-116")
        self.assertEqual(linked["buildNumber"], "116")
        self.assertFalse(any("reviewSubmissions" in path for _, path in api.calls))


if __name__ == "__main__":
    unittest.main()
