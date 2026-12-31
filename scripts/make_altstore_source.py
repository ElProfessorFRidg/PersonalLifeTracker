#!/usr/bin/env python3
"""Ajoute une version à une source AltStore (format 'versions'). Format NON vérifié contre AltStore réel : à tester sur iPhone.
usage: make_altstore_source.py --config altstore/config.json --repo owner/repo --tag v1.0.0 --ipa-url URL --size N \
       --channel stable|beta --branch-dir DIR [--date ISO] [--notes FILE]"""
import argparse, json, pathlib, datetime, re, sys, plistlib, struct, zipfile

def entitlements(binary):
    """Clés d'entitlements inscrites dans le binaire (blob XML 0xfade7171 de la signature), sans dépendre de ldid."""
    keys, at = set(), binary.find(b"\xfa\xde\x71\x71")
    while at != -1:
        size = struct.unpack(">I", binary[at + 4:at + 8])[0]
        try: keys |= set(plistlib.loads(binary[at + 8:at + size]))
        except Exception: pass
        at = binary.find(b"\xfa\xde\x71\x71", at + 4)
    return keys

def read_ipa(path):
    """AltStore refuse une app dont la version, le build ou une permission diffère de la source : tout est lu dans l'IPA."""
    ents, privacy, main = set(), {}, None
    with zipfile.ZipFile(path) as z:
        for n in z.namelist():
            if not re.match(r"^Payload/[^/]+\.app/(PlugIns/[^/]+\.appex/)?Info\.plist$", n): continue
            info = plistlib.loads(z.read(n)); base = n[:-len("Info.plist")]
            if "PlugIns/" not in n: main = info
            privacy.update({k: v for k, v in info.items() if k.endswith("UsageDescription")})
            ents |= entitlements(z.read(base + info["CFBundleExecutable"]))
    if main is None: sys.exit("IPA sans Info.plist d'app")
    return main["CFBundleShortVersionString"], main["CFBundleVersion"], \
        {"entitlements": sorted(ents - {"application-identifier", "com.apple.developer.team-identifier"}), "privacy": privacy}

ap = argparse.ArgumentParser()
ap.add_argument("--config", required=True); ap.add_argument("--repo", required=True)
ap.add_argument("--tag", required=True); ap.add_argument("--ipa-url", required=True)
ap.add_argument("--size", type=int, required=True); ap.add_argument("--channel", choices=["stable","beta"], required=True)
ap.add_argument("--branch-dir", required=True); ap.add_argument("--date"); ap.add_argument("--notes")
ap.add_argument("--build", default="1"); ap.add_argument("--ipa", help="IPA publié : version, build et permissions y sont lus")
a = ap.parse_args()
cfg = json.loads(pathlib.Path(a.config).read_text(encoding="utf-8")); app = cfg["app"]
d = pathlib.Path(a.branch_dir); d.mkdir(parents=True, exist_ok=True)
raw = f"https://raw.githubusercontent.com/{a.repo}/altstore-source"
fname = "source.json" if a.channel == "stable" else "source-beta.json"
p = d / fname
version = a.tag.lstrip("v")
if not re.match(r"^\d+\.\d+\.\d+([-.][0-9A-Za-z.]+)?$", version):
    sys.exit(f"tag invalide: {a.tag}")
shown, build, perms = version, a.build, None
if a.ipa: version, build, perms = read_ipa(a.ipa)
date = a.date or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
notes = pathlib.Path(a.notes).read_text(encoding="utf-8").strip() if a.notes else ""
src = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {
    "name": cfg["sourceName"] + (" (bêta)" if a.channel == "beta" else ""),
    "identifier": cfg["sourceIdentifier"] + (".beta" if a.channel == "beta" else ""),
    "sourceURL": f"{raw}/{fname}", "apps": [], "news": []}
entry = next((x for x in src["apps"] if x["bundleIdentifier"] == app["bundleIdentifier"]), None)
if entry is None:
    entry = {"name": app["name"], "bundleIdentifier": app["bundleIdentifier"], "developerName": app["developerName"],
             "subtitle": app["subtitle"], "localizedDescription": app["localizedDescription"],
             "iconURL": f"{raw}/icon.png", "tintColor": app["tintColor"].lstrip("#"),
             "screenshotURLs": [], "versions": [], "appPermissions": {"entitlements": [], "privacy": {}}}
    src["apps"].append(entry)
# Même bundle ID dans les deux canaux : la bêta remplace la version stable et garde les données. Seul le nom de la fiche change.
entry["name"] = app["name"] + (" Bêta" if a.channel == "beta" else "")
if perms is not None: entry["appPermissions"] = perms
entry["versions"] = [v for v in entry["versions"] if v.get("marketingVersion", v["version"]) != shown]
entry["versions"].insert(0, {"version": version, "buildVersion": build, "marketingVersion": shown, "date": date, "downloadURL": a.ipa_url,
    "size": a.size, "minOSVersion": app["minOSVersion"], "localizedDescription": notes or f"Version {shown}"})
entry["versions"].sort(key=lambda v: v["date"], reverse=True)
p.write_text(json.dumps(src, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"écrit {p} ({len(entry['versions'])} version(s))")
