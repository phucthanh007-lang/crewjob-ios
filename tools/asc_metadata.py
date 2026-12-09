#!/usr/bin/env python3
"""Dien ho so App Store cho Wifi Net qua App Store Connect API.

Chay tren Codemagic (bien moi truong APP_STORE_CONNECT_* do integration cung cap).
Moi buoc chay doc lap: buoc nao loi thi ghi log va lam tiep buoc sau.
"""
import glob
import hashlib
import json
import os
import sys
import time

import jwt
import requests

APP_ID = os.environ.get("APP_STORE_APPLE_ID", "6844461112")
VERSION = os.environ.get("APP_VERSION", "1.0.0")
LOCALE = "vi"
API = "https://api.appstoreconnect.apple.com"

DESCRIPTION = """Wifi Net dành cho thuyền viên và người quản lý WiFi trên các tàu dùng Internet vệ tinh của Sea Connect.

Dành cho thuyền viên
• Xem dung lượng còn lại, đã dùng và tổng dung lượng của tài khoản WiFi
• Xem gói đang dùng, ngày hết hạn hoặc ngày tự gia hạn
• Biết thiết bị đang kết nối hay không
• Nhận thông báo khi sắp hết dung lượng hoặc sắp hết hạn
• Nút đăng nhập WiFi tàu nhanh, không cần nhớ tên đăng nhập và mật khẩu

Dành cho quản lý WiFi trên tàu
• Xem toàn bộ tài khoản trên tàu, ai đang online, ai sắp hết data
• Cộng thêm dung lượng (5, 10, 20 GB) cho từng tài khoản
• Ngắt kết nối, khóa hoặc mở khóa tài khoản

Tài khoản do quản lý WiFi trên tàu cấp. Ứng dụng không bán gói và không thu tiền trong app. Chỉ dùng được khi tàu của bạn đang dùng dịch vụ Wifi Net."""

PROMO = ("Xem ngay dung lượng WiFi còn lại, gói và hạn dùng trên tàu. "
         "Nhận nhắc khi sắp hết data để không bị mất kết nối giữa biển.")
KEYWORDS = "wifi tàu,thuyền viên,starlink,dung lượng,internet tàu biển,hàng hải,đại phó,crew"
SUBTITLE = "Dung lượng WiFi trên tàu"
SUPPORT_URL = "https://github.com/phucthanh007-lang/crewjob-ios/blob/wifinet/SUPPORT.md"
PRIVACY_URL = "https://103-183-120-209.sslip.io/privacy/"
COPYRIGHT = "2026 Sea Connect"

REVIEW_NOTES = """Wifi Net is a companion app for crew members and WiFi managers on merchant ships that use the Sea Connect onboard satellite Internet service (MikroTik hotspot + Starlink). Accounts are issued by the ship's WiFi manager; there is no self-registration and no payment in the app.

What the app does: shows the WiFi account's remaining data, plan and expiry; sends local notifications when data is low or the account is about to expire; for ship WiFi managers, lists the accounts on their ship and lets them add data (5/10/20 GB), disconnect, lock or unlock an account.

Demo account (crew member): see the username/password fields above. It is a live test account on our test ship and works over normal Internet.

The button "Đăng nhập WiFi tàu" (Log in to ship WiFi) opens the ship's captive-portal login page and only works when the phone is connected to the ship's WiFi, so it cannot be tested on land; every other screen works over normal Internet.

The app sells nothing: no in-app purchase, no digital goods, no subscription. Data top-ups by a ship manager are administrative grants of quota by the ship operator, not purchases.

The app UI is in Vietnamese because all users are Vietnamese seafarers. Backend: https://103-183-120-209.sslip.io (our own server). Privacy policy: https://103-183-120-209.sslip.io/privacy/"""

errors = []


