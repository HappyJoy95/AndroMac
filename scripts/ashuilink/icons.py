# SPDX-FileCopyrightText: 2026 HappyJoy95
# SPDX-License-Identifier: GPL-3.0-or-later
"""阿水互联的双环标志，两端都使用同一组轮廓。"""
import json

LEFT = "M40 29H27C15.4 29 6 38.4 6 50S15.4 71 27 71H40C47.3 71 47.3 60 40 60H27C13.7 60 13.7 40 27 40H40C47.3 40 47.3 29 40 29Z"
RIGHT = "M60 29H73C84.6 29 94 38.4 94 50S84.6 71 73 71H60C52.7 71 52.7 60 60 60H73C86.3 60 86.3 40 73 40H60C52.7 40 52.7 29 60 29Z"
BAR = "M34 45H66C72.7 45 72.7 55 66 55H34C27.3 55 27.3 45 34 45Z"


def android_vector(first, second, viewport=136):
    offset = viewport / 2 - 50
    return f'''<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp" android:viewportWidth="{viewport}" android:viewportHeight="{viewport}">
    <group android:pivotX="50" android:pivotY="50" android:rotation="-42"
        android:translateX="{offset}" android:translateY="{offset}">
        <path android:fillColor="{first}" android:pathData="{LEFT}{BAR}"/>
        <path android:fillColor="{second}" android:pathData="{RIGHT}"/>
    </group>
</vector>
'''


def draw(res, mac):
    drawables = res / "drawable"
    for icon in drawables.glob("ic_launcher*foreground.xml"):
        ink = "#16366D" if "light" in icon.name else "#FFFFFF"
        accent = {"light": "#038994", "forest": "#A3F6B1", "sunset": "#FFCC85"}.get(icon.name.split("_")[2], "#51F2DA")
        icon.write_text(android_vector(ink, accent))
    for icon in (res / "mipmap-anydpi-v26").glob("ic_launcher*.xml"):
        icon.write_text("".join(line for line in icon.read_text().splitlines(True) if "ic_launcher_shadow" not in line))
    (drawables / "ic_launcher_shadow.xml").unlink()
    (drawables / "ic_launcher_monochrome.xml").write_text(android_vector("#FFFFFF", "#FFFFFF"))
    (drawables / "ic_notification.xml").write_text(android_vector("#FFFFFF", "#FFFFFF", 90))
    (drawables / "logo.xml").write_text(android_vector("@color/am_logo", "#00B4AA", 90))
    (drawables / "splash.xml").write_text(android_vector("#FFFFFF", "#51F2DA"))
    background = drawables / "ic_launcher_background.xml"
    background.write_text(background.read_text().replace("315E93", "3278F4").replace("0D1C33", "182484"))

    icon = mac / "AppIcon.icon"
    for layer, path in (("mac", LEFT + BAR), ("phone", RIGHT)):
        (icon / "Assets" / (layer + ".svg")).write_text(
            f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100">'
            f'<path transform="translate(50 50) rotate(-42) scale(.86) translate(-50 -50)" fill="#fff" d="{path}"/></svg>\n')
    (icon / "Assets/screen.svg").unlink()
    contents = icon / "icon.json"
    style = json.loads(contents.read_text())
    for group in style["groups"]:
        group["layers"] = [layer for layer in group["layers"] if layer["name"] != "screen"]
        for layer in group["layers"]:
            if layer["name"] == "phone":
                layer["fill"]["linear-gradient"] = ["srgb:0.53,1,0.95,1", "srgb:0.14,0.89,0.80,1"]
    for variant in style["fill-specializations"]:
        variant["value"]["linear-gradient"] = ["srgb:0.196,0.47,0.957,1", "srgb:0.094,0.141,0.518,1"]
    contents.write_text(json.dumps(style, indent=2) + "\n")
    generator = mac / "make-icon.swift"
    code = generator.read_text()
    code = code[:code.index("        // The Mac's screen is a pane")] + code[code.index('        layer("mac"'):]
    code = code.replace("0x315E93", "0x3278F4").replace("0x0D1C33", "0x182484")
    generator.write_text(code.replace("0x70F0AC", "0x87FFF2").replace("0x3DCD80", "0x23E3CC"))
