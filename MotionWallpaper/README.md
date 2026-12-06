# 鹏的动态壁纸 · MotionWallpaper

独立插件 **PengMotionWallpaper 0.1.2 / build 3 修复候选版**，作者 **鹏gg**。不是 PengVideo / PengSwitch 的合并版，不读取或迁移旧插件配置，不修改其他项目。包标识 `com.penggg.motionwallpaper`；与 `com.penggg.lockvideo`、`com.penggg.videowallpaper` 冲突，避免重叠 hook。

## 0.1.2 / build 3 修复候选与用户证据

用户在 **0.1.1 / build 2 真机**提供的新证据是：**总开关及场景开关保持开启、素材库预览可播放，但 SpringBoard 六类背景全部不生效**；另要求素材库列表显示视频真实缩略图。这与此前“离开设置再返回时开关关闭”的旧反馈不同，不能继续把新问题定性为开关未持久化或导入失败；现有证据也不足以确认唯一根因。

本版针对 SpringBoard 的宿主挂载、可见性及播放路径排查修复，并改进素材库列表真实缩略图。**这些新修复仍未真机验证，不能声称六场景已经生效或本次故障已被确认修复。** 保留同一偏好域、全部原有键及已有选择；不清空或迁移配置，不自动打开全局/场景开关，也不自动打开声音。继承 0.1.1 的持久化、导入后刷新与干净构建图标修复；外部 512px 商店图标路径规则不变。

真机仍须覆盖：相册与文件各自导入、真实缩略图与复用/删除后的列表正确性、选择及预览、开关切换后离开/返回、终止并重开设置、SpringBoard 重载后读取、导入失败/取消、跨场景删除引用，以及六场景实际显隐、层级、交互、播放/暂停和音频路由。只通过静态/合成数据/源码门禁不等于上述验收。

公开的 `0.1.0 / build 1`、tag `peng-motionwallpaper-build-1`、commit `9986a3449d09c0ac2a777a786c2886a2ca6ab806`，以及 `0.1.1 / build 2`、tag `peng-motionwallpaper-build-2`、commit `19b4193d2191346fc389a87b447323c178e629fa` 和两代既有资产**永久不可变**：不移动 tag，不覆盖或补写旧 release。本候选固定 `0.1.2`、bundle build `3`、新 tag `peng-motionwallpaper-build-3`，不随 Actions run number 漂移。本轮仅本地版本、源码和验证准备；尚未授权 upload、seal、Actions、真实 DEB 编译或发布。未来发布模板并不表示 build3 tag 或资产已存在。

## 范围与默认值

- iOS **15.0–17.0** 为源码兼容目标；最低部署 **15.0**，SDK **16.5**。不设机型白名单，不代表所有设备/系统都有可用越狱或已经实测。
- 只有普通 **rootless** 与官方方案 **RootHide** 两种原生构建；**没有 rootful**。两包内每个自有 Mach-O 都必须实际包含 `arm64` 与新 ptrauth ABI `arm64e`。RootHide 的 Debian 架构是 `iphoneos-arm64e`，不是只有 arm64e 的薄二进制。
- 六个独立配置场景：通知卡片 `notification`、通知操作 `notificationOptions`、通知清除 `notificationClear`、锁屏 `lock`、桌面 `home`、控制中心 `control`。这些私有宿主会随系统变化；静态代码和打包检查不证明某个场景在某系统可用。
- 全局 `Enabled=NO`，所有场景 `Enabled=NO` / `SoundEnabled=NO`，音量默认 `0.5`。没有设置 App 背景 hook、浮动装饰或开关插件仿制。
- 域 `com.penggg.motionwallpaper`，通知 `com.penggg.motionwallpaper/preferences.changed`，素材真实目录 `/var/mobile/Library/PengMotionWallpaper`。
- 设置入口 bundle / executable 为 `PengMotionWallpaperPrefs`，控制器 `PMPrefsController`。只向 `com.apple.springboard` 注入运行时。设置面板是独立 Preferences bundle。

## 依赖、安全与图标

