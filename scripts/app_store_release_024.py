"""同步爱乐之城 0.2.4 正式提审所需的全部 App Store Connect 资料：
1. 四语版本文案（描述、关键词、推广文本、新增功能）；
2. 版本审核备注（appStoreReviewDetails.notes，说明全部接口与用途）；
3. 四语 × 三设备共 48 张真实封面宣传图；
4. 订阅本地化、审核备注与最新付费页审核截图（替换旧占位图）；
5. 可选绑定指定构建号（如 Build 77）；不自动点击提交审核。
"""
import argparse
import hashlib
import json
import time
import urllib.request
from pathlib import Path

from app_store_screenshots import (
    APP,
    EDITABLE,
    ROOT,
    image_identity,
    list_placements,
    screenshot_group,
    validate_manifest_image,
)
from app_store_subscription import (
    EXPECTED_PRODUCT_ID,
    find_target_subscription,
    upsert_group_localizations,
)

CAMPAIGN_DIR = ROOT / "marketing" / "app-store-2026-12-11"
CAMPAIGN_REFERENCE = "爱乐之城 20261211"
LOCALES = ("zh-Hans", "zh-Hant", "en-US", "fr-FR")
FORBIDDEN_KEYWORD_TOKENS = ("ipod", "iphone", "ipad")
LIMITS = {
    "description": 4000,
    "keywords": 100,
    "promotionalText": 170,
    "whatsNew": 4000,
}

SUBSCRIPTION_LOCALIZATIONS_024 = {
    "zh-Hans": {
        "name": "爱乐之城 Pro 月度会员",
        "description": "解锁全曲无损播放、实时电台、NAS 网盘源与 10 段均衡器",
    },
    "zh-Hant": {
        "name": "愛樂之城 Pro 月度會員",
        "description": "解鎖全曲無損播放、即時電台、NAS 網盤源與 10 段等化器",
    },
    "en-US": {
        "name": "AiYue Pro Monthly",
        "description": "Full lossless tracks, live radio, NAS/WebDAV & Pro EQ",
    },
    "fr-FR": {
        "name": "AiYue Pro Mensuel",
        "description": "Titres complets, radios live, NAS/WebDAV et égaliseur",
    },
}

SUBSCRIPTION_REVIEW_NOTE_024 = (
    'Open the "Me" tab or "Sources" tab and tap the AiYue Pro banner '
    "to view the $9.99/month auto-renewable subscription paywall (com.luolihao.musicalsystem.pro.monthly)."
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def entry_device_folder(entry: dict) -> str:
    parts = entry["file"].split("/")
    return parts[1] if len(parts) >= 3 else parts[0]


def validate_campaign(campaign: dict, folder: Path = CAMPAIGN_DIR):
    require(campaign.get("version") == "0.2.4", "版本号必须是 0.2.4")
    review_notes = campaign.get("reviewNotes", "")
    require(isinstance(review_notes, str) and len(review_notes.strip()) >= 80, "缺少版本审核备注 reviewNotes")
    require(len(review_notes) <= 4000, f"reviewNotes 超长：{len(review_notes)} > 4000")

    locales = campaign.get("locales") or {}
    require(set(locales) == set(LOCALES), f"本地化语言不完整：{sorted(locales)}")
    for locale, attrs in locales.items():
        for field, limit in LIMITS.items():
            value = attrs.get(field)
            require(isinstance(value, str) and value.strip(), f"{locale} 缺少字段 {field}")
            require(len(value) <= limit, f"{locale} 字段 {field} 超长：{len(value)} > {limit}")
        kw_lower = attrs["keywords"].lower()
        for forbidden in FORBIDDEN_KEYWORD_TOKENS:
            require(forbidden not in kw_lower, f"{locale} 关键词包含敏感商标词：{forbidden}")

    for locale, attrs in SUBSCRIPTION_LOCALIZATIONS_024.items():
        require(0 < len(attrs["name"]) <= 30, f"订阅名超长 ({locale})")
        require(0 < len(attrs["description"]) <= 55, f"订阅描述超长 ({locale}): {len(attrs['description'])}")

    review_shot = folder / "subscription-review-paywall.png"
    require(review_shot.exists(), f"缺少订阅审核截图：{review_shot}")

    manifest_path = folder / "文件验收清单.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    require(len(manifest) == 48, f"四语宣传图清单应为 48 张，实际 {len(manifest)}")
    for loc in LOCALES:
        loc_items = [e for e in manifest if e.get("locale") == loc]
        require(len(loc_items) == 12, f"{loc} 宣传图数量应为 12 张，实际 {len(loc_items)}")
        for dev in ("iphone-medium", "iphone-duo", "ipad-13"):
            cnt = sum(entry_device_folder(e) == dev for e in loc_items)
            require(cnt == 4, f"{loc}/{dev} 宣传图数量应为 4 张，实际 {cnt}")
    prepared = [(entry, validate_manifest_image(folder, entry)) for entry in manifest]
    return manifest, prepared


def version_state(version_resource: dict) -> str:
    attrs = version_resource["attributes"]
    return attrs.get("appStoreState", attrs.get("state", ""))


def ensure_editable_version(api, version_string: str = "0.2.4"):
    versions = api.list_all(f"apps/{APP}/appStoreVersions?filter[platform]=IOS&limit=50")
    existing_target = [v for v in versions if v["attributes"]["versionString"] == version_string]
    if existing_target:
        require(len(existing_target) == 1, f"发现多个 {version_string} 版本，停止")
        ver = existing_target[0]
        state = version_state(ver)
        require(state in EDITABLE, f"版本 {version_string} 当前状态 {state} 不可编辑，停止")
        return ver, "reused"

    created = api.call(
        "appStoreVersions",
        "POST",
        {
            "data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": version_string},
                "relationships": {"app": {"data": {"type": "apps", "id": APP}}},
            }
        },
    )["data"]
    return created, "created"


