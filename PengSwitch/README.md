# 鹏的动态开关 0.2.6

作者：鹏gg。原创动态 UIKit UISwitch 外观插件。0.2.6 / build 9 的兼容目标为 **iOS/iPadOS 15.0～17.3.1**：能够实际运行相应系统的 **64 位 iPhone/iPad**，并且具有真实可用的 tweak injection；不设机型白名单。只构建普通 **Rootless 无根**与原生 **RootHide 隐根**两个包，arm64 + arm64e、最低部署 15.0 不变；**不支持 iOS 14、不制作 rootful 有根包**。目标不是全设备/全系统实测、越狱可用性或 17.3.1 真机通过声明。详见 [兼容范围](COMPATIBILITY.md)。

## 本版功能

- 商店与系统设置入口统一使用原创紫色开关头像，设置面板保持紫黑卡片风格，包详情为中文。改头像不会删除内置写轮眼主题。
- **23 款内置主题，注册顺序及 ID 以 baseline-source23 为准，不新增或重排。** 第 3/4/5 款采用新六眼参考（0353）造型与首套双态 scan/fold/pulse 轨道，保持 64×31pt、27pt 拇指及 OFF x=2 / ON x=35。第 9 款「须佐与夜凯·联动」保留 64×31pt 紫红双态长轨道。第 17 款「薄荷流线」恢复 0.2.5 的完整光环与白芯外观，51×31pt、薄荷绿 ON／灰色 OFF；三条拖尾只取 025 上、中、下错峰入场段，跟随本次实际拇指位置动画。内置完整拇指在 ON/OFF 两方向各轻微回弹一次（默认 300ms、1.2pt），成功解码的自定义拇指保留普通 250ms 过渡；不统一延迟 100ms，不恢复退出淡出或持续循环，静置及重入不补播。第 18 款「虚空旋涡·雷」保留原创紫色旋涡效果。第 19 款 `v_suntrailbear` 保持 ID，视觉更新为简约蓝熊侧睡 OFF／醒来 ON，51×31pt；OFF 两条短线 breath、ON 沿边 sweep。第 20～22 款 simple 与第 23 款「双环流转」ring C1 保持。以上是最终合并契约，不把本 metadata-only 副本当成已实现、已通过 final binding 的运行时代码；最新第 17 款仍须合并与核验。私密视频、抽帧不进入公开源码或安装包，未经设备比对不承诺像素及时序完全一致。
- 早期 0.2.2 的删除迁移规则保留；旧配置引用已删除的 ID 时安全回退紫色。当前第 3～5 款以本版新六眼及双态轨道契约为准，不沿用历史编号叙述来覆盖当前注册。所有图案原创向量绘制；液态玻璃只是原创视觉近似，不移植新版系统控件、不提供真实背景折射。
- 原第 9～16 项为视频参考的原创双状态设计：「须佐与夜凯·联动」「鸦影与白羽」「日月星珠」「彩虹云·流动」「日落·流动」「荧光珊瑚·流动」「星云·流动」「冰晶·流动」。前七项有完整双态参考；冰晶仅在小开关中展示一个状态，另一状态是原创配对设计，不冒称录屏展示过。私密参考录屏和抽取帧不打入源码、安装包或公开仓库。
- 主题的持续轨道动态沿用现有 run/stop/速度门禁；第 3～5 款以新 scan/fold/pulse 双态实现为最终要求，不能称为旧拇指原样不变。须佐、夜凯以及视频参考衍生主题仍为原创向量设计。
- 新轨道运动沿用「持续动态」和速度设置，新拇指使用独立旋转开关；关闭持续动态、退后台、停用、离窗或开启减弱动态效果时停止自有动画并恢复完整静态外观。有效自定义轨道素材（包括 GIF）优先；轨道与拇指素材来源相互独立，无效素材回退内置主题。菜单缩略图静态，左侧开关预览与实际注入控件共享渲染器。
- 顶部为深紫渐变、原创四角星与「轻触之间，动感随心流转。」文案；**「启用动态开关」并入同一顶部导航展示卡片**，不再独立占一张卡片。总开关键、默认关闭与保存事件不变。按用户最新要求，页面最底部居中同一行显示「鹏的动态开关 · 版本 0.2.6」，版本号实际从 bundle 动态读取；独立的作者行删除，其余两行短文案保留在该行上方。包名、包作者字段和设置入口名称不改变。三种 navigationItem appearance 仅配置本页面；沿用旧版共享导航栏紫色 tint 的行为，往返其他页面的实际颜色仍需设备检查。
- 点击当前主题按钮打开原生 `UIMenu` 悬浮菜单，菜单有名称、缩略图和选中态。点选保存，点击外侧取消；不再页内展开主题网格，不增加二级设置页。
- 「开关预览」和「内置主题」横向等宽并排，左侧原生预览可点按/滑动，右侧点击选主题。选择主题不改变预览 ON/OFF、总开关或自定义素材。
- ON/OFF 拇指分别 **60%～180%**，默认均为 **100%**，各自有滑杆和恢复按钮，保存以 **5%** 为一档。拖动只实时预览，松手/取消或非 tracking 的无障碍 ValueChanged 提交当前状态的键，不强制切换预览状态。
- `thumbScaleOn` / `thumbScaleOff` 独立保存。仅对应新键缺失时回退旧 `thumbScale`；新键存在但类型非法或数值非有限时，该状态单独回到 100%。默认配置不预填新键，以免遮蔽旧值迁移。
- 两状态淡化期间也保留各自尺寸。第 3/4/5/9 款装饰轨道为 64×31pt，第 3～5 款保持 27pt 拇指、OFF x=2 / ON x=35；其他主题标准画布为 51×31pt。不改原生 UISwitch 的 bounds、约束、状态或点击区域，外延 13pt 仅为装饰，可能被宿主裁剪且不保证可点击。180% 拇指直径为 **48.6pt**，不能保证宿主布局容纳。第 17 款的最终要求是恢复 0.2.5 观感并由真实 thumb 驱动轨道拖尾；不能以独立 .84/.90 进度冒充跟随。原生跟踪期间保留自有外观与系统皮肤遮盖、RTL、快速反转、宿主回滚及抗锯齿边缘均需最终源码与设备回归。
- 自定义素材两列排列：第一行 ON 拇指 / OFF 拇指，第二行 ON 轨道 / OFF 轨道。各位置独立从相册导入 PNG、JPEG、HEIC/HEIF 或 GIF，支持替换、单独清除及全部清除，无有效素材时回退主题。
- 通过系统照片选择器按需导入，不读取整个照片库，不上传素材。**GIF 按实际内容每文件最多 35 MiB / 120 帧；PNG、JPEG、HEIC/HEIF 静态输入仍最多 16 MiB。** GIF、PNG、JPEG 保留通过验证的原字节。HEIC/HEIF 只接受单张，原始元数据先通过预算，再使用带方向变换的最长边 ≤192px 缩略图真正编码为 PNG；不保留原分辨率，不通过改扩展名冒充转码。输出会重新检查实际 PNG 类型、单帧及预算。缩略图只显示首帧，实际开关按预算解码播放。
- 保留持续动态、拇指旋转和速度、平滑位置/淡化过渡；减弱动态效果、退后台或离窗时停止自有动画。