def token():
    key = os.environ["APP_STORE_CONNECT_PRIVATE_KEY"]
    if key.startswith("@file:"):
        key = open(key[6:]).read()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["APP_STORE_CONNECT_ISSUER_ID"], "iat": now, "exp": now + 1100,
         "aud": "appstoreconnect-v1"},
        key, algorithm="ES256",
        headers={"kid": os.environ["APP_STORE_CONNECT_KEY_IDENTIFIER"], "typ": "JWT"})


TOKEN = None
TOKEN_AT = 0


def call(method, path, body=None, ok=(200, 201, 204)):
    global TOKEN, TOKEN_AT
    if TOKEN is None or time.time() - TOKEN_AT > 900:
        TOKEN, TOKEN_AT = token(), time.time()
    url = path if path.startswith("http") else API + path
    r = requests.request(method, url, headers={"Authorization": "Bearer " + TOKEN,
                                               "Content-Type": "application/json"},
                         data=json.dumps(body) if body is not None else None, timeout=60)
    if r.status_code not in ok:
        raise RuntimeError(f"{method} {path} -> {r.status_code}: {r.text[:800]}")
    return r.json() if r.text else {}


def step(name):
    def deco(fn):
        def run(*a, **k):
            print(f"\n=== {name} ===", flush=True)
            try:
                res = fn(*a, **k)
                print(f"OK: {name}", flush=True)
                return res
            except Exception as e:  # noqa
                print(f"LOI: {name}: {e}", flush=True)
                errors.append(name)
                return None
        return run
    return deco