def sync_localizations(api, version_id: str, campaign: dict) -> list[dict]:
    existing = api.list_all(f"appStoreVersions/{version_id}/appStoreVersionLocalizations?limit=50")
    by_locale = {item["attributes"]["locale"]: item for item in existing}
    results = []
    for locale in LOCALES:
        attrs = dict(campaign["locales"][locale])
        if locale in by_locale:
            loc_id = by_locale[locale]["id"]
            saved = api.call(
                f"appStoreVersionLocalizations/{loc_id}",
                "PATCH",
                {"data": {"type": "appStoreVersionLocalizations", "id": loc_id, "attributes": attrs}},
            )["data"]
            action = "patched"
        else:
            saved = api.call(
                "appStoreVersionLocalizations",
                "POST",
                {
                    "data": {
                        "type": "appStoreVersionLocalizations",
                        "attributes": {"locale": locale, **attrs},
                        "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}},
                    }
                },
            )["data"]
            action = "created"
        results.append(saved)
        print(f"版本资料已同步 [{locale}] ({action}): {saved['id']}", flush=True)

    readback = {
        item["attributes"]["locale"]: item["attributes"]
        for item in api.list_all(f"appStoreVersions/{version_id}/appStoreVersionLocalizations?limit=50")
    }
    for locale in LOCALES:
        require(locale in readback, f"回读缺少语言 {locale}")
        for field, expected_value in campaign["locales"][locale].items():
            require(readback[locale].get(field) == expected_value, f"{locale} 字段 {field} 回读不一致")
    return results


def sync_version_review_notes(api, version_id: str, notes: str) -> dict:
    existing = None
    try:
        existing = api.call(f"appStoreVersions/{version_id}/appStoreReviewDetail").get("data")
    except RuntimeError:
        existing = None

    if existing and existing.get("id"):
        detail_id = existing["id"]
        saved = api.call(
            f"appStoreReviewDetails/{detail_id}",
            "PATCH",
            {
                "data": {
                    "type": "appStoreReviewDetails",
                    "id": detail_id,
                    "attributes": {
                        "notes": notes,
                        "demoAccountRequired": False,
                    },
                }
            },
        )["data"]
        print(f"版本 Review Note 已更新：{saved['id']}", flush=True)
        return {"action": "patched", "id": saved["id"]}

    created = api.call(
        "appStoreReviewDetails",
        "POST",
        {
            "data": {
                "type": "appStoreReviewDetails",
                "attributes": {
                    "notes": notes,
                    "demoAccountRequired": False,
                },
                "relationships": {
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}
                },
            }
        },
    )["data"]
    print(f"版本 Review Note 已创建：{created['id']}", flush=True)
    return {"action": "created", "id": created["id"]}


