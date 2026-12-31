#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 HappyJoy95
# SPDX-License-Identifier: GPL-3.0-or-later
"""在新目录生成阿水互联双端发布源码。源码中的通信协议与上游署名保持原样。"""
import plistlib
import re
import shutil
import subprocess
import sys
from pathlib import Path

from icons import draw

src = Path(__file__).resolve().parents[2]
root = Path(sys.argv[1]).resolve()
app_id = "io.github.happyjoy95.ashuilink"
repo = "HappyJoy95/AndroMac"
latest = f"github.com/{repo}/releases/latest"

# 共用独立数据目录、单实例隔离和 SDK 兼容处理。原工程仍可复现测试构建。
subprocess.run([sys.executable, src / "scripts/prepare-zh-trial.py", root], check=True)
shutil.copytree(src / "android", root / "android", ignore=shutil.ignore_patterns(
    "build", ".gradle", ".kotlin", ".idea", "local.properties", "*.keystore", "*.p12", "*.jks", ".DS_Store"))
mac = root / "macos"
desktop = mac / "Sources/AndroMac"
app = root / "android/app"
android = app / "src/main"
code = android / "kotlin/dev/andromac"
res = android / "res"


def edit(path, *changes):
    contents = path.read_text()
    for old, new in changes:
        if old not in contents:
            sys.exit(f"{path} 未找到 {old}")
        contents = contents.replace(old, new)
    path.write_text(contents)


# 不将调试签名当成发布签名。生成的 unsigned APK 使用 apksigner 在构建目录外签名。
edit(app / "build.gradle.kts",
     ('applicationId = "dev.andromac"', f'applicationId = "{app_id}"'),
     ('signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")', 'null'))


def localized(text, label):
    text = text.replace("AndroMac", label)
    if label == "阿水互联":
        text = re.sub(r"(?<=[\u4e00-\u9fff]) +阿水互联", label, text)
        text = re.sub(r"阿水互联 +(?=[\u4e00-\u9fff])", label, text)
    return text


for path in res.glob("values*/strings.xml"):
    label = "阿水互联" if path.parent.name == "values-zh-rCN" else "AshuiLink"
    text = localized(path.read_text(), label).replace("© 2026 Anıl Metin", "Based on AndroMac · © 2026 Anıl Metin")
    path.write_text(re.sub(r'(<string name="settings_(?:report|idea)_note">)', r'\1AndroMac · ', text))

# 上游问题表单只用于反馈上游问题。应用主页、帮助及收藏指向本发行版。
for path in (code / "ui/settings/SettingsPage.kt", code / "ui/components/Support.kt"):
    edit(path, ('UpdateCheck.REPO}"', 'UpdateCheck.UPDATE_REPO}"'))
edit(code / "feature/UpdateCheck.kt", ('startsWith("AndroMac-")', 'startsWith("AshuiLink-")'))
edit(code / "ui/setup/ConnectionGuide.kt", ('"andromac.dev"', f'"{latest}"'), ('"https://$MAC_APP_PAGE/"', '"https://$MAC_APP_PAGE"'))
shutil.copy2(Path(__file__).with_name("Logo.kt"), code / "ui/components/Logo.kt")
draw(res, mac / "Resources")
for file in (root / "android/vectors/src/test").rglob("*"):
    if file.suffix not in {".kt", ".json", ".txt"}:
        continue
    file.write_text(file.read_text().replace("AndroMac-", "AshuiLink-"))

for part in ("Resources", "ShareExtension", "WidgetExtension"):
    path = mac / part / "Info.plist"
    info = plistlib.loads(path.read_bytes())
    info["CFBundleIdentifier"] = info["CFBundleIdentifier"].replace("dev.andromac.zhtrial", app_id)
    info["CFBundleDisplayName"] = "AshuiLink"
    info["CFBundleName"] = info["CFBundleName"].replace("AndroMac 中文测试", "AshuiLink").replace("AndroMac", "AshuiLink")
    if part == "Resources":
        info["CFBundleExecutable"] = "AshuiLink"
    path.write_bytes(plistlib.dumps(info, sort_keys=False))

