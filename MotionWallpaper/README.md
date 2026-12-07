# 鹏的动态壁纸 · MotionWallpaper

独立插件 **PengMotionWallpaper 0.1.4 / build 5 本地修复候选版**，作者 **鹏gg**。不是 PengVideo / PengSwitch 的合并版，不读取或迁移旧插件配置，不修改其他项目。包标识 `com.penggg.motionwallpaper`；与 `com.penggg.lockvideo`、`com.penggg.videowallpaper` 冲突，避免重叠 hook。

## 0.1.4 / build 5 候选范围与证据边界

本候选仅针对当前 gate5 共因，将音频中断与 visual 宿主准入分离。Begin 仅静音、pause，不调用 play，不强抢 audio category；无有效 End 时仅保留/尝试静态帧，绝不强制恢复动态播放。R1 正常 asset-ready 立即进入 player，不预生成 poster；正常启动后才 Began 时可能没有可用像素，静态尝试也可能失败。mount、owner/lifecycle、遮挡的真机根因均未确诊；R2 取消和资源回收结果未知，不能声称六背景已经全修好。

本地抽取/模型测试不是 AVFoundation、ARC 时序、设备显示或发行验收。0.1.3 / build4 已有正式发布及其验收记录原样保留；此候选不替代旧正式验收。

**0.1.2 / build3 用户真机仍无视频。** 已有只读诊断证明注入、启动、配置及已选媒体的文件检查正常；设置前台时 `home` 可见但不合资格。**设置前台快照不能独立确诊实际桌面前台的失败谓词，更不能确诊六场景的共同原因。** 通知卡片、操作、清除场景各自关闭的状态也不能改写成六场景已启用。文件可读不等于视频已显示，挂载结构通过不等于像素已呈现。

既有0.1.3中的非当前/不合资格 controller 条件性抢占修正及 v2 只读诊断保持不变；它们不是本候选新增或真机确诊的证据。**未实现或验证未知 iOS16.3 同root挂点，不宣称用户“视频覆盖系统壁纸”的优先要求已经真机修好，也未确诊共同根因。**

布局安全门继续保持 **`nativeWallpaper < video < foreground`**（前景包括桌面图标、锁屏时间与通知、控制中心按钮），只接受已有可证明的锚点、同父分支、顺序、覆盖、geometry及scene/screen安全路径。layout变化后仍须重新核验；未知布局明确拒绝并退回原生，不用全局顶窗、任意最大zPosition、全窗遍历或无证据私有selector绕过安全门。装饰view不接收触控；关闭、切换、锁/熄屏按原状态机移除/暂停，不永久改变原生层。

保留同一偏好域、全部原有键、原偏好、媒体及已有选择；不清空、不迁移、不要求重新导入，不自动打开总开关、任何场景或声音。保留0.1.2的真实缩略图、持久化、导入刷新和干净构建图标回归。**无设备实测；普通rootless与RootHide仍属实验适配，iOS15.0–17.0仅为代码目标。**

真机仍须覆盖：相册与文件各自导入、真实缩略图与复用/删除后的列表正确性、选择及预览、开关切换后离开/返回、终止并重开设置、SpringBoard重载后读取、导入失败/取消、跨场景删除引用，以及六场景实际显隐、覆盖顺序、交互、播放/暂停和音频路由。静态/合成数据/源码门禁不等于这些验收。

公开的 `0.1.0 / build1`、tag `peng-motionwallpaper-build-1`、commit `9986a3449d09c0ac2a777a786c2886a2ca6ab806`，`0.1.1 / build2`、tag `peng-motionwallpaper-build-2`、commit `19b4193d2191346fc389a87b447323c178e629fa`，以及 **`0.1.2 / build3`、tag `peng-motionwallpaper-build-3`、commit `9886ed8ce9aeda48b05593f7f6d2468514408d4b`** 和所有既有资产永久不可变：不移动tag，不覆盖或补写旧release。本候选拟固定 `0.1.4`、bundle build `5`、新tag `peng-motionwallpaper-build-5`，不随Actions run number漂移。**本轮仅隔离本地元数据/源码和验证，禁止网络preflight、upload、seal、dispatch、Actions、tag/Release及整包编译。全源最终SHA及本地门禁结论以外部验收报告为准；本README不构成整体PASS或发布授权。** 用户已明确选择“授权双包”，允许在最终门禁和父级独立审核通过后公开到 Jsxl-png/ji-shi-xing-le，作为普通 rootless + 原生 RootHide 实验预发行；此授权不等于本轮已通过、source approval、工具授权或正式封存，亦不允许私人媒体或修改旧tag/assets。

## v2 只读诊断边界