def sync_subscription_024(api, review_screenshot_path: Path) -> dict:
    group, sub = find_target_subscription(api)
    sub_id = sub["id"]
    group_locs = upsert_group_localizations(api, group["id"])

    existing_locs = api.list_all(f"subscriptions/{sub_id}/subscriptionLocalizations?limit=50")
    by_locale = {item["attributes"]["locale"]: item for item in existing_locs}
    sub_locs = []
    for locale, attrs in SUBSCRIPTION_LOCALIZATIONS_024.items():
        if locale in by_locale:
            loc_id = by_locale[locale]["id"]
            api.call(
                f"subscriptionLocalizations/{loc_id}",
                "PATCH",
                {"data": {"type": "subscriptionLocalizations", "id": loc_id, "attributes": dict(attrs)}},
            )
            sub_locs.append({"locale": locale, "action": "patched", "id": loc_id})
        else:
            created = api.call(
                "subscriptionLocalizations",
                "POST",
                {
                    "data": {
                        "type": "subscriptionLocalizations",
                        "attributes": {"locale": locale, **attrs},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub_id}}},
                    }
                },
            )["data"]
            sub_locs.append({"locale": locale, "action": "created", "id": created["id"]})

    api.call(
        f"subscriptions/{sub_id}",
        "PATCH",
        {
            "data": {
                "type": "subscriptions",
                "id": sub_id,
                "attributes": {"reviewNote": SUBSCRIPTION_REVIEW_NOTE_024},
            }
        },
    )

    # 替换旧占位审核截图为 0.2.4 真实 Pro 付费页截图
    data = review_screenshot_path.read_bytes()
    checksum = hashlib.md5(data).hexdigest()
    target_filename = f"v024-{checksum[:8]}-{review_screenshot_path.name}"
    try:
        current_shot = api.call(f"subscriptions/{sub_id}/appStoreReviewScreenshot").get("data")
    except RuntimeError:
        current_shot = None

    if current_shot and current_shot.get("attributes", {}).get("fileName") == target_filename:
        shot_report = {"action": "existing", "id": current_shot["id"], "fileName": target_filename}
    else:
        if current_shot and current_shot.get("id"):
            api.call(f"subscriptionAppStoreReviewScreenshots/{current_shot['id']}", "DELETE")
            print("已删除旧订阅审阅截图：", current_shot["id"], flush=True)
        created = api.call(
            "subscriptionAppStoreReviewScreenshots",
            "POST",
            {
                "data": {
                    "type": "subscriptionAppStoreReviewScreenshots",
                    "attributes": {"fileName": target_filename, "fileSize": len(data)},
                    "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub_id}}},
                }
            },
        )["data"]
        for op in created["attributes"].get("uploadOperations", []):
            headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            chunk = data[op["offset"] : op["offset"] + op["length"]]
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
                    "attributes": {"uploaded": True, "sourceFileChecksum": checksum},
                }
            },
        )["data"]
        print("已上传最新订阅审核截图：", target_filename, flush=True)
        shot_report = {"action": "uploaded", "id": committed["id"], "fileName": target_filename}

    return {
        "productId": EXPECTED_PRODUCT_ID,
        "subscriptionId": sub_id,
        "groupLocalizations": group_locs,
        "subscriptionLocalizations": sub_locs,
        "reviewScreenshot": shot_report,
    }