edit(mac / "build.sh", ("dev.andromac.zhtrial", app_id), ('APP="$OUT/AndroMac.app"', 'APP="$OUT/AshuiLink.app"'),
     ('cp "$BIN" "$APP/Contents/MacOS/AndroMac"', 'cp "$BIN" "$APP/Contents/MacOS/AshuiLink"'))
edit(desktop / "App/Store.swift",
     ('flag("updateCheck", default: false)', 'flag("updateCheck", default: true)'),
     ('flag("updateAutoInstall", default: false)', 'flag("updateAutoInstall", default: true)'))
edit(desktop / "App/AndroMacApp.swift",
     ("https://github.com/anilmetin0/AndroMac#readme", f"https://github.com/{repo}/blob/zh-hans/docs/AshuiLink.md"))
for path in list((mac / "Sources").rglob("*.swift")) + [mac / "ShareExtension/ShareViewController.swift"]:
    if "IrohLib" in path.parts:
        continue
    original = path.read_text()
    text = original.replace("dev.andromac.zhtrial", app_id).replace("AndroMac-zhtrial", "AshuiLink")
    text = text.replace("dev.andromac.debug", app_id).replace('appending(".zhtrial")', 'appending(".ashuilink")')
    text = text.replace('"Mac 中文测试"', '(computerName ?? "Mac") + " · AshuiLink"')
    text = text.replace('Text(verbatim: "AndroMac 中文测试")', 'Text("AndroMac")')
    text = text.replace('Text(verbatim: "AndroMac")', 'Text("AndroMac")')
    text = text.replace('Text(verbatim: "andromac.dev/apk")', 'Text(verbatim: "AshuiLink · GitHub")')
    text = text.replace('"AndroMac: " + state.headline', '"AshuiLink: " + state.headline')
    text = text.replace('"AndroMac.app"', '"AshuiLink.app"').replace('"/Applications/AndroMac.app"', '"/Applications/AshuiLink.app"')
    text = text.replace('detail: "© 2026 Anıl Metin · GPLv3"', 'detail: "Based on AndroMac · © 2026 Anıl Metin · GPLv3"')
    text = text.replace('window.title = "AndroMac"', 'window.title = String(localized: "AndroMac")')
    text = text.replace('.header("AndroMac")', '.header(String(localized: "AndroMac"))')
    text = text.replace('kLSQuarantineAgentNameKey as String: "AndroMac"', 'kLSQuarantineAgentNameKey as String: "AshuiLink"')
    if path.name in {"AndroMacApp.swift", "WhatsNew.swift", "SettingsList.swift"}:
        text = text.replace("Release.repositoryURL", "Release.forkURL")
    if text != original:
        path.write_text(text)

# 阿水互联安装包和更新说明均来自自己的发行仓库。
edit(mac / "Sources/AndroMacKit/ReleaseInfo.swift",
     ("https://andromac.dev/apk/", f"https://{latest}/download/AshuiLink-android.apk"),
     ("    public static let repositoryURL", f'    public static let forkURL = URL(string: "https://github.com/{repo}")!\n    public static let repositoryURL'),
     ('return repositoryURL.appending(path: "blob/main/CHANGELOG', 'return forkURL.appending(path: "blob/zh-hans/CHANGELOG'))
edit(mac / "Tests/AndroMacKitTests/ReleaseTests.swift",
     ("https://andromac.dev/apk/", "https://github.com/HappyJoy95/AndroMac/releases/latest/download/AshuiLink-android.apk"))
for path in (mac / "Resources/Localization").glob("*.lproj/*.strings"):
    label = "阿水互联" if path.parent.name == "zh-CN.lproj" else "AshuiLink"
    lines = []
    for line in path.read_text().splitlines(True):
        key, sep, value = line.partition(" = ")
        translated = localized(value, label)
        if key in {'"Report a problem"', '"Report a Problem…"', '"Suggest an idea"'}:
            translated = translated.replace('"', '"AndroMac · ', 1)
        lines.append(key + sep + translated)
    if path.name == "InfoPlist.strings":
        lines.append(f'\n"CFBundleDisplayName" = "{label}";\n"CFBundleName" = "{label}";\n')
    path.write_text("".join(lines))
print(f"AshuiLink · {root}")