- `PMDiagnostics.h`冻结v2协议：**77个固定token**（旧索引0..8不变，新增68个extra状态），六场景顺序及通知namespace不变；资格/挂载原因按enum数值解码，不能把未知值算成功。
- **1024 nonce cap + 64 ring**：每个非零nonce在首次写状态尝试前一次性消耗，失败也消耗；1024容量不淘汰，满后新请求超时直至进程重启，不影响正常播放。写任意状态前使response无效；全部77token所需状态成功后才回显nonce，读取前后均校验。超时不证明未注入，也不构成进程认证。
- 历史是内存内固定64条数值事件环，只由已有真实事件或缓存状态改变记录并去重；设置前台读取不得清空/覆写用户刚访问的实际场景历史。不记录路径、文件名、媒体、通知内容、窗口/对象地址或截图，不新增常驻诊断轮询。
- **请求仅读缓存及单调时钟**，不因诊断请求读取媒体/检查文件、触发reconcile/adopt/discovery/mount/播放或写偏好。文件可读、playerReady、imageDecoded、mounted分别是不同阶段；均不能单独当作肉眼已显示或覆盖顺序正确。
- 生命周期事件行的gate/mount/eligible/player来自上一份reconcile缓存，current/life/visible是事件时采样；后续Reconcile/Safety行才是新计算。场景是多个宿主的聚合OR，mounted和mountRejected可共存，不代表每个owner具有相同理由。不能把事件行当作同一owner原子准入快照。
- 正常load/layout不合成appearance，但启动时保留typed已加载owner的几何可见性接管例外。跨owner交互取消转场仍依赖真实appearance回调恢复，尚未证明全部交错顺序；不靠可见性强夺其他owner，不声称这些条件性风险已解决。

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

## 真正双原生构建（仅未来授权后的说明，本阶段禁止执行）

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
python3 verify_deb.py packages/PACKAGE.deb --scheme "$SCHEME" --store-icon /tmp/PengMotionWallpaper-icon.png --expected-tag peng-motionwallpaper-build-5
```

`verify_deb.py` 不运行包内代码，不依赖 lipo/otool；读取 ar/tar，检查控制元数据、完整文件白名单、0:0/权限、所有自有 Mach-O 双切片、新 ABI/min15/加载命令/方案依赖，以及 Info、filter、入口、只读 profile、原创图标逐字节一致。包内链接成功、libSandy 返回成功、静态验证通过，均不能代替真机 token 消费、素材读取、导入/删除、音频路由、性能或六场景交互测试。

## 实验适配边界

当前源码对六场景都有实际条件分支，但没有真机验收记录。现代通知清除依赖观察到原生 clear action 的来源和 sender 映射；未取得证据时保留系统原样。锁屏采用具体背景/前景接口，并提供 iOS 15 的 `slideableContentView` 候选，所有候选仍经过同父分支、顺序、覆盖与层级检查。桌面仅在系统壁纸控制器提供可验证的独立窗口、与桌面相同 active scene/screen 且满足透明与层级条件时挂载；未知或不透明组合直接退回原生，不将“被遮住”算作成功。iOS 17 头文件证据不证明 iOS 15/16 的所有私有接口布局。

历史本地 Linux clang 对象检查不是当前修复版的原生发行证据；旧 ABI arm64e 对象即使可编译也不能作为发行产物。发行必须由 macOS 上两套原生方案重新编译链接；最终包验收仍严格拒绝旧 ABI。所有开关默认关闭，安装后须逐场景开启验证；不保证所有场景在每个系统/设备上显示、零卡顿或与其他插件无冲突。没有设备测试时只提供实验预发行包。

## 当前发布门禁

工作流默认 `contents: read`，先执行离线 publication/gate 回归，再独立构建 rootless/RootHide，两个矩阵均强制执行旧 prefs、新 persistence 与全部 validator 回归，正常及 `-O` 模式都必须通过。显式测试模块导入确保缺文件报错，不用可能零测试成功的 discovery glob，也不跳过缺少 dpkg/icon 生成器的完整容器回归。

公开入口仍为 `workflow_dispatch publish=true`（默认 `false`），或完成源码/运行时审核、远端逐字核验后，最终 `main` 提交的 `[motionwallpaper-reviewed-release]` 标记；push 的 head commit 必须精确等于 `github.sha`。普通 push 不公开发布。仅 release job 有 `contents: write`，必须等双原生 build 及 validate-dual 成功，并重新严格汇总/验包。

`RELEASE_TAG=peng-motionwallpaper-build-5` 拟固定绑定 `0.1.4 / build5`，不取Actions run number。发布allowlist仅接受该新tag，并拒绝将历史build1/build2/build3 commit当作新候选提交；build4 tag 亦明确拒绝，已有0.1.3正式发布及其验收保留；旧0.1.2/tag `peng-motionwallpaper-build-3`不变。资产仅四个：
- `com.penggg.motionwallpaper_0.1.4_iphoneos-arm64.deb`
- `com.penggg.motionwallpaper_0.1.4_iphoneos-arm64e.deb`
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