## 作用范围与安全边界

使用 UIKit 框架过滤，仅在允许注入的主应用 `.app` 进程 hook 标准 UISwitch；跳过扩展和无关后台 daemon。实际覆盖受应用注入配置、沙盒读取和控件实现影响，不保证 App 自绘开关、全部 SwiftUI 自定义风格、网页、非标准尺寸或控制中心按钮。不要为外观关闭银行/支付 App 的安全设置。

装饰仅为自有 CALayer，不插入或重排原生 UISwitch 的 UIView，不覆盖命中区域、手势或无障碍。读取原生真实状态，不猜翻转、不替宿主补发事件；宿主回滚时必须跟随真实值。平滑反转使用当前 presentation 状态，过期完成回调由 serial guard 过滤。

配置后台异步读取及合并，不在 layout/主线程同步申请 libSandy 授权。**沿用旧版的素材冷加载限制仍存在：自定义素材首次 cache miss 可由 layout 调用链同步 open/read/解码；本版未实现“layout 零文件 I/O”，首次显示可能卡顿，不能承诺零延迟。** 后台、离窗、减弱动态与自有根层隐藏有显式停动路径，但任意祖先隐藏且无后续刷新时，不保证立即移除所有动画 key。第 9 款、旧第 17 款曾记录过效果子树 6/4 层、含容器完整树 14/12 层；这是历史测量，不是本轮第 3～5/17/19 款最终树层数保证。最终性能须重新测量。素材使用 UUID 名、regular file、no-follow/openat 检查；GIF 实际内容最多 35 MiB / 120 帧，静态输入最多 16 MiB。所有原图继续受 4096 单轴、1600万单帧/9600万累计像素保护，运行时最长160px、设置缩略与HEIC中间图最长192px；HEIC中间图与PNG验证共用12 MiB可见解码计费。超预算原图先拒绝，不能先全图解码后靠缩小绕过。超限、非法格式、读取失败应安全回退，不能伪装成功；12 MiB计费不等于对ImageIO内部临时分配的绝对峰值保证。首次解码与图层性能仍需真机评估。