需匹配越狱方案的真实 `mobilesubstrate`、`preferenceloader`、`com.opa334.libsandy (>= 1.1.6-4)`。libSandy 只读 profile 仅允许 SpringBoard 读取本插件偏好文件及素材目录，不授予设置写权限。普通 rootless profile 使用真实 `/var/mobile/...`；RootHide profile 使用 `/rootfs/var/mobile/...`，由官方 sandyd 路径转换解析。运行时/设置仍使用原始真实路径，不能盲目替换。

两个 TBD 是链接接口，不是伪造运行库；禁止随包附带 libsandy、sandyd、SandyProxy、TBD 或动态 `.jbroot` 链接。不能把完整 RootHide 越狱与仅 Bootstrap / Serotonin 等同。

设置图标为 prefs 原创纯 Python 图案，1×/2×/3× 为 29/58/87px；独立商店图标 512px。`build-support/prepare_icons.py` 复用原创 `icon_png(size)`，不依赖生成器 CLI。PNG 属于可复现生成资源：公开 Git 源码保留生成器，在构建前生成四张图，不需要将二进制图片当文本上传，也不要求用户提供 GitHub 令牌。封存记录生成图片的 SHA-256；正式 DEB 仍必须包含逐字节匹配的三档图标，不能省略资源或放宽验包。商店 PNG 不进入 DEB；PreferenceLoader 使用可解析的相对 `icon.png`。最终包 Icon 固定到 `peng-motionwallpaper-build-#` tag 同一 PNG，不证明该远程资源已经发布。

## 本地源码回归（不会编译）

```sh
cd MotionWallpaper
python3 build-support/prepare_icons.py --store-icon /tmp/PengMotionWallpaper-icon.png
python3 -m unittest -v prefs/test_prefs.py prefs/test_persistence.py
python3 -O -m unittest -v prefs/test_prefs.py prefs/test_persistence.py
python3 -m unittest -v test_verify.py
python3 -O -m unittest -v test_verify.py
(cd build-support && python3 -m unittest -v test_publication.py test_workflow_gate.py)
(cd build-support && python3 -O -m unittest -v test_publication.py test_workflow_gate.py)
python3 verify_source.py --scheme rootless
```

负向测试包括 FAT/薄头不一致、旧 arm64e ABI、错误 minOS、跨方案加载路径、非零/弱 libSandy 链接版本、不安全归档路径、链接/设备/FIFO、重复条目、非 root 所有权、错误权限、额外媒体/目录、缺失二进制、错误 Info/入口/图标。完整 DEB 容器测试用的是合成 Mach-O 元数据，**不是编译产物，不得当作可安装插件或真机构建证据**。

## 真正双原生构建

唯一工作流：`.github/workflows/motion-wallpaper.yml`。路径触发只允许 `MotionWallpaper/**` 与该工作流本身，不覆盖并行 VideoWallpaper。矩阵每个方案有独立干净 checkout、Theos、objects/staging/packages；固定官方 `roothide/theos`、递归子模块、SDK 源和 libSandy 头文件。实际 Apple 工具链版本打印到日志；浮动 macOS/Homebrew 使其不是字节级完全可复现构建。

在两个**不同的干净源码副本**分别执行（先按工作流安装固定依赖）：

```sh
python3 build-support/prepare_variant.py . --scheme rootless
# 第二个副本改成 --scheme roothide，后续 SCHEME 同步使用 roothide
SCHEME=rootless
python3 build-support/prepare_icons.py --store-icon /tmp/PengMotionWallpaper-icon.png
python3 verify_source.py --scheme "$SCHEME"
gmake clean THEOS_PACKAGE_SCHEME="$SCHEME" SDKVERSION=16.5
gmake package FINALPACKAGE=1 DEBUG=0 THEOS_PACKAGE_SCHEME="$SCHEME" SDKVERSION=16.5 TARGET=iphone:clang:16.5:15.0 ARCHS="arm64 arm64e"
```

禁止复用 RootHide 副本构建 rootless；禁止把 rootless DEB 改架构字段、改名或转换当 RootHide。`prepare_variant.py` 只改源元数据和只读 profile，绝不修补 Mach-O。

打包后严格照工作流做所有权规范化、固定 Icon URL，然后验收：

```sh
python3 verify_deb.py packages/PACKAGE.deb --scheme "$SCHEME" --store-icon /tmp/PengMotionWallpaper-icon.png --expected-tag peng-motionwallpaper-build-3
```

