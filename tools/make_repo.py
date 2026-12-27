#!/usr/bin/env python3
"""Rebuild repo.json (and icons/) from every .ipa attached to this repo's releases."""
import io, json, os, plistlib, re, subprocess, urllib.request, zipfile

def read_ipa(data):
    z = zipfile.ZipFile(io.BytesIO(data))
    info_name = next(n for n in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n))
    info = plistlib.loads(z.read(info_name))
    app_dir = info_name[:-len("Info.plist")]
    names = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {}).get("CFBundleIconFiles", [])
    icons = [i for i in z.infolist() if i.filename.endswith(".png")
             and any(i.filename.startswith(app_dir + n) for n in names)]
    icon = z.read(max(icons, key=lambda i: i.file_size)) if icons else None
    return info, icon

def build(releases, fetch, repo):
    apps = {}
    for rel in sorted(releases, key=lambda r: r.get("published_at") or "", reverse=True):
        if rel.get("draft"):
            continue
        for asset in rel["assets"]:
            if not asset["name"].lower().endswith(".ipa"):
                continue
            try:
                info, icon = read_ipa(fetch(asset["browser_download_url"]))
                bid = info["CFBundleIdentifier"]
            except (zipfile.BadZipFile, StopIteration, KeyError, plistlib.InvalidFileException) as e:
                print("skipped", asset["name"], e)
                continue
            if not re.fullmatch(r"[A-Za-z0-9._-]+", bid):
                continue
            app = {"name": info.get("CFBundleDisplayName") or info.get("CFBundleName") or bid,
                   "bundleIdentifier": bid,
                   "version": str(info.get("CFBundleShortVersionString", "1.0")),
                   "downloadURL": asset["browser_download_url"],
                   "localizedDescription": rel.get("body") or "",
                   "iconURL": ""}
            entry = {k: app[k] for k in ("version", "downloadURL", "localizedDescription")}
            if bid in apps:  # older release: another version of the same app
                apps[bid]["versions"].append(entry)
                continue
            app["versions"] = [entry]
            if icon:
                os.makedirs("icons", exist_ok=True)
                with open(f"icons/{bid}.png", "wb") as f:
                    f.write(icon)
                app["iconURL"] = f"https://raw.githubusercontent.com/{repo}/main/icons/{bid}.png"
            apps[bid] = app
    return {"name": "pucstore", "apps": list(apps.values())}

if __name__ == "__main__":
    repo = os.environ["GITHUB_REPOSITORY"]
    out = subprocess.check_output(["gh", "api", "--paginate", "--slurp", f"repos/{repo}/releases"])
    releases = [r for page in json.loads(out) for r in page]
    result = build(releases, lambda url: urllib.request.urlopen(url).read(), repo)
    with open("repo.json", "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=2)
