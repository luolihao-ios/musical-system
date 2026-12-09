"""同步爱乐之城 Pro 月度订阅的订阅组本地化、订阅本地化、审核备注与审核截图（不提交审核）。"""
import argparse
import hashlib
import json
from pathlib import Path
import urllib.request

APP_ID = "6806107359"
BUNDLE_ID = "com.luolihao.musicalsystem"
EXPECTED_PRODUCT_ID = "com.luolihao.musicalsystem.pro.monthly"
EXPECTED_GROUP_NAME = "AiYue Pro"
EXPECTED_SUB_NAME = "AiYue Pro Monthly"

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_REVIEW_SCREENSHOT = ROOT / "marketing/app-store-2026-10-24/iphone-65/01-aiyue-20261024-local.png"

GROUP_LOCALIZATIONS = {
    "zh-Hans": {"name": "爱乐之城 Pro"},
    "zh-Hant": {"name": "愛樂之城 Pro"},
    "en-US": {"name": "AiYue Pro"},
    "fr-FR": {"name": "AiYue Pro"},
}

SUBSCRIPTION_LOCALIZATIONS = {
    "zh-Hans": {
        "name": "爱乐之城 Pro 月度会员",
        "description": "解锁全曲无损播放、Audius、实时电台、网盘 NAS 源及全部 Pro 功能",
    },
    "zh-Hant": {
        "name": "愛樂之城 Pro 月度會員",
        "description": "解鎖全曲無損播放、Audius、即時電台、雲端 NAS 源與全部 Pro 功能",
    },
    "en-US": {
        "name": "AiYue Pro Monthly",
        "description": "Full songs, Audius, live radio, NAS/WebDAV & Pro EQ",
    },
    "fr-FR": {
        "name": "AiYue Pro Mensuel",
        "description": "Titres complets, Audius, radios, NAS et égaliseur Pro",
    },
}

REVIEW_NOTE = (
    'Open the "My" tab or "Sources" tab and tap the AiYue Pro banner '
    "to view the $9.9/month auto-renewable subscription paywall."
)


def validate_localization_limits() -> None:
    for locale, attrs in GROUP_LOCALIZATIONS.items():
        name = attrs["name"]
        if not name or len(name) > 75:
            raise ValueError(f"订阅组本地化名称长度无效 ({locale}): {len(name)}")
    for locale, attrs in SUBSCRIPTION_LOCALIZATIONS.items():
        name = attrs["name"]
        desc = attrs["description"]
        if not name or len(name) > 30:
            raise ValueError(f"订阅名称超出 30 字符上限 ({locale}): {len(name)}")
        if not desc or len(desc) > 55:
            raise ValueError(f"订阅描述超出 55 字符上限 ({locale}): {len(desc)}")


def find_target_subscription(api):
    groups = api.list_all(f"apps/{APP_ID}/subscriptionGroups?limit=50")
    if not groups:
        raise RuntimeError("App Store Connect 中尚未找到任何订阅组，请先在后台创建订阅组。")

    matched_group = None
    matched_sub = None
    for group in groups:
        subs = api.list_all(f"subscriptionGroups/{group['id']}/subscriptions?limit=50")
        for sub in subs:
            attrs = sub.get("attributes", {})
            if attrs.get("productId") == EXPECTED_PRODUCT_ID:
                return group, sub
            if attrs.get("name") == EXPECTED_SUB_NAME and matched_sub is None:
                matched_group, matched_sub = group, sub
        if group.get("attributes", {}).get("referenceName") == EXPECTED_GROUP_NAME and matched_group is None:
            matched_group = group

    if matched_group and matched_sub:
        return matched_group, matched_sub
    raise RuntimeError(
        f"未找到产品 ID 为 {EXPECTED_PRODUCT_ID} 或参考名称为 {EXPECTED_SUB_NAME} 的订阅项目。"
    )


