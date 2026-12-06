# 鹏的锁屏视频 0.3.0 / build6

作者：**鹏gg** · 包名：`com.penggg.lockvideo`

**仅普通 Rootless 与原生 RootHide 两个实验包；不提供 Rootful 或 iOS 14 包。** 目标为 iOS 15.0–17.0、无机型白名单；目标范围不等于全机型或全部系统版本已经可用。设备能否越狱、注入及命中私有视图仍取决于具体环境。当前尚未完成本版真实 CI 编译及真机验证。

## 当前能力边界

| 配置槽 | 当前视频路径键 | 本版实际边界 |
| --- | --- | --- |
| `lock` 锁屏 | `lockPath` | 保留原有行为与视频库，待回归实测 |
| `home` 主屏幕 | `homePath` | 保留原有行为与视频库，等比完整显示，可能留边 |
| `control` 控制中心 | `controlPath` | 保留原有行为与视频库，开始收起即隐藏/停止 |
| `notification` 消息卡片 | `notificationVideoPath` | 可选实验功能，默认关闭静音；依赖系统私有卡片宿主 |
| `notificationOptions` 通知侧滑选项 | `notificationOptionsVideoPath` | 可选实验功能，仅非默认动作按钮；不代表所有通知按钮 |
| `notificationClear` 清除背景 | `notificationClearVideoPath` | **尚未实现原生清除按钮背景**；禁用相应播放控件，保留偏好键与视频库供兼容，不得称为已实现 |
| `settings` 设置背景 | `settingsVideoPath` | 仅 `PSListController` 标准 table 背景路径，**不是整个设置 App 全覆盖**；不承诺自定义控制器、搜索、弹层等页面 |

七个配置槽或视频库不等于七个场景均已实现。新槽默认 `Enabled=NO / SoundEnabled=NO / Volume=0 / VideoPath=""`。每槽独立声音开关、0…1 音量、当前路径及 `{path, name}` 视频库；旧三槽路径键不改名。旧场景未保存声音开关时由已有 `Volume>0` 推断以兼容旧设置；显式关闭声音后必须静音，音量不能修改系统媒体/铃声音量。

仅向 SpringBoard 与 Preferences 注入；设置进程使用独立可见/激活门禁，不能调用 SpringBoard 私有状态机。通知宿主或前景层未安全识别时不挂载，不以全局覆盖兜底。没有 widget/media 场景。旧单视频路径仅在内存纳入库，用户显式修改后才持久化；保留未知偏好键与旧视频。

## 两个包必须独立原生编译

沿用同仓 PengSwitch 成功链的 `macos-15-intel`、固定 `roothide/theos` **958fea4f779943505b15b93c88bb4db8d97b346d**、`theos/sdks` **0222fd5413cf4b9af096f37b4621afa2688572f7** 的 iPhoneOS16.5 SDK。每个 matrix checkout 独立准备源文件、编译、校验；不得转换或只改架构/改名冒充。

| 原生方案 | DEB Architecture | payload | 两个可执行文件 |
| --- | --- | --- | --- |
| `rootless` | `iphoneos-arm64` | `var/jb/Library/...` | tweak 与 prefs 均为 arm64 + arm64e、新 arm64e ABI、minOS 15.0 |
| `roothide` | `iphoneos-arm64e` | `Library/...`，非 `var/jb` | 同上；禁止 `/var/jb` 依赖/RPATH、普通 libroot 或错误 libroothide 路径 |

prefs 必须实际链接 `Preferences.framework`。不引入 libSandy。RootHide 的 DEB arm64e 标签不能替代 Mach-O 双架构、新 ABI 与原生路径检查。

本地静态检查：

```sh
python3 PengVideo/verify_source.py --repo .
python3 -m unittest discover -s PengVideo -p 'test_verify.py' -v
```

在 macOS 对每个方案使用**全新隔离源码副本**，先准备元数据再构建（下例从该副本仓库根目录执行）：

