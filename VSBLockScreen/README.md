# 鹏的锁屏视频 · VSBLockScreen 0.1.0

由原始 VideoSpringBoard 改写的**独立锁屏专用项目**。包名 `com.peng.vsblockscreen`，注入名 `VSBLockScreen`，设置面板 `VSBLockScreenPrefs`；不是旧四区域插件的增量安装包，不复用其他项目的 workflow/tag/release。

## 功能与边界

- 仅锁屏视频；不提供桌面、通知中心、控制中心视频入口。
- 默认关闭、默认静音；启用声音可能影响其他音频，先用低音量测试。
- 相册/文件 App 单文件导入 MP4/MOV/M4V，单文件最大 256 MiB；视频库预览、应用、重命名、删除。
- 用户文件位于 `/var/mobile/Library/VSBLockScreen`；设置位于 `/var/mobile/Library/Preferences/com.peng.vsblockscreen.plist`。卸载包不删除用户媒体或其他插件。
- 最低部署 iOS 15.0，**设计目标 iOS 15–17.3 不等于已支持/已实测**。锁屏私有类、系统生命周期及越狱注入环境需要真机验证。
- 目标设备背景为 iPhone 14 Pro / iOS 16.3 / RootHide；**目前未完成该设备安装、重启、锁屏和音频验收**。

## 两种原生安装包

| 方案 | 编译架构 | Debian Architecture | 布局/依赖 |
|---|---|---|---|
| ordinary Rootless | arm64 + arm64e（现代 ABI） | iphoneos-arm64 | `/var/jb/Library/...`；mobilesubstrate、preferenceloader、firmware >=15.0 |
| native RootHide | arm64e（现代 ABI） | iphoneos-arm64e | 原生 `roothide` scheme、`@loader_path/.jbroot`；另依赖 `roothide >=0.0.9` |

RootHide 通过 `roothide/theos` 原生链接 `libroothide`，不是将 rootless 包改 Architecture、重标、转换或运行 raw2。包管理器必须能提供上述 RootHide 依赖；不满足时不要强制忽略依赖安装。普通 rootless 的 `.jbroot` rpath 是官方 Theos 支持的合法 v2 loader 路径，不应误判为 RootHide 专用包。

两方案共享包 ID，只应选择与当前越狱环境相符的一个包，不要同时安装。安装前先备份并关闭旧壁纸插件，避免多插件修改锁屏。安装包不带杀 SpringBoard、自动 respring 或删除其他插件的维护脚本；如需要刷新注入，使用当前越狱工具支持的手动操作。

## GitHub Actions

发布布局：仓库 `Jsxl-png/ji-shi-xing-le` 的 `VSBLockScreen/` 放本目录；唯一新工作流位于仓库根 `.github/workflows/vsb-lockscreen.yml`。

工作流只监听 `VSBLockScreen/**` 和自身文件；PR 仅检查/构建，不能发布。源检查先于 macOS 双方案矩阵；macOS 15 + Xcode 16.4 原生编译并运行 `make package FINALPACKAGE=1`。固定依赖：

- ordinary Theos `theos/theos@8167f59de02fd32cf45b16bfcb1330dfa5c9974c`
- native RootHide Theos `roothide/theos@958fea4f779943505b15b93c88bb4db8d97b346d`
- 官方 SDK 仓库 `theos/sdks@0222fd5413cf4b9af096f37b4621afa2688572f7` 中 iPhoneOS16.5.sdk（含 Preferences 私有链接 stub）
- checkout/upload/download action 均固定完整提交；Theos 子模块随对应父提交固定。Homebrew 工具和 macOS runner 系统镜像不属于位级可复现依赖，工具版本写入产物日志。

构建产物先经过 deb 数据/控制归档、plist、依赖、文件白名单、Mach-O64 架构、现代 arm64e ABI、iOS 15.0 minOS、install-name/rpath、嵌入签名及 macOS `codesign --verify --strict --all-architectures` 检查。Preference bundle 在固定 Theos 中是合法 `MH_DYLIB=6`，不是要求 `MH_BUNDLE=8`。校验工具拒绝 ELF、MH_OBJECT/raw objects、旧 raw2 ABI 和危险包脚本。

每个原生矩阵任务只上传其自身已通过严格校验的包；只有两个方案都成功后，prerelease job 才会同时下载并发布两份包。

**本地交付时原生 CI 尚未运行，不宣称已有成功原生构建、可安装 deb 或真机兼容性结论。** 发布中的校验报告和实际 Actions 成功状态才是后续证据。

## 本地检查 / 原生构建

```sh
python3 tools/verify_source.py
python3 tools/test_verifiers.py
# macOS + Xcode 16.4，先安装并设置与 CI 相同的固定 Theos/SDK：
export THEOS=/path/to/pinned/theos
export DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer
export THEOS_PACKAGE_SCHEME=rootless # 或 roothide，且换用对应 Theos
make clean
make package FINALPACKAGE=1
python3 tools/verify_package.py packages/*.deb --scheme "$THEOS_PACKAGE_SCHEME" --native --source .
```

`tools/setup_native.sh` 是 CI 环境脚本，依赖 `RUNNER_TEMP/GITHUB_ENV/GITHUB_PATH`。`prefs/Root.plist` 是唯一 canonical 设置资源，由 Theos `RESOURCE_FILES` 在构建时复制到 bundle；不要手工维护第二份 `prefs/Resources/Root.plist`。

## 安装后最低验收

校对下载包 SHA256、架构/方案和依赖；先只开静音短视频，依次测试锁屏显示、熄屏停止、解锁停止、回到锁屏恢复、通知/控制中心不被误用、来电/Siri/相机/紧急界面不遮挡。再测音量、其他媒体播放、导入取消、坏文件、删除当前视频和重启后默认状态。失败时关闭插件并用当前越狱环境的安全模式恢复；不要用此 README 代替设备验证。