def upsert_group_localizations(api, group_id: str) -> list[dict]:
    existing = api.list_all(f"subscriptionGroups/{group_id}/subscriptionGroupLocalizations?limit=50")
    by_locale = {item["attributes"]["locale"]: item for item in existing}
    results = []
    for locale, attrs in GROUP_LOCALIZATIONS.items():
        if locale in by_locale:
            loc_id = by_locale[locale]["id"]
            if by_locale[locale]["attributes"].get("name") == attrs["name"]:
                results.append({"locale": locale, "action": "unchanged", "id": loc_id})
                continue
            api.call(
                f"subscriptionGroupLocalizations/{loc_id}",
                "PATCH",
                {"data": {"type": "subscriptionGroupLocalizations", "id": loc_id, "attributes": dict(attrs)}},
            )
            results.append({"locale": locale, "action": "patched", "id": loc_id})
        else:
            created = api.call(
                "subscriptionGroupLocalizations",
                "POST",
                {
                    "data": {
                        "type": "subscriptionGroupLocalizations",
                        "attributes": {"locale": locale, **attrs},
                        "relationships": {
                            "subscriptionGroup": {
                                "data": {"type": "subscriptionGroups", "id": group_id}
                            }
                        },
                    }
                },
            )["data"]
            results.append({"locale": locale, "action": "created", "id": created["id"]})
    return results


def upsert_subscription_localizations(api, sub_id: str) -> list[dict]:
    existing = api.list_all(f"subscriptions/{sub_id}/subscriptionLocalizations?limit=50")
    by_locale = {item["attributes"]["locale"]: item for item in existing}
    results = []
    for locale, attrs in SUBSCRIPTION_LOCALIZATIONS.items():
        if locale in by_locale:
            loc_id = by_locale[locale]["id"]
            cur = by_locale[locale]["attributes"]
            if cur.get("name") == attrs["name"] and cur.get("description") == attrs["description"]:
                results.append({"locale": locale, "action": "unchanged", "id": loc_id})
                continue
            api.call(
                f"subscriptionLocalizations/{loc_id}",
                "PATCH",
                {"data": {"type": "subscriptionLocalizations", "id": loc_id, "attributes": dict(attrs)}},
            )
            results.append({"locale": locale, "action": "patched", "id": loc_id})
        else:
            created = api.call(
                "subscriptionLocalizations",
                "POST",
                {
                    "data": {
                        "type": "subscriptionLocalizations",
                        "attributes": {"locale": locale, **attrs},
                        "relationships": {
                            "subscription": {
                                "data": {"type": "subscriptions", "id": sub_id}
                            }
                        },
                    }
                },
            )["data"]
            results.append({"locale": locale, "action": "created", "id": created["id"]})
    return results


def update_subscription_attributes(api, sub: dict) -> dict:
    sub_id = sub["id"]
    cur_attrs = sub.get("attributes", {})
    patch_attrs = {}
    if cur_attrs.get("reviewNote") != REVIEW_NOTE:
        patch_attrs["reviewNote"] = REVIEW_NOTE
    if not cur_attrs.get("subscriptionPeriod"):
        patch_attrs["subscriptionPeriod"] = "ONE_MONTH"
    if not patch_attrs:
        return {"action": "unchanged"}
    api.call(
        f"subscriptions/{sub_id}",
        "PATCH",
        {"data": {"type": "subscriptions", "id": sub_id, "attributes": patch_attrs}},
    )
    return {"action": "patched", "fields": sorted(patch_attrs.keys())}


def ensure_review_screenshot(api, sub_id: str, screenshot_path: Path = DEFAULT_REVIEW_SCREENSHOT) -> dict:
    try:
        current = api.call(f"subscriptions/{sub_id}/appStoreReviewScreenshot").get("data")
    except RuntimeError:
        current = None
    if current and current.get("id"):
        return {
            "action": "existing",
            "id": current["id"],
            "fileName": current.get("attributes", {}).get("fileName"),
        }
    if not screenshot_path.exists():
        raise FileNotFoundError(f"审阅截图不存在：{screenshot_path}")
    data = screenshot_path.read_bytes()
    checksum = hashlib.md5(data).hexdigest()
    created = api.call(
        "subscriptionAppStoreReviewScreenshots",
        "POST",
        {
            "data": {
                "type": "subscriptionAppStoreReviewScreenshots",
                "attributes": {
                    "fileName": screenshot_path.name,
                    "fileSize": len(data),
                },
                "relationships": {
                    "subscription": {
                        "data": {"type": "subscriptions", "id": sub_id}
                    }
                },
            }
        },
    )["data"]
    for op in created["attributes"].get("uploadOperations", []):
        headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
        chunk = data[op["offset"]: op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, headers=headers, method=op["method"])
        with urllib.request.urlopen(req, timeout=120) as resp:
            resp.read()
    committed = api.call(
        f"subscriptionAppStoreReviewScreenshots/{created['id']}",
        "PATCH",
        {
            "data": {
                "type": "subscriptionAppStoreReviewScreenshots",
                "id": created["id"],
                "attributes": {
                    "uploaded": True,
                    "sourceFileChecksum": checksum,
                },
            }
        },
    )["data"]
    return {
        "action": "uploaded",
        "id": committed["id"],
        "fileName": screenshot_path.name,
    }


