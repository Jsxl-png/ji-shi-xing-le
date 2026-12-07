# 鹏的桌面跳舞 · IconDance

作者：鹏gg。独立包 `com.penggg.icondance`，0.1.0 / build1（DEB version `0.1.0-1`）。

## 行为与限制

把当前可见的桌面 app 图标**视觉快照**排列为有头部、躯干及独立摆动手臂和腿的人形；原图标模型、实际布局、持久化顺序及启动目标不被重排。它不是仅调用编辑模式的抖动，也不声称实现音乐响应。舞蹈期间使用视觉覆盖层；停止后释放覆盖层和快照。私人参考视频、画面和设备 app 快照不随源码或发行物公开。

首次安装默认关闭。设置中启用后按“开始”，并在 **12 秒内返回主屏幕**；等待期间只进行有限、可取消的检查，不会在设置或锁屏上绘制。窗口暂时失焦时会重试，超时需再次点击开始。“停止”不受启用状态限制；覆盖层还提供关闭按钮。自动开始为独立的默认关闭选项。每次舞蹈最多 **60 秒或 1800 帧**，手动停止或超时后不会因自动开始再次弹出，需重新手动开始。还原默认值不会自动 respring。锁屏、离开桌面、翻页、编辑及危险生命周期转换必须安全停止；这些行为仍需实际越狱设备验收，静态测试不证明私有 SpringBoard API 在所有系统均可用。

舞台使用原创蓝黑渐变背景模拟录屏里的氛围，**并不采集或模糊实际壁纸**。人形由 114 个小图标层组成，共享最多 32 张可见应用图标的 64×64 快照；图标数量不足时会重复使用，不表示移动了所有真实 App。

最低部署 iOS15.0，源码兼容目标 iOS15–17；arm64 + arm64e，不设机型白名单。**目标范围不是全设备实测声明**，也不代表每个系统/机型均存在可用越狱。普通 rootless 与完整原生 RootHide 是分别编译的两种方案，RootHide 不等同仅 Bootstrap/Serotonin。

需要对应方案的 mobilesubstrate 和 preferenceloader。设置为系统 Preferences 原生 `IDPrefs.bundle` / `IDPrefsController`；不依赖第三方设置框架或 libSandy。偏好域 `com.penggg.icondance`，通知 `com.penggg.icondance/preferences.changed`，开始/停止通知后缀 `/start`、`/stop`。Enabled 和 AutoStart 默认 NO，Speed 默认1（0.25–2），Scale 默认1（0.6–1.4）。需真机验证跨进程偏好读写/通知及沙盒可读性；禁止用本地静态测试冒充该验证。

## 双原生构建

CI 使用 `macos-15-intel`，官方 `roothide/theos` 提交 `958fea4f779943505b15b93c88bb4db8d97b346d`（包括递归固定子模块）与官方 `theos/sdks` 提交 `0222fd5413cf4b9af096f37b4621afa2688572f7` 的 SDK16.5。Xcode/runner/Homebrew 仍会变化，不声称按位可复现。

每个方案使用**独立干净源码副本**；不要在同一 staging 目录切换方案。以某一副本为工作目录：

```sh
python3 build-support/prepare_variant.py . --scheme rootless
python3 build-support/prepare_icons.py --store-icon /tmp/IconDance-icon.png
python3 verify_source.py --scheme rootless
python3 -m unittest -v test_verify.py
python3 -O -m unittest -v test_verify.py
gmake clean THEOS_PACKAGE_SCHEME=rootless SDKVERSION=16.5
gmake package FINALPACKAGE=1 DEBUG=0 THEOS_PACKAGE_SCHEME=rootless SDKVERSION=16.5 TARGET=iphone:clang:16.5:15.0 ARCHS='arm64 arm64e'
```

另一个干净副本把所有方案参数设为 `roothide`。prepare_variant 仅修改包架构元数据，随后必须真正编译；不转换 DEB、不更改二进制架构标签。RootHide 两个 Mach-O 真实链接 `@loader_path/.jbroot/usr/lib/libroothide.dylib`，使用逻辑 `Library/…` 原生包路径；rootless 使用 `var/jb/Library/…`。prepare_entry 只生成暂存入口，保持 prefs 原始文件不变，并将安装入口的图标变为 bundle-relative `icon.png`、补充 `isController=true`。

原创图标由 `prefs/generate_icon.py` 的数学几何生成。适配器将 icon29/58/87 分别映射为设置资源 icon.png/icon@2x.png/icon@3x.png，512px PNG 独立发行，不放入 DEB。生成器自带 icon.png 是58px便利副本，不能直接当29px资源使用。

严格 gate 检查 DEB/ar/tar 安全、唯一规范路径、0:0所有权、模式、禁止链接/设备/脚本/越界/额外文件，包身份和依赖、完整资源、原图字节、实际控制器 ObjC classname、框架依赖，以及每个二进制的真实 universal arm64 + **arm64e new ABI `0x80000002`** 和每切片 iOS15.0 部署版本。仅改 rootless 包名/Architecture 不能通过 RootHide gate。测试内合成 Mach-O 仅用于验证解析器拒绝错误，绝不是发布二进制。

## 审核及公开发布

仅允许 `IconDance/**` 与 `.github/workflows/icon-dance.yml`。构建/双包验证默认只产生 Actions artifacts；普通 push 不发布。固定发行 tag `peng-icon-dance-build-1`，不移动已有 tag、不覆盖资产、不修改其他插件。

只读预审：

```sh
python3 IconDance/build-support/source_preflight.py .
```

它输出逐文件 SHA256 与排序规范化 source_sha256，不封存、不使用凭据、不上传。生成的设置/商店 PNG 和构建缓存不属于源码清单，因此生成前后源码 SHA 保持不变。任何后续源码变化都必须重新独立审核并获得新的 exact SHA AUTH。

父代理完成独立审核并明确授权该 SHA **之后**，才可公开提交允许范围的源码。在登录的 GitHub 浏览器打开 Actions → Build IconDance Dual Native → Run workflow；选择经核对的 main 提交，publish=true，authorized_source_sha 填已授权的完整64位 SHA。此路径无需 PAT，runner 仅在发布 job 使用自动 GITHUB_TOKEN。dispatch 前后必须核实运行 SHA；不要新增 push 发布标记绕过审核。仓库权限/Actions UI 不可用时停下，不输出或提取凭据。

发布器重新验证 exact commit/source SHA、双 DEB、商店 PNG 和精确 SHA256SUMS；创建新 commit-bound tag 和草稿，按返回 ID 上传四个资产并下载验证 SHA，再将同一草稿发布为 prerelease。禁止 clobber/delete/force/resume；网络响应不确定时人工检查 release ID，不能盲目重试 POST。

发布后再从公开 tag/资产下载验证：tag 指向审核提交、四个资产名精确匹配、`SHA256SUMS`精确覆盖两份DEB与商店PNG，运行同一 DEB verifier。不得以 workflow 绿灯代替下载字节验证。只有 CI 真实编译和包检查成功，才能声称存在原生 DEB；当前源码准备本身不是构建成功或真机测试报告。