## 安装与实验性说明

| 实际环境 | 选择的 DEB | 自有 Mach-O |
| --- | --- | --- |
| 普通 Rootless，例如用户当前 Dopamine | `iphoneos-arm64.deb` | arm64 + arm64e |
| 原生 RootHide | `iphoneos-arm64e.deb` | arm64 + arm64e |

DEB 架构字段用于区分打包方案，不意味着删除 arm64 slice 或建立机型白名单。不要互换两包，不要混装对应方案的 PreferenceLoader、libSandy 或注入依赖。安装后注销一次，完全结束「设置」后重开，进入「鹏的动态开关」手动启用总开关；新配置默认关闭，明确保存的旧值保留。先停用其他开关美化，已运行的其他 App 需结束后重开才会首次加载新版本。

RootHide 为实验方案：按官方原生 Theos、动态 jbroot 和链接协议构建，不是改名/转换包，但实际 `.jbroot` 解析、Preferences 保存、素材导入、sandyd/token 消费和文件重读仍需对应设备测试。只读 profile 不授权设置面板写入。仅 Bootstrap 不等于完整 RootHide 越狱，不能保证 securityd/SandyProxy 或额外系统注入能力，也不宣称 Bootstrap/Serotonin 已完整支持。

先验证默认关闭时原生行为，再启用并测试点击/拖动、快速反转、程序化 setter、宿主拒绝变化、前后台、VoiceOver、RTL、大字体、两款第三方 App、静态素材及 GIF。冲突时关闭插件或在安全模式卸载。CI 编译及结构检查不等于真机通过，更不等于全部机型/系统已覆盖。不要为了安装本插件升级系统。

## 全局读取与权限

依赖真实的 `com.opa334.libsandy (>= 1.1.6-4)` 及其 sandyd，必须来自当前方案/架构的相容软件源。`PengSwitch_ReadOnly` profile 只申请以下两个位置的 `com.apple.app-sandbox.read` 文件权限，不开放整个用户目录，不申请写权限：

- `/var/mobile/Library/Preferences/com.penggg.dynamicswitch.plist`
- `/var/mobile/Library/Application Support/PengSwitch`

`AllowedProcesses=[*]` 是所有应用申请这两处只读权限的资格，不是全盘访问。能注入的应用可以读取选入的配置与素材，请不要将秘密或敏感图片作为全局主题素材。配置无权限时保留原生开关，素材不可读时回退内置图案。返回 profile 成功也必须重新 open 验证，不能永久缓存一次失败。

运行时代码和设置保存始终使用真实 `/var/mobile/...`。普通无根 profile 使用相同路径；RootHide profile 使用 `/rootfs/var/mobile/...` 编码，由官方 sandyd 的 `jbroot()` 转回真实用户路径，避免误指随机 jbroot 内另一份数据。不能把运行时 open 路径也盲改为 `/rootfs`，更不能以通配 read-write 权限掩盖保存失败。