def upload_campaign_images(api, prepared: list[tuple[dict, bytes]]) -> list[tuple[dict, str]]:
    library = api.call(f"apps/{APP}/assetLibrary")["data"]["id"]
    specs = api.call("appAssetLibraryRefData")["data"][0]["attributes"]["imageSpecs"]
    existing = api.list_all(f"appAssetLibraries/{library}/images?limit=200")
    by_name = {item["attributes"]["fileName"]: item for item in existing}

    selected = []
    for entry, data in prepared:
        width, height = entry["width"], entry["height"]
        matched = [
            s
            for s in specs
            if s["dimensions"]["minWidth"] <= width <= s["dimensions"]["maxWidth"]
            and s["dimensions"]["minHeight"] <= height <= s["dimensions"]["maxHeight"]
        ]
        require(bool(matched), f"Apple 素材规格中未匹配尺寸 {width}x{height}")

        filename = "v024-" + entry["file"].replace("/", "-")
        loc_tag = entry.get("locale", "zh-Hans")
        reference = f"{CAMPAIGN_REFERENCE} {loc_tag} {entry['title']} {width}x{height} {entry['sha256'][:12]}"
        item = by_name.get(filename)
        if item and item["attributes"].get("referenceName") == reference:
            selected.append((entry, item["id"]))
            print("复用已有素材：", filename, flush=True)
            continue

        if item:
            filename = f"v024-{entry['sha256'][:6]}-" + entry["file"].replace("/", "-")
            item = by_name.get(filename)

        if not item:
            item = api.call(
                "appAssetLibraryImages",
                "POST",
                {
                    "data": {
                        "type": "appAssetLibraryImages",
                        "attributes": {
                            "fileName": filename,
                            "fileSize": len(data),
                            "category": "APP_SCREENSHOTS_AND_PREVIEWS",
                            "referenceName": reference,
                        },
                        "relationships": {"assetLibrary": {"data": {"type": "appAssetLibraries", "id": library}}},
                    }
                },
            )["data"]
            for op in item["attributes"]["uploadOperations"]:
                req = urllib.request.Request(
                    op["url"],
                    data=data[op["offset"] : op["offset"] + op["length"]],
                    headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])},
                    method=op["method"],
                )
                with urllib.request.urlopen(req, timeout=120) as resp:
                    resp.read()
            api.call(
                f"appAssetLibraryImages/{item['id']}",
                "PATCH",
                {"data": {"type": "appAssetLibraryImages", "id": item["id"], "attributes": {"uploaded": True}}},
            )
            print("素材已上传：", filename, flush=True)
        selected.append((entry, item["id"]))

    for _ in range(24):
        states = [(entry, api.call(f"appAssetLibraryImages/{identity}")["data"]) for entry, identity in selected]
        pending = sum(1 for _, s in states if s["attributes"]["state"] not in {"PREPARE_FOR_SUBMISSION", "APPROVED", "FAILED"})
        print(f"素材处理进度：{len(states) - pending}/{len(states)} 已就绪", flush=True)
        if any(s["attributes"]["state"] == "FAILED" for _, s in states):
            raise RuntimeError("Apple 素材处理失败：" + json.dumps([s["attributes"].get("stateDetails") for _, s in states if s["attributes"]["state"] == "FAILED"], ensure_ascii=False))
        if pending == 0:
            return selected
        time.sleep(10)
    raise RuntimeError("等待 Apple 素材处理超时")


