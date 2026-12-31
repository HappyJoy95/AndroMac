# 阿水互联 2.0.1

阿水互联（AshuiLink）由 HappyJoy95 基于 [AndroMac](https://github.com/anilmetin0/AndroMac) 的 2.0.0 代码独立修改和发行。上游作者 Anıl Metin 及贡献者保留原有署名。本版本沿用 [GPL-3.0-or-later](../LICENSE)，保留 [NOTICE](../NOTICE) 和[第三方许可说明](../licenses/THIRD-PARTY-NOTICES.md)。发行日期为 2026 年 12 月 30 日，构建号为 6。

最新预发布为 [2.1.0 测试版 10](https://github.com/HappyJoy95/AndroMac/releases/tag/beta-10-2.1.0)。热点直连、免调试投屏、反控和应用内更新见[使用与验收说明](AshuiLink-2.1.0.md)。本页的稳定版仍为 2.0.1。

## 安装与配对

从 [2.0.1 发布页](https://github.com/HappyJoy95/AndroMac/releases/tag/v2.0.1) 下载两个安装包。下载后可对照同页的 `SHA256SUMS.txt` 核对文件。

| 设备 | 文件 | 安装方式 |
| --- | --- | --- |
| Android 10 及以上 | `AshuiLink-android.apk` | 以独立发布密钥签名。在手机上打开 APK，按需授予权限。 |
| Apple 芯片 Mac，macOS 14 及以上 | `AshuiLink-2.0.1-macOS-arm64.zip` | 解压并将 `AshuiLink.app` 拖入「应用程序」。本地临时签名（ad hoc），未经 Apple 公证，首次打开可能被系统拦截。此包不含桌面小组件，更新时手动安装。 |

双端都使用独立的应用标识 `io.github.happyjoy95.ashuilink`。可保留原版和中文测试版。建议先退出旧版，再让两台设备连接同一 Wi-Fi，打开阿水互联重新配对，按需授权。旧版的配对记录和权限不会自动迁移。

## 这次修改了什么

- **双端简体中文。** 从首次配对、权限引导到通知、音乐、文件传输、快捷指令和设置，补齐中文界面和更新日志。音乐控制等基础功能来自上游。
- **清除通知。** Mac 菜单栏点击「全部清除」后，按钮原地变成「确认？」。再点一次才清除，期间新到的通知会保留。
- **锁屏提示。** 手机启用「仅在手机锁屏时发送」后，首页和设置页会显示此条件。手机解锁时未转发通知，可先检查这个开关。
- **触控板手势。** 单指轻点左击，双指轻点右击、滑动滚动。三指移动即可拖移，留一指可换指续拖，全部抬起松开。单指轻点后再次按住的判定间隔放宽到 300 毫秒。保留小米系统三指截屏设置，开启时可能与拖移冲突。
- **独立分发。** 替换双端名称、图标和安装标识。配对页的下载链接及双端应用更新检查指向 [HappyJoy95/AndroMac Releases](https://github.com/HappyJoy95/AndroMac/releases)，修正同版本误报，改进 Mac 控制权限引导。标有 AndroMac 的反馈入口仍指向上游，提交前请核对内容和目的地。

更多细节见[版本日志](../CHANGELOG.zh-CN.md)和[历次测试记录](zh-CN-acceptance.md)。历史测试记录中的包名、签名、校验值与安装路径对应当时的测试版。

## 从对应源码构建

使用 Apple 芯片 Mac、Xcode 27.2、Python 3、JDK 25、Android SDK 37.2 和 Build Tools 37.0.0，设置 `JAVA_HOME`、`ANDROID_HOME`。从本仓库的 `beta-10-2.1.0` 标签检出后，在仓库根目录执行以下命令。若使用源码压缩包，可把 `REV` 设为发布说明所列的短提交号。稳定版 `v2.0.1` 的构建号为 6。

```sh
REV=$(git rev-parse --short HEAD)
TARGET=$(mktemp -d)/source
bash macos/scripts/fetch-scrcpy.sh
python3 -B scripts/ashuilink/prepare.py "$TARGET"

(cd "$TARGET/macos" && swift test && \
  ANDROMAC_COMMIT="$REV" ANDROMAC_BUILD=10 CODESIGN_IDENTITY=- ./build.sh)
(cd "$TARGET/android" && ./gradlew :vectors:test :app:assembleRelease \
  "-PandromacCommit=$REV" -PandromacBuild=10)
```

发布脚本在新目录内生成双端源码，复用 [Mac 隔离构建脚本](../scripts/prepare-zh-trial.py) 处理独立数据目录和 SDK 兼容性，再应用发行版标识、图标和下载地址。直接构建原目录不会生成阿水互联发行包。

- Mac 应用位于 `$TARGET/macos/build/AshuiLink.app`。可用 `codesign --verify --deep --strict` 校验本地签名。此构建不接管原版的系统链接，外网连接功能需 macOS 14.5 及以上。
- Android 未签名文件位于 `$TARGET/android/app/build/outputs/apk/release/app-release-unsigned.apk`。自行构建时使用自己的密钥和 Android SDK 的 `apksigner` 签名。发行私钥不包含在源码中。