## 双原生构建与图标

每种方案使用独立干净 checkout，调用顺序为：

```sh
python3 build-support/prepare_variant.py . --scheme rootless  # 另一副本用 roothide
python3 verify_source.py --scheme rootless
python3 prefs/generate_icon.py --store-icon /path/PengSwitch-icon.png
# 使用同一方案的 Theos link-only interface，再原生 make clean / package
```

CI 固定 `roothide/theos@958fea4f779943505b15b93c88bb4db8d97b346d` 和递归子模块，原生构建 rootless / roothide 矩阵。SDK 源提交为 `theos/sdks@0222fd5413cf4b9af096f37b4621afa2688572f7`：目录名为 `iPhoneOS16.5.sdk`，但其 `SDKSettings.plist` 声明 Version 16.4，日志如实展示元数据和 Apple 工具链。两个方案均最低部署 15.0、arm64+arm64e；浮动宿主/Homebrew 不构成字节级完全可复现保证。

分别使用 `build-support/libsandy.tbd` 与 `libsandy-roothide.tbd`，都是 SDK 文本链接接口，不含运行实现，绝不打入 DEB。只编译本插件和设置组件，不重编译外部 libSandy，不执行会生成有根包的依赖安装脚本。真实运行库由包管理器提供。详见 [构建接口](build-support/README.md)。

图标由纯 Python 原创 `purple-toggle-v1` 代码生成，无下载图片或字体。29/58/87px 设置图标进入 bundle，512px 商店 PNG 作为 Release 资产。源码默认普通无根本地图标 fallback；隐根准备时改 entry 为相对 `icon.png` 并移除 control 本地 Icon，绝不硬写随机根。编译后用 `prepare_store_icon.py` 仅修改 extracted DEBIAN/control，将两包商店 Icon 都绑定本次 `peng-switch-build-N` 的同一 HTTPS PNG；随后重包保证 profile 0:0/0644，不替换编译二进制。软件源覆盖字段或缓存旧索引仍需其维护者更新。

只有两个构建及逐 slice load command、最低部署、payload、只读 profile、入口、图标均验证成功才发布。最终 Release 恰好含两个 DEB、共用 PNG 和覆盖三项的裸文件名 `SHA256SUMS`；缺一包就不发行。图像、合成 fixture 和源码校验不冒充可运行成品。

## 历史

0.2.1 的共用 60%～140% 和页内主题网格被本版双状态独立 60%～180%、原生悬浮菜单替代。0.2.0 改为直接单页全部设置及可交互独立预览；0.1.1 改为 CALayer 装饰、原生 ValueChanged 监听和默认关闭。旧安装包不包含本轮新增功能。


## 0.2.6 第 18 款主题契约

`v_voidvortex` 显示名为「虚空旋涡·雷」，保持标准 51×31pt 轨道和 27×27pt 拇指，不改变原生 UISwitch bounds 或 hitbox。静态图与 neutral base 均由 `PSVideoThemes.h` 的 header-only CoreGraphics/UIBezierPath 函数确定性绘制；视频仅作设计参考未上传。运行时动画使用 `video.voidvortex`，新增且不复用旧 44 个动画层 key：`ps.track.video.voidvortex.arc`、`.outline`、`.energy`、`.core`。所有 motion 仍受持续动态、speed、Reduce Motion、active/enabled、可见状态及现有 stop/clear 门禁控制。

本副本版本为 0.2.6 build 9；未封存上传、执行公开CI或生成发行DEB。本地SDK对象编译不是链接、签名、安装包或真机验收。工作流原稿 `peng-switch026.yml` 已形成独立修订稿 `final-workflow026/peng-switch.yml`：经最终源码绑定、完整离线 source/原1126/新回归后，最后升级远端现有 `.github/workflows/peng-switch.yml` 入口，以保留真实CI运行序列，再执行source、双原生构建及发行四任务。缺少 final-source binding 必须失败关闭，不以旧模板、baseline-preflight 或旧025校验替代。tag只取触发后的真实 `github.run_number`，不预测build15、不改旧025 commit/tag/assets；历史tag内的025工作流保持原样。