def ensure_subscription_availability(api, sub_id: str, apply: bool = True) -> dict:
    existing = None
    try:
        existing = api.call(f"subscriptions/{sub_id}/subscriptionAvailability").get("data")
    except RuntimeError:
        existing = None

    if existing and existing.get("id"):
        avail_id = existing["id"]
        try:
            territories = api.list_all(
                f"subscriptionAvailabilities/{avail_id}/availableTerritories?limit=200"
            )
            codes = {t["id"] for t in territories}
        except RuntimeError:
            codes = set()
        # Keep non-CHN storefronts only when the main app is not published in mainland China.
        if ("USA" in codes and "CHN" not in codes) or not apply:
            return {
                "action": "existing",
                "id": avail_id,
                "availableInNewTerritories": existing.get("attributes", {}).get("availableInNewTerritories"),
                "territoryCount": len(codes),
                "includesUSA": "USA" in codes,
                "includesCHN": "CHN" in codes,
            }

    if not apply:
        return {"action": "missing"}

    all_territories = api.list_all("territories?limit=200")
    target_territories = [t for t in all_territories if t["id"] != "CHN"]
    created = api.call(
        "subscriptionAvailabilities",
        "POST",
        {
            "data": {
                "type": "subscriptionAvailabilities",
                "attributes": {"availableInNewTerritories": True},
                "relationships": {
                    "subscription": {"data": {"type": "subscriptions", "id": sub_id}},
                    "availableTerritories": {
                        "data": [{"type": "territories", "id": t["id"]} for t in target_territories]
                    },
                },
            }
        },
    )["data"]
    return {
        "action": "updated" if existing else "created",
        "id": created["id"],
        "territoryCount": len(target_territories),
        "includesUSA": any(t["id"] == "USA" for t in target_territories),
        "includesCHN": any(t["id"] == "CHN" for t in target_territories),
    }


def inspect_subscription_prices(api, sub_id: str) -> dict:
    try:
        prices = api.list_all(f"subscriptions/{sub_id}/prices?limit=50&include=territory")
        start_dates = sorted({
            p.get("attributes", {}).get("startDate")
            for p in prices
            if p.get("attributes", {}).get("startDate") is not None
        })
        usa_detail = None
        try:
            usa_resp = api.call(
                f"subscriptions/{sub_id}/prices?filter[territory]=USA&include=subscriptionPricePoint,territory"
            )
            usa_items = usa_resp.get("data", [])
            included_points = {
                item["id"]: item.get("attributes", {})
                for item in usa_resp.get("included", [])
                if item.get("type") == "subscriptionPricePoints"
            }
            if usa_items:
                p0 = usa_items[0]
                pp_id = (
                    p0.get("relationships", {})
                    .get("subscriptionPricePoint", {})
                    .get("data", {})
                    .get("id")
                )
                usa_detail = {
                    "count": len(usa_items),
                    "startDate": p0.get("attributes", {}).get("startDate"),
                    "preserved": p0.get("attributes", {}).get("preserved"),
                    "customerPrice": included_points.get(pp_id, {}).get("customerPrice"),
                    "proceeds": included_points.get(pp_id, {}).get("proceeds"),
                }
        except RuntimeError as exc:
            usa_detail = {"error": str(exc)}
        return {"count": len(prices), "startDates": start_dates[:5], "usa": usa_detail}
    except RuntimeError as exc:
        return {"error": str(exc)}


