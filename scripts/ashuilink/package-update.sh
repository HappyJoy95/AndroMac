#!/bin/bash
# SPDX-FileCopyrightText: 2026 HappyJoy95
# SPDX-License-Identifier: GPL-3.0-or-later
# 将已签名的双端构建打包成可通过 GitHub Releases 分发的完整更新。
set -euo pipefail
umask 077
if [[ $# -ne 3 ]]; then
    echo '用法 package-update.sh /path/AshuiLink.app /path/release.apk 新输出目录' >&2
    exit 2
fi
app=$1
apk=$2
out=$3
here=$(cd "$(dirname "$0")" && pwd)
tools="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/${BUILD_TOOLS_VERSION:-37.0.0}"
info="$app/Contents/Info.plist"
bundle=io.github.happyjoy95.ashuilink
[[ "$(basename "$app")" == AshuiLink.app && "$(plutil -extract CFBundleIdentifier raw "$info")" == "$bundle" ]]
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
[[ "$version" == "$(cat "$here/../../VERSION")" && "$build" =~ ^[1-9][0-9]*$ ]]
codesign --verify --deep --strict "$app"
"$tools/apksigner" verify "$apk"
metadata=$("$tools/aapt" dump badging "$apk" | sed -n '1p')
[[ "$metadata" == "package: name='$bundle' versionCode='$build' versionName='$version'"* ]] || {
    echo 'Android 与 Mac 的包名、版本或构建号不匹配' >&2
    exit 1
}
public=$(swift "$here/sign-manifest.swift" --public)
grep -Fq "Data(base64Encoded: \"$public\")" "$here/../../macos/Sources/AndroMacKit/ReleaseInfo.swift" || {
    echo '更新签名公钥与应用不一致' >&2
    exit 1
}
mkdir "$out"
mac="AshuiLink-$version-macOS-arm64.zip"
ditto -c -k --keepParent --sequesterRsrc "$app" "$out/$mac"
cp "$apk" "$out/AshuiLink-android.apk"
(
    cd "$out"
    shasum -a 256 "$mac" AshuiLink-android.apk > SHA256SUMS.txt
    swift "$here/sign-manifest.swift" SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
    [[ "$(wc -c < SHA256SUMS.txt.sig)" -eq 64 ]]
)
printf '阿水互联 %s (%s) 双端更新文件已生成，未上传。\n' "$version" "$build"