@step("Phien ban App Store")
def ensure_version():
    vs = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS&limit=10")["data"]
    for v in vs:
        print(" ", v["id"], v["attributes"].get("versionString"), v["attributes"].get("appStoreState"))
    editable = [v for v in vs if v["attributes"].get("appStoreState") in
                ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")]
    if editable:
        v = editable[0]
        call("PATCH", f"/v1/appStoreVersions/{v['id']}", {"data": {
            "type": "appStoreVersions", "id": v["id"],
            "attributes": {"versionString": VERSION, "copyright": COPYRIGHT, "releaseType": "AFTER_APPROVAL"}}})
        return v["id"]
    v = call("POST", "/v1/appStoreVersions", {"data": {
        "type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": VERSION, "copyright": COPYRIGHT,
                       "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
    return v["id"]


@step("Mo ta, tu khoa, URL ho tro")
def version_localization(vid):
    locs = call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]
    for l in locs:
        print("  locale:", l["attributes"]["locale"])
    loc = next((l for l in locs if l["attributes"]["locale"].lower().startswith(LOCALE)), None)
    attrs = {"description": DESCRIPTION, "keywords": KEYWORDS, "promotionalText": PROMO,
             "supportUrl": SUPPORT_URL}
    if loc:
        call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {
            "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})
        return loc["id"]
    attrs["locale"] = LOCALE
    loc = call("POST", "/v1/appStoreVersionLocalizations", {"data": {
        "type": "appStoreVersionLocalizations", "attributes": attrs,
        "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})["data"]
    return loc["id"]


@step("App info: phu de, danh muc, chinh sach rieng tu, do tuoi")
def app_info():
    infos = call("GET", f"/v1/apps/{APP_ID}/appInfos")["data"]
    for i in infos:
        print("  appInfo", i["id"], i["attributes"].get("appStoreState") or i["attributes"].get("state"))
    info = next((i for i in infos if (i["attributes"].get("appStoreState") or i["attributes"].get("state"))
                 not in ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_INFO")), infos[0])
    iid = info["id"]
    try:
        call("PATCH", f"/v1/appInfos/{iid}", {"data": {"type": "appInfos", "id": iid, "relationships": {
            "primaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}},
            "secondaryCategory": {"data": {"type": "appCategories", "id": "TRAVEL"}}}}})
        print("  danh muc: Utilities / Travel")
    except Exception as e:
        print("  LOI danh muc:", e); errors.append("danh muc")
    try:
        locs = call("GET", f"/v1/appInfos/{iid}/appInfoLocalizations")["data"]
        loc = next((l for l in locs if l["attributes"]["locale"].lower().startswith(LOCALE)), None)
        attrs = {"name": "Wifi Net", "subtitle": SUBTITLE, "privacyPolicyUrl": PRIVACY_URL}
        if loc:
            call("PATCH", f"/v1/appInfoLocalizations/{loc['id']}", {"data": {
                "type": "appInfoLocalizations", "id": loc["id"], "attributes": attrs}})
        else:
            attrs["locale"] = LOCALE
            call("POST", "/v1/appInfoLocalizations", {"data": {
                "type": "appInfoLocalizations", "attributes": attrs,
                "relationships": {"appInfo": {"data": {"type": "appInfos", "id": iid}}}}})
        print("  ten/phu de/chinh sach rieng tu: xong")
    except Exception as e:
        print("  LOI phu de:", e); errors.append("phu de")
    try:
        age_rating(iid)
    except Exception as e:
        print("  LOI do tuoi:", e); errors.append("do tuoi")


BOOL_HINT = {"advertising", "gambling", "lootBox", "messagingAndChat", "parentalControls", "ageAssurance",
             "unrestrictedWebAccess", "userGeneratedContent", "healthOrWellnessTopics", "datingAndRelationships",
             "sharedLocation", "socialMedia", "socialMediaAgeRestricted"}
SKIP = {"kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride",
        "developerAgeRatingInfoUrl", "gracRatingClassificationNumber"}


def age_rating(iid):
    import re
    ar = call("GET", f"/v1/appInfos/{iid}/ageRatingDeclaration")["data"]
    want = {k: (False if (k in BOOL_HINT or isinstance(v, bool)) else "NONE")
            for k, v in ar["attributes"].items() if k not in SKIP}
    for _ in range(40):
        try:
            call("PATCH", f"/v1/ageRatingDeclarations/{ar['id']}", {"data": {
                "type": "ageRatingDeclarations", "id": ar["id"], "attributes": want}})
            print("  do tuoi: xong", json.dumps(want))
            return
        except Exception as e:
            msg = str(e)
            m = re.search(r"attribute '(\w+)'\. Expected a (\w+)", msg)
            if m:
                k, typ = m.group(1), m.group(2)
                want[k] = False if typ == "BOOLEAN" else "NONE"
                print("  sua kieu", k, "->", typ)
                continue
            m = re.search(r'"pointer" : "/data/attributes/(\w+)"', msg)
            if m and m.group(1) in want:
                print("  bo", m.group(1), msg[msg.find('"detail"'):msg.find('"detail"') + 200])
                want.pop(m.group(1))
                continue
            raise


@step("Quyen noi dung (content rights)")
def content_rights():
    call("PATCH", f"/v1/apps/{APP_ID}", {"data": {"type": "apps", "id": APP_ID, "attributes": {
        "contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}}})


@step("Thong tin cho nguoi duyet (khong gom mat khau)")
def review_detail(vid):
    attrs = {"contactFirstName": "Thanh", "contactLastName": "Pham", "contactPhone": "+84349714721",
             "contactEmail": "phucthanh007@gmail.com", "demoAccountName": "TEST01",
             "demoAccountRequired": True, "notes": REVIEW_NOTES}
    try:
        d = call("GET", f"/v1/appStoreVersions/{vid}/appStoreReviewDetail")["data"]
    except Exception:
        d = None
    if d:
        call("PATCH", f"/v1/appStoreReviewDetails/{d['id']}", {"data": {
            "type": "appStoreReviewDetails", "id": d["id"], "attributes": attrs}})
    else:
        call("POST", "/v1/appStoreReviewDetails", {"data": {
            "type": "appStoreReviewDetails", "attributes": attrs,
            "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})


@step("Gan ban build")
def attach_build(vid):
    bs = call("GET", f"/v1/builds?filter[app]={APP_ID}&sort=-uploadedDate&limit=10")["data"]
    for b in bs:
        print("  build", b["id"], b["attributes"].get("version"), b["attributes"].get("processingState"),
              b["attributes"].get("usesNonExemptEncryption"))
    valid = [b for b in bs if b["attributes"].get("processingState") == "VALID"]
    if not valid:
        raise RuntimeError("chua co build VALID")
    b = valid[0]
    if b["attributes"].get("usesNonExemptEncryption") is None:
        try:
            call("PATCH", f"/v1/builds/{b['id']}", {"data": {"type": "builds", "id": b["id"],
                                                             "attributes": {"usesNonExemptEncryption": False}}})
        except Exception as e:
            print("  ma hoa:", e)
    call("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build",
         {"data": {"type": "builds", "id": b["id"]}})
    print("  da gan build", b["attributes"].get("version"))


@step("Anh chup man hinh iPhone 6.9 inch")
def screenshots(loc_id, folder):
    files = sorted(glob.glob(os.path.join(folder, "*.png")))
    if not files:
        raise RuntimeError("khong thay anh trong " + folder)
    sets = call("GET", f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")["data"]
    sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
    if sset is None:
        sset = call("POST", "/v1/appScreenshotSets", {"data": {
            "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
            "relationships": {"appStoreVersionLocalization": {"data": {
                "type": "appStoreVersionLocalizations", "id": loc_id}}}}})["data"]
    old = call("GET", f"/v1/appScreenshotSets/{sset['id']}/appScreenshots")["data"]
    for o in old:
        call("DELETE", f"/v1/appScreenshots/{o['id']}")
    for f in files:
        data = open(f, "rb").read()
        shot = call("POST", "/v1/appScreenshots", {"data": {
            "type": "appScreenshots",
            "attributes": {"fileName": os.path.basename(f), "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sset["id"]}}}}})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            hdr = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            part = data[op["offset"]:op["offset"] + op["length"]]
            r = requests.request(op["method"], op["url"], headers=hdr, data=part, timeout=120)
            if r.status_code >= 300:
                raise RuntimeError(f"upload {f}: {r.status_code} {r.text[:200]}")
        call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {
            "type": "appScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        print("  da tai", os.path.basename(f))


@step("Gia: mien phi")
def pricing():
    pts = call("GET", f"/v1/apps/{APP_ID}/appPricePoints?filter[territory]=USA&limit=200")["data"]
    free = next(p for p in pts if float(p["attributes"].get("customerPrice") or 1) == 0.0)
    call("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": APP_ID}},
            "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
            "manualPrices": {"data": [{"type": "appPrices", "id": "${p0}"}]}}},
        "included": [{"type": "appPrices", "id": "${p0}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}]})


@step("Quoc gia phat hanh: tat ca")
def availability():
    terr, url = [], "/v1/territories?limit=200"
    while url:
        r = call("GET", url)
        terr += [t["id"] for t in r["data"]]
        url = r.get("links", {}).get("next")
    print("  so quoc gia:", len(terr))
    inc, refs = [], []
    for i, t in enumerate(terr):
        lid = "${t%d}" % i
        refs.append({"type": "territoryAvailabilities", "id": lid})
        inc.append({"type": "territoryAvailabilities", "id": lid, "attributes": {"available": True},
                    "relationships": {"territory": {"data": {"type": "territories", "id": t}}}})
    call("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
                 "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}},
                                   "territoryAvailabilities": {"data": refs}}},
        "included": inc})


if __name__ == "__main__" and os.environ.get("ASC_ONLY") == "agerating":
    infos = call("GET", f"/v1/apps/{APP_ID}/appInfos")["data"]
    step("Do tuoi")(age_rating)(infos[0]["id"])
    print("\nCac buoc loi:", errors or "khong co")
    sys.exit(0)

if __name__ == "__main__":
    folder = sys.argv[1] if len(sys.argv) > 1 else "shots"
    vid = ensure_version()
    if vid:
        loc = version_localization(vid)
        if loc:
            screenshots(loc, folder)
        review_detail(vid)
        attach_build(vid)
    app_info()
    content_rights()
    pricing()
    availability()
    print("\nCac buoc loi:", errors or "khong co")
