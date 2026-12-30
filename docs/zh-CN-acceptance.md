# AndroMac 简体中文验收与持续工作记录

目标是让用户用简体中文完成配对、查看手机状态、控制音乐和处理连接问题，同时保留英文及土耳其文。范围包括 macOS 主应用、菜单栏、共享扩展、小组件、快捷指令、权限说明和 Android 客户端。Windows、新功能、协议修改和上游发布不在本轮范围。

## 当前进度

| 批次 | Android | macOS | 证据 |
| --- | --- | --- | --- |
| 起点 f3b85c4 | 248 项待核 | 388 项待核 | 上游检查脚本，格式错误 0 |
| 配对引导和权限说明 | 66%，193 项待核 | 59%，363 项待核 | 本批减少 55 + 25 项。占位符、plutil、AAPT2 资源编译和 git diff --check 通过 |
| 配对、菜单栏、电量与连接恢复 | 72%，158 项待核 | 70%，268 项待核 | 本批 35 + 95 项，资源检查通过。Xcode 27.2 缺少 27.3 新增的辅助功能常量，基线构建待适配。 |
| 通知、实时活动、剪贴板和文件 | 82%，99 项待核 | 82%，158 项待核 | 本批 59 + 110 项，资源检查通过。复数使用简体中文 other 形式。 |
| 通话、短信、投屏和远程控制 | 92%，43 项待核 | 94%，49 项待核 | 本批 56 + 109 项，资源检查通过。隔离环境 Swift 256 项通过，早期 Android 构建及 Lint 成功。 |
| 更新和诊断、同文清单 | 100%，572 项 | 100%，907 项 | 新增 37 + 44 项，保留 6 + 5 项。两端均无待译项，Wrong 为 0。 |
| 界面复核与测试标识 | 100% | 100% | 更正导航、操作、投屏画质和电量等短词。Android 调试包使用专属显示名称，正式包不变。Swift 源码提取中文 887 键，缺失与多余均为 0。 |
| 中文更新日志 | 离线阅读通过 | 链接单测通过 | 19 组版本标题与原文一致，Android 简中系统实际打开中文日志，Swift 256 项、Android 163 项测试均通过。 |
| 双端隔离准备 | dev.andromac.debug | dev.andromac.zhtrial | 可复现的临时副本已通过 Swift 256 项，打包与实机结果见下文。 |

主资源已译完。下表的覆盖率不代表运行时验收。原版曾显示手机音乐，不能作为中文版通过的证据。

## 持续模式执行顺序

1. 在 fork 的 zh-hans 分支执行 git status -sb 和 git log -1，检查未提交工作。先运行下方检查重新取得清单，表中数字仅代表对应批次。
2. 先完成菜单栏、音乐、配对、拒绝授权和断连恢复，再完成通知与实时活动、剪贴板和文件、通话和短信、投屏与远程控制、更新和诊断。按模块对照两端调用位置复核已翻译的短词。特别检查“上一首/下一步”“静音/静默”“短信/消息”“忘记设备/断开连接”。
3. 每批检查、更新本表、按模块用中文提交并推送到 fork。记录待处理项及复现路径。遇到手机端授权、设备不可用等问题，记录阻塞并继续可独立完成的工作。不要用空轮询代替验证。
4. 翻译完成后构建隔离测试版并执行下表。正式版保持原状。需要人工操作时一次列出必要步骤。只有用户明确验收后才标记“已验收”。

## 资源验收

Android 使用 android/app/src/main/res/values-zh-rCN/strings.xml，Mac 使用 macos/Resources/Localization/zh-CN.lproj/。按 docs/TRANSLATING.md 维护。下列命令从仓库根目录执行，AAPT2 版本按本机 SDK 调整。

```sh
python3 scripts/translations.py check zh-CN
python3 scripts/translations.py
plutil -lint macos/Resources/Localization/zh-CN.lproj/*.strings
SDK_ROOT="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
"$SDK_ROOT/build-tools/36.0.0/aapt2" compile android/app/src/main/res/values-zh-rCN/strings.xml -o "$(mktemp -d)/zh.zip"
git diff --check
```

- [ ] 对照英文键集合，无漏键、重复键、空译文或错配。核对复数、换行、转义、百分号、参数类型和顺序、快捷指令变量。Wrong 必须为 0。
- [x] 人工核验所有剩余同文项，逐项记录保留理由（品牌名、协议名、纯数字格式等）。真实未译项为 0 后再按上游说明清理 TODO。禁止通过删除标记虚增进度。
- [ ] 检查 Swift、Kotlin、扩展及系统权限弹窗中的硬编码文案。专有名词和用户内容保留原文。授权范围、加密说明、风险和删除后果与英文一致。
- [ ] 核对生成的覆盖率表和图。中文切换后可恢复原语言，英文和土耳其文无回归。

### 与英文相同的 11 项

逐键对照 Android 572 项和 Mac 907 项（含快捷指令及权限）。以下保留原文，其余均已翻译或调整格式。保留同文清单后才移除完成文件的 TODO。