def sync_placements_for_locale(api, locale_resource: dict, selected: list[tuple[dict, str]]) -> dict:
    locale_id = locale_resource["id"]
    locale_code = locale_resource["attributes"]["locale"]
    grouped_expected: dict[str, list[str]] = {}
    for entry, image_id in selected:
        if entry.get("locale") != locale_code:
            continue
        group = screenshot_group(f"{entry_device_folder(entry)}/poster.png")
        grouped_expected.setdefault(group, []).append(image_id)
    require(
        set(grouped_expected) == {"IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE", "IPHONE_DUO_PROFILE", "IPAD_13_PROFILE"},
        f"{locale_code} 缺少对应设备分组截图：{grouped_expected}",
    )

    order_verified = {}
    for group, expected_ids in grouped_expected.items():
        current = list_placements(api, locale_id, group)
        kept_by_image = {}
        for placement in current:
            img_id = image_identity(placement)
            if img_id in expected_ids and img_id not in kept_by_image:
                kept_by_image[img_id] = placement
            else:
                api.call(f"appAssetLibraryPlacements/{placement['id']}", "DELETE")

        for img_id in expected_ids:
            if img_id not in kept_by_image:
                created = api.call(
                    "appAssetLibraryPlacements",
                    "POST",
                    {
                        "data": {
                            "type": "appAssetLibraryPlacements",
                            "attributes": {"placementType": "APP_SCREENSHOT", "placementGroup": group},
                            "relationships": {
                                "image": {"data": {"type": "appAssetLibraryImages", "id": img_id}},
                                "appStoreVersionLocalization": {
                                    "data": {"type": "appStoreVersionLocalizations", "id": locale_id}
                                },
                            },
                        }
                    },
                )["data"]
                kept_by_image[img_id] = created

        ordered = [kept_by_image[img_id] for img_id in expected_ids]
        api.call(
            "appAssetLibraryPlacementOrderingRequests",
            "POST",
            {
                "data": {
                    "type": "appAssetLibraryPlacementOrderingRequests",
                    "attributes": {"placementGroup": group},
                    "relationships": {
                        "orderedPlacements": {
                            "data": [{"type": "appAssetLibraryPlacements", "id": p["id"]} for p in ordered]
                        },
                        "appStoreVersionLocalization": {
                            "data": {"type": "appStoreVersionLocalizations", "id": locale_id}
                        },
                    },
                }
            },
        )
        confirmed = list_placements(api, locale_id, group)
        actual_ids = [image_identity(p) for p in confirmed]
        require(actual_ids == expected_ids, f"{locale_code} {group} 回读位置顺序不一致")
        order_verified[group] = True

    return {"locale": locale_code, "localizationId": locale_id, "groupsVerified": order_verified}


def try_attach_build(api, version_id: str, build_number: str) -> dict:
    builds = api.list_all(
        f"builds?filter[app]={APP}&filter[preReleaseVersion.version]=0.2.4&filter[version]={build_number}&limit=10"
    )
    if not builds:
        return {"action": "not_found_yet", "buildNumber": build_number}
    build = builds[0]
    state = build.get("attributes", {}).get("processingState", "")
    if state != "VALID":
        return {"action": "still_processing", "buildNumber": build_number, "processingState": state}
    api.call(
        f"appStoreVersions/{version_id}/relationships/build",
        "PATCH",
        {"data": {"type": "builds", "id": build["id"]}},
    )
    print(f"已为版本 0.2.4 绑定正式构建 Build {build_number} ({build['id']})", flush=True)
    return {"action": "attached", "buildNumber": build_number, "buildId": build["id"]}


def main():
    from app_store_screenshots import AppleAPI

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=["validate", "sync"])
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--build", default="77", help="若该构建已处理完成，则自动绑定到 0.2.4 版本")
    args = parser.parse_args()

    campaign = json.loads((CAMPAIGN_DIR / "localizations/0.2.4.json").read_text(encoding="utf-8"))
    manifest, prepared = validate_campaign(campaign)
    print(f"0.2.4 本地文案与 48 张宣传图校验通过。", flush=True)

    if args.operation == "validate" or not args.apply:
        return

    out_dir = ROOT / ".api-inspection"
    out_dir.mkdir(exist_ok=True)
    api = AppleAPI()

    version, version_action = ensure_editable_version(api, "0.2.4")
    print(f"目标版本 0.2.4 ({version_action}): {version['id']}", flush=True)
    locale_resources = sync_localizations(api, version["id"], campaign)
    review_detail_report = sync_version_review_notes(api, version["id"], campaign["reviewNotes"])
    sub_report = sync_subscription_024(api, CAMPAIGN_DIR / "subscription-review-paywall.png")
    selected = upload_campaign_images(api, prepared)
    placement_reports = [sync_placements_for_locale(api, loc, selected) for loc in locale_resources]
    build_report = try_attach_build(api, version["id"], args.build)

    report = {
        "app": APP,
        "version": "0.2.4",
        "versionId": version["id"],
        "versionAction": version_action,
        "localesVerified": [loc["attributes"]["locale"] for loc in locale_resources],
        "reviewNotes": review_detail_report,
        "subscription": sub_report,
        "imagesVerified": len(manifest),
        "placements": placement_reports,
        "build": build_report,
        "submittedForReview": False,
    }
    (out_dir / "store-024-verification.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print("0.2.4 商店全套同步完成：", json.dumps(report, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
