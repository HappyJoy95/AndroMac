#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""为并排验收准备独立的 Mac 源码副本。正式构建不调用此脚本。"""

from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

source = Path(__file__).resolve().parents[1]
target = Path(sys.argv[1]).resolve()
target.mkdir(parents=True, exist_ok=False)
mac = target / "macos"
for name in ("Sources", "Resources", "scripts", "BannerHelper", "WidgetExtension", "ShareExtension", "Tests"):
    shutil.copytree(source / "macos" / name, mac / name)
vendor = Path("macos/vendor/scrcpy")
if (source / vendor).exists():
    shutil.copytree(source / vendor, target / vendor)
for name in ("licenses", "docs/images"):
    shutil.copytree(source / name, target / name)
for name in ("macos/build.sh", "macos/Package.swift", "LICENSE", "NOTICE", "VERSION"):
    shutil.copy2(source / name, target / name)
for notes in source.glob("CHANGELOG*.md"):
    shutil.copy2(notes, target)

# 独立的偏好、钥匙串服务、扩展和本地文件。保留正式版的 tel 和 andromac 链接归属。
for name in ("Resources", "ShareExtension", "WidgetExtension"):
    path = mac / name / "Info.plist"
    info = plistlib.loads(path.read_bytes())
    info["CFBundleIdentifier"] = info["CFBundleIdentifier"].replace("dev.andromac", "dev.andromac.zhtrial")
    info["CFBundleDisplayName"] = "AndroMac 中文测试"
    if name == "Resources":
        info["CFBundleName"] = info["CFBundleDisplayName"]
        del info["CFBundleURLTypes"]
    path.write_bytes(plistlib.dumps(info, sort_keys=False))

app = mac / "Sources/AndroMac"
edits = {
    mac / "build.sh": [("dev.andromac", "dev.andromac.zhtrial")],
    app / "App/Store.swift": [
        ("dev.andromac", "dev.andromac.zhtrial"),
        ('path: "AndroMac"', 'path: "AndroMac-zhtrial"'),
        ('Support/AndroMac"', 'Support/AndroMac-zhtrial"'),
        ('(computerName ?? "Mac")', '"Mac 中文测试"'),
        # 测试包不能被上游正式安装包自动替换。
        ('flag("updateCheck", default: true)', 'flag("updateCheck", default: false)'),
        ('flag("updateAutoInstall", default: true)', 'flag("updateAutoInstall", default: false)'),
    ],
    app / "Control/AccessGuide.swift": [('Text(verbatim: "AndroMac")', 'Text(verbatim: "AndroMac 中文测试")')],
    app / "App/Journal.swift": [("Logs/AndroMac", "Logs/AndroMac-zhtrial")],
    app / "PhoneScreen/ScrcpyUpdate.swift": [("AndroMac/scrcpy", "AndroMac-zhtrial/scrcpy")],
    app / "PhoneScreen/ScreenMirror.swift": [
        ("service dev.andromac/.net.LinkService", "service dev.andromac.debug/dev.andromac.net.LinkService"),
        ("pm path dev.andromac ", "pm path dev.andromac.debug "),
        ('set", "dev.andromac"', 'set", "dev.andromac.debug"'),
    ],
    app / "Notifications/AppBanners.swift": [
        ("AndroMac/Banners", "AndroMac-zhtrial/Banners"),
        ('dev.andromac"', 'dev.andromac.zhtrial"'),
        ("AppBanner.bundleID(for: pkg)", 'AppBanner.bundleID(for: pkg)?.appending(".zhtrial")'),
    ],
    mac / "Sources/AndroMacKit/PhoneSnapshot.swift": [("4FHPU4QAXA.dev.andromac", "dev.andromac.zhtrial")],
    app / "App/SingleInstance.swift": [("dev.andromac.show", "dev.andromac.zhtrial.show")],
    app / "Updates/UpdateCheck.swift": [
        ("dev.andromac.update-check", "dev.andromac.zhtrial.update-check"),
        # 诊断保留提交号。测试版的自编号与上游流水线编号不可直接比较。
        ("build: currentBuild, commit: currentCommit", "build: currentBuild, commit: nil"),
    ],
    app / "Updates/Updater.swift": [("AndroMac-update.log", "AndroMac-zhtrial-update.log")],
    mac / "ShareExtension/ShareViewController.swift": [('dev.andromac"', 'dev.andromac.zhtrial"')],
}

# 27.2 SDK 缺少常量声明。在原有 27.3 分支读取系统公开常量，沿用上游相同权限查询。
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-version"], text=True)
if tuple(map(int, sdk.strip().split("."))) < (27, 3):
    edits[app / "Control/MacControl.swift"] = [(
        "return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)",
        """guard let services = CFBundleGetBundleWithIdentifier("com.apple.ApplicationServices" as CFString),
                  let option = CFBundleGetDataPointerForName(services, "kAXTrustedCheckOptionTargetBundleIdentifier" as CFString),
                  let target = CFBundleGetDataPointerForName(services, "kAXTrustedCheckTargetAllApplications" as CFString)
            else { return false }
            return AXIsProcessTrustedWithOptions([option.load(as: CFString.self): target.load(as: CFString.self)] as CFDictionary)""",
    )]
    intents = app / "App/Intents.swift"
    text = intents.read_text()
    intents.write_text(text[:text.index("// Siri’s own model")])

for path, replacements in edits.items():
    text = path.read_text()
    for old, new in replacements:
        if old not in text:
            sys.exit(f"请检查上游改动，未找到 {path.name} 中的 {old}")
        text = text.replace(old, new)
    if path.name == "SingleInstance.swift":
        # 跳过会跨包清理 adb 监听进程的代码，保留同包的单实例检查。
        start = text.rindex("#if !APPSTORE", 0, text.index("            // And what watches"))
        text = text[:start] + text[text.index("#endif", start) + len("#endif\n"):]
    path.write_text(text)

print(mac)