| 平台 | 键 | 理由 |
| --- | --- | --- |
| Android | `app_name`、`copy_watcher_label` | 应用名和无障碍服务名均为 AndroMac |
| Android | `version_footer` | 品牌名后接版本号 |
| Android | `tab_mac`、`widget_title` | 设备名 Mac |
| Android | `widget_preview_level` | 预览数值 80% |
| macOS | `AndroMac` | 应用名 |
| macOS | `%@%@` | 两个动态片段原样拼接 |
| macOS | `%lld`、`%lld / %lld`、`%lld%%` | 整数、比例和百分比 |

## 构建与隔离

```sh
REV=$(git rev-parse --short HEAD)
TRIAL=$(mktemp -d)/src
bash macos/scripts/fetch-scrcpy.sh
python3 scripts/prepare-zh-trial.py "$TRIAL"
(cd "$TRIAL/macos" && swift test && ANDROMAC_COMMIT="$REV" ANDROMAC_BUILD=2 CODESIGN_IDENTITY=- ./build.sh)
(cd android && ./gradlew --no-daemon --console=plain :vectors:test :app:lintDebug :app:assembleDebug "-PandromacCommit=$REV" -PandromacBuild=2)
```

使用新目录生成测试副本。Mac 产物是 `$TRIAL/macos/build/AndroMac.app`，Android 产物是 `android/app/build/outputs/apk/debug/app-debug.apk`。不要直接启动未隔离的本地 Mac 构建。

- Mac 使用 `dev.andromac.zhtrial`、独立的钥匙串服务、数据目录、分享扩展和局域网显示名「Mac 中文测试」。不注册正式版的 URL 类型，不清理其他实例的 adb 监听器，投屏辅助命令指向 Android 测试包。测试副本默认关闭上游自动检查和自动安装。两端均不要通过上游更新入口安装正式包。
- macOS 27.3 上用 Xcode 27.2 直接编译上游代码时，`MacControl.swift:31` 缺少 `kAXTrustedCheckOptionTargetBundleIdentifier` 及目标常量，`Intents.swift` 缺少 `ToolIntent`。仅在低于 27.3 的 SDK 生成的测试副本中，系统事件权限预检未通过时不使用新版辅助功能查询，移除新版 Siri 自动选取声明。常规 App Intents 和快捷指令仍参与打包。
- 本机 Mac 包使用临时签名，不含依赖团队签名和共享容器的桌面小组件，未进行 Apple 公证。Android 使用调试签名。手机首次配对请使用同批 APK，Mac 入门页提供的上游二维码会下载正式版。

- [ ] 记录提交、操作系统、工具链、构建命令、产物路径和 SHA-256。检查应用包及 APK 中实际包含简体中文。测试失败需保存首个有效错误及复测结果。
- [ ] Android debug 包名应为 dev.andromac.debug，安装前复核。Mac 在独立测试用户或隔离环境运行，同标识应用仅改文件名仍可能共用偏好和钥匙串。不得覆盖正式版、删除配对、重置原应用或更改原签名。未经授权不发布安装包。
- [ ] 截图、日志和设备信息留在本地，公开仓库仅写脱敏结论。禁止提交配对码、密钥、真实通知、联系人及设备地址。

## 实机验收矩阵

每项记录“通过 / 失败 / 阻塞 / 未测”、版本、实际结果和脱敏证据位置。以下均为未测。

| 编号 | 操作 | 通过标准 |
| --- | --- | --- |
| 01 | 两端系统简中启动，再切换英文、土耳其文和简中，重启 | 跟随系统和手动选择均有效，设置保留，界面无意外回退 |
| 02 | 在测试环境首次配对，分别拒绝、重试、核对六码并确认 | 两端步骤对应，拒绝不建立连接，成功后设备状态一致 |
| 03 | 检查通知使用权未授予、恢复授权和后台保活帮助 | 能按文字找到对应入口，未授权的能力不被显示为已开启 |
| 04 | 澎湃 OS 4 手机播放音乐，在 Mac 查看菜单栏和音乐卡片 | 歌名、歌手、封面、进度及状态与手机一致，长标题不遮挡按钮 |
| 05 | 在测试播放中依次暂停、继续、切歌、拖动进度、调节音量并恢复 | 手机实际响应，Mac 状态回传。播放器不支持的操作单列，不以按钮出现代替成功 |
| 06 | 锁屏播放、断网后恢复、重启测试应用 | 离线、重连提示准确，恢复后控件和进度可用，无需重配 |
| 07 | 用测试通知、计时器、空列表、复制和小文件传输覆盖成功及取消 | 标题、数量、剩余时间、动作和结束状态准确，无裸占位符 |
| 08 | 检查通话、短信、投屏、更新、重置确认和错误帮助 | 操作对象、方向、权限和后果明确。停在确认前，不发真实短信、不重置 |
| 09 | 打开小组件、共享菜单、快捷指令、权限弹窗和窄窗口，放大手机字体 | 中文不重叠、不裁掉关键信息，按钮及辅助功能标签可识别 |

## 交付条件

资源、构建和实机分开报告。提交最终版本号、提交哈希、产物校验值、逐项结果与已知限制。任何关键路径未测或失败时明确标为待验，不宣告完成。用户确认前不替换日用版本。