`verify_deb.py` 不运行包内代码，不依赖 lipo/otool；读取 ar/tar，检查控制元数据、完整文件白名单、0:0/权限、所有自有 Mach-O 双切片、新 ABI/min15/加载命令/方案依赖，以及 Info、filter、入口、只读 profile、原创图标逐字节一致。包内链接成功、libSandy 返回成功、静态验证通过，均不能代替真机 token 消费、素材读取、导入/删除、音频路由、性能或六场景交互测试。

## 实验适配边界

当前源码对六场景都有实际条件分支，但没有真机验收记录。现代通知清除依赖观察到原生 clear action 的来源和 sender 映射；未取得证据时保留系统原样。锁屏采用具体背景/前景接口，并提供 iOS 15 的 `slideableContentView` 候选，所有候选仍经过同父分支、顺序、覆盖与层级检查。桌面仅在系统壁纸控制器提供可验证的独立窗口、与桌面相同 active scene/screen 且满足透明与层级条件时挂载；未知或不透明组合直接退回原生，不将“被遮住”算作成功。iOS 17 头文件证据不证明 iOS 15/16 的所有私有接口布局。

历史本地 Linux clang 对象检查不是当前修复版的原生发行证据；旧 ABI arm64e 对象即使可编译也不能作为发行产物。发行必须由 macOS 上两套原生方案重新编译链接；最终包验收仍严格拒绝旧 ABI。所有开关默认关闭，安装后须逐场景开启验证；不保证所有场景在每个系统/设备上显示、零卡顿或与其他插件无冲突。没有设备测试时只提供实验预发行包。

## 当前发布门禁

工作流默认 `contents: read`，先执行离线 publication/gate 回归，再独立构建 rootless/RootHide，两个矩阵均强制执行旧 prefs、新 persistence 与全部 validator 回归，正常及 `-O` 模式都必须通过。显式测试模块导入确保缺文件报错，不用可能零测试成功的 discovery glob，也不跳过缺少 dpkg/icon 生成器的完整容器回归。

公开入口仍为 `workflow_dispatch publish=true`（默认 `false`），或完成源码/运行时审核、远端逐字核验后，最终 `main` 提交的 `[motionwallpaper-reviewed-release]` 标记；push 的 head commit 必须精确等于 `github.sha`。普通 push 不公开发布。仅 release job 有 `contents: write`，必须等双原生 build 及 validate-dual 成功，并重新严格汇总/验包。

`RELEASE_TAG=peng-motionwallpaper-build-3` 固定绑定 `0.1.2 / build3`，不取 Actions run number。发布 allowlist 仅接受该 tag，并拒绝将历史 build1/build2 commit 当作新修复版提交。资产仅四个：
- `com.penggg.motionwallpaper_0.1.2_iphoneos-arm64.deb`
- `com.penggg.motionwallpaper_0.1.2_iphoneos-arm64e.deb`
- `PengMotionWallpaper-icon.png`
- `SHA256SUMS`（精确覆盖两个 DEB 与 PNG）

发布器以 create-only API 创建精确指向 `github.sha` 的新 tag，既有 tag/release 不覆盖。创建 draft 后始终使用响应的 **release ID**，上传/回读使用 **asset ID**，不通过 by-tag 查找草稿，避开已复现的 HTTP404 路径。重新核验四资产字节/哈希、ID、大小、draft 身份和 tag SHA 后，才按同一 release ID 公开为 prerelease。

不自动补传、覆盖、重试或清理。若公开 PATCH 的响应失败，实际可能已公开，必须人工按 release ID 检查，不能声称“必然仍是草稿”或直接重跑。未获最终授权不上传源码、不触发公网 CI、不创建 release；私人参考录屏绝不分发。

只有完成最终审核并获明确授权后才可执行（本地准备不执行）：

```sh
gh workflow run motion-wallpaper.yml --repo Jsxl-png/ji-shi-xing-le --ref YOUR_APPROVED_BRANCH -f publish=true
```

仅构建验收使用 `-f publish=false`。完全离线发布安全回归：

```sh
cd build-support
python3 -m unittest -v test_publication.py test_workflow_gate.py
python3 -O -m unittest -v test_publication.py test_workflow_gate.py
```