```sh
SCHEME=roothide # 或 rootless
python3 PengVideo/build-support/prepare_variant.py PengVideo --scheme "$SCHEME"
python3 PengVideo/verify_source.py --repo . --scheme "$SCHEME"
cd PengVideo
gmake clean THEOS_PACKAGE_SCHEME="$SCHEME" SDKVERSION=16.5
gmake package FINALPACKAGE=1 DEBUG=0 THEOS_PACKAGE_SCHEME="$SCHEME" SDKVERSION=16.5 TARGET=iphone:clang:16.5:15.0 ARCHS="arm64 arm64e"
python3 verify_deb.py packages/实际包名.deb --scheme "$SCHEME"
```

control Version 必须恰为 `0.3.0`，prefs CFBundleVersion 必须 `6`。真实文件名由 Theos 产生。

- `verify_source.py`：静态契约/退化门禁；不证明编译、Hook 命中或运行效果。
- `test_verify.py`：合成 Mach-O 和负向 DEB/合并测试；样本不是成品。
- `verify_deb.py`：真实 DEB 身份、原生布局、每个 slice 的架构/新 ABI/minOS/依赖/RPATH、Objective-C 元数据、设置资源；元数据存在不证明执行或兼容。
- `assemble_release.py`：缺任一方案、文件/散列异常或成品校验失败均拒绝；只组合两个独立验证包，不转换二进制。
- `.github/workflows/video.yml`：两个 matrix 均成功后才合并；push main 会自动预发布，手动执行仅显式 `publish_release=true` 才发布。**因此源码上传也必须先取得授权。当前仅本地完善，不 seal、不上传、不发布。**

## 使用、数据与安全

1. 只安装匹配越狱环境且经过真实编译/成品校验的对应原生包，重启 SpringBoard；入口为设置 → 鹏的锁屏视频。两方案不是同时安装。
2. 首次只测一个已实现槽，导入 5–15 秒、1080p SDR 本机短视频，保持静音。预览不应改变当前项，退出/后台后暂停。不要将未实现清除背景当成可用功能。
3. PHPicker 选择后复制/转码至 `/var/mobile/Library/PengLockVideo/<prefix>-<UUID>.mp4`，首帧 `<video path>.poster.jpg`。偏好 `/var/mobile/Library/Preferences/com.penggg.lockvideo.plist`，刷新通知 `com.penggg.lockvideo/Reload`。不删除相册原件、不上传媒体；卸载不主动清理导入库。
4. 长视频、4K/HDR、iCloud 下载、DRM 素材可能耗时/失败。视频层应在背景之上、可触摸内容之下，不创建全局覆盖窗口；不可见、后台或熄屏暂停。
5. 不使用曾报告加载期 `UIScreen.mainScreen` 断言的 0.2.0/build-10。保留启动完成和可见门禁；构造器不能提前初始化播放器/UI/音频观察/状态查询。
6. 出现安全模式、注销循环、触摸阻塞或音频异常立即禁用、卸载/恢复，不反复注销。Choicy 禁止注入时没有效果。不支持未越狱环境。

## 发布前真机检查（全部待执行，不得预勾）

- 冷启动/注销无安全模式；新槽全关闭时旧三场景、视频库迁移、位置保持与控制中心转场不退化。
- 七槽数据隔离与库保留不丢数据；清除播放控件禁用，不能误导为可播放。
- 通知卡片与非默认侧滑选项分别测试展开、折叠、复用、消失；前景文字与交互无阻塞，默认清除按钮不宣称支持。
- 设置仅逐页记录标准 `PSListController` table 实际覆盖，不将其他页面计为已支持；前后台/切页音频与可见门禁有效，不访问 SpringBoard 单例。
- 锁屏/通知中心/前台 App/控制中心/熄屏/解锁/旋转/大量通知/AOD、音频路由与其他插件组合逐项测试；不可见不播放、不叠音，播放器和内存受控。
- 逐设备记录 iOS 15/16/17、越狱方案、Hook 命中及不支持情况。静态 PASS、真实构建 PASS、成品 PASS、真机 PASS 是四种不同证据；不得写“七场景全实现”“全机型已验证”“设置 App 全覆盖”或“与录屏完全一致”。