def call_v2_json(api, path: str) -> dict:
    if not hasattr(api, "token"):
        return api.call(f"v2/{path}")
    req = urllib.request.Request(
        "https://api.appstoreconnect.apple.com/v2/" + path,
        headers={"Authorization": "Bearer " + api.token, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw = resp.read()
        return json.loads(raw) if raw else {}


def inspect_app_availability(api) -> dict:
    try:
        avail = api.call(f"apps/{APP_ID}/appAvailabilityV2").get("data")
        if not avail or not avail.get("id"):
            return {"status": "missing"}
        payload = call_v2_json(
            api,
            f"appAvailabilities/{avail['id']}/territoryAvailabilities?limit=200&include=territory",
        )
        summary = {}
        for item in payload.get("data", []):
            rel_id = (
                item.get("relationships", {})
                .get("territory", {})
                .get("data", {})
                .get("id")
            )
            if rel_id in {"USA", "CHN"}:
                summary[rel_id] = item.get("attributes", {}).get("available")
        return {
            "id": avail["id"],
            "availableInNewTerritories": avail.get("attributes", {}).get("availableInNewTerritories"),
            "territoryCount": len(payload.get("data", [])),
            "usaChn": summary,
        }
    except Exception as exc:
        return {"error": str(exc)}


def inspect_bundle_capabilities(api) -> dict:
    try:
        resp = api.call(f"bundleIds?filter[identifier]={BUNDLE_ID}&include=bundleIdCapabilities")
        included = {item["id"]: item for item in resp.get("included", [])}
        bundles = []
        exact_caps = []
        exact_id = None
        for b in resp.get("data", []):
            ident = b.get("attributes", {}).get("identifier")
            cap_refs = (b.get("relationships", {}).get("bundleIdCapabilities") or {}).get("data") or []
            b_caps = sorted({
                included.get(ref["id"], {}).get("attributes", {}).get("capabilityType")
                for ref in cap_refs
                if included.get(ref["id"], {}).get("attributes", {}).get("capabilityType")
            })
            if not b_caps and len(resp.get("data", [])) == 1:
                b_caps = sorted({
                    item.get("attributes", {}).get("capabilityType")
                    for item in included.values()
                    if item.get("attributes", {}).get("capabilityType")
                })
            bundles.append({"id": b["id"], "identifier": ident, "capabilities": b_caps})
            if ident == BUNDLE_ID or (ident is None and len(resp.get("data", [])) == 1):
                exact_caps = b_caps
                exact_id = b["id"]
        profiles = []
        if exact_id:
            try:
                p_resp = api.call(f"bundleIds/{exact_id}/profiles?limit=20")
                for p in p_resp.get("data", []):
                    attrs = p.get("attributes", {})
                    profiles.append({
                        "id": p["id"],
                        "name": attrs.get("name"),
                        "type": attrs.get("profileType"),
                        "state": attrs.get("profileState"),
                        "createdDate": attrs.get("createdDate"),
                        "expirationDate": attrs.get("expirationDate"),
                    })
            except RuntimeError as exc:
                profiles = [{"error": str(exc)}]
        return {
            "bundleRecordCount": len(resp.get("data", [])),
            "bundles": bundles,
            "capabilities": exact_caps,
            "hasInAppPurchase": "IN_APP_PURCHASE" in exact_caps,
            "profiles": profiles,
        }
    except RuntimeError as exc:
        return {"error": str(exc)}


def ensure_draft_version(api, version_string: str = "0.2.4", apply: bool = True) -> dict:
    versions = api.list_all(f"apps/{APP_ID}/appStoreVersions?filter[platform]=IOS&limit=50")
    for ver in versions:
        attrs = ver.get("attributes", {})
        if attrs.get("versionString") == version_string:
            return {
                "action": "existing",
                "id": ver["id"],
                "versionString": version_string,
                "state": attrs.get("appStoreState"),
            }
    if not apply:
        return {"action": "missing", "versionString": version_string}
    created = api.call(
        "appStoreVersions",
        "POST",
        {
            "data": {
                "type": "appStoreVersions",
                "attributes": {
                    "platform": "IOS",
                    "versionString": version_string,
                },
                "relationships": {
                    "app": {"data": {"type": "apps", "id": APP_ID}},
                },
            }
        },
    )["data"]
    return {
        "action": "created",
        "id": created["id"],
        "versionString": version_string,
        "state": created.get("attributes", {}).get("appStoreState"),
    }


def cleanup_standalone_subscription_draft(api, apply: bool = True) -> dict:
    try:
        resp = api.call(
            f"apps/{APP_ID}/reviewSubmissions?filter[platform]=IOS&limit=20&include=items"
        )
    except RuntimeError as exc:
        return {"error": str(exc)}
    submissions = resp.get("data", [])
    included = resp.get("included", [])
    summary = [
        {
            "id": s["id"],
            "state": s.get("attributes", {}).get("state"),
            "submittedDate": s.get("attributes", {}).get("submittedDate"),
        }
        for s in submissions
    ]
    items_summary = []
    removed = []
    for item in included:
        if item.get("type") != "reviewSubmissionItems":
            continue
        rels = item.get("relationships", {})
        non_empty_rels = [k for k, v in rels.items() if (v or {}).get("data")]
        items_summary.append({
            "id": item["id"],
            "state": item.get("attributes", {}).get("state"),
            "rels": non_empty_rels,
        })
        has_version = bool((rels.get("appStoreVersion") or {}).get("data"))
        has_sub_group = bool((rels.get("subscriptionGroup") or {}).get("data"))
        if has_sub_group and not has_version:
            if apply:
                try:
                    api.call(f"reviewSubmissionItems/{item['id']}", "DELETE")
                    removed.append(item["id"])
                except RuntimeError as exc:
                    return {
                        "submissionCount": len(submissions),
                        "submissions": summary,
                        "items": items_summary,
                        "removed": removed,
                        "error": str(exc),
                    }
    return {
        "submissionCount": len(submissions),
        "submissions": summary,
        "items": items_summary,
        "removed": removed,
    }


def sync_subscription(api, apply: bool = True, screenshot_path: Path = DEFAULT_REVIEW_SCREENSHOT) -> dict:
    validate_localization_limits()
    app = api.call(f"apps/{APP_ID}")["data"]
    if app["attributes"].get("bundleId") != BUNDLE_ID:
        raise RuntimeError(f"应用 Bundle ID 不符：{app['attributes'].get('bundleId')}")

    group, sub = find_target_subscription(api)
    sub_id = sub["id"]
    group_id = group["id"]
    report = {
        "appId": APP_ID,
        "bundleId": BUNDLE_ID,
        "groupId": group_id,
        "groupReferenceName": group["attributes"].get("referenceName"),
        "subscriptionId": sub_id,
        "productId": sub["attributes"].get("productId"),
        "productIdMatchesExpected": sub["attributes"].get("productId") == EXPECTED_PRODUCT_ID,
        "initialState": sub["attributes"].get("state"),
        "subscriptionPeriod": sub["attributes"].get("subscriptionPeriod"),
        "groupLevel": sub["attributes"].get("groupLevel"),
        "applied": apply,
    }
    if not apply:
        report["availability"] = ensure_subscription_availability(api, sub_id, apply=False)
        report["prices"] = inspect_subscription_prices(api, sub_id)
        report["appAvailability"] = inspect_app_availability(api)
        report["bundleCapabilities"] = inspect_bundle_capabilities(api)
        report["draftVersion"] = ensure_draft_version(api, apply=False)
        return report

    report["groupLocalizations"] = upsert_group_localizations(api, group_id)
    report["subscriptionLocalizations"] = upsert_subscription_localizations(api, sub_id)
    report["subscriptionAttributes"] = update_subscription_attributes(api, sub)
    report["reviewScreenshot"] = ensure_review_screenshot(api, sub_id, screenshot_path=screenshot_path)
    report["availability"] = ensure_subscription_availability(api, sub_id, apply=True)
    report["prices"] = inspect_subscription_prices(api, sub_id)
    report["appAvailability"] = inspect_app_availability(api)
    report["bundleCapabilities"] = inspect_bundle_capabilities(api)
    report["draftVersion"] = ensure_draft_version(api, apply=True)
    report["standaloneDraftCleanup"] = cleanup_standalone_subscription_draft(api, apply=True)

    refreshed = api.call(f"subscriptions/{sub_id}")["data"]["attributes"]
    report["finalState"] = refreshed.get("state")
    report["subscriptionPeriod"] = refreshed.get("subscriptionPeriod")
    report["submittedForReview"] = False
    return report


def main() -> None:
    from app_store_screenshots import AppleAPI

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="写入 App Store Connect（默认仅检查）")
    parser.add_argument("--output", type=Path, default=ROOT / ".api-inspection/subscription-sync.json")
    args = parser.parse_args()

    api = AppleAPI()
    report = sync_subscription(api, apply=args.apply)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2), flush=True)


if __name__ == "__main__":
    main()
