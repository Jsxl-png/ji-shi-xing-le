# 鹏的动态开关 0.2.3

作者：鹏gg。原创动态 UIKit UISwitch 外观插件。最终代码目标为 **iOS 15.0～17.0**，不设设备型号白名单；只构建普通 **Rootless 无根**与原生 **RootHide 隐根**两个包，**不支持 iOS 14、不制作有根包**。代码目标不代表全部设备/系统组合存在可用越狱、能够注入或已经实测。详见 [兼容范围](COMPATIBILITY.md)。

## 本版功能

- 商店与系统设置入口统一使用原创紫色开关头像，设置面板保持紫黑卡片风格，包详情为中文。改头像不会删除内置写轮眼主题。
- **16 款原创主题**：按 0.2.2 原编号删除第 3～12、16、17、18 款；保留紫、蓝、三勾玉、三刃、六芒、液态玻璃，以及此前追加的「须佐」「夜凯」，组成前八项。旧配置引用已删除的 ID 时安全回退紫色，不恢复旧静态主题。
- 后八项为视频参考的原创双状态设计：「须佐与夜凯·联动」「鸦影与白羽」「日月星珠」「彩虹云·流动」「日落·流动」「荧光珊瑚·流动」「星云·流动」「冰晶·流动」。前七项有完整双态参考；冰晶仅在小开关中展示一个状态，另一状态是原创配对设计，不冒称录屏展示过。私密参考录屏和抽取帧不打入源码、安装包或公开仓库。
- 原第 13「写轮眼·三勾玉」、14「万花筒·三刃」、15「万花筒·六芒」仅增强**轨道动态**，旧拇指画法保持不变。保留的须佐、夜凯分别使用紫色能量与赤橙气焰轨道，视频新增主题另有联动甲面、振翼鸟群、星珠、公转星云、波动云尾、太阳地平线、水母气泡及雪晶等独立运动。所有图案原创向量绘制，不提取动漫或录屏素材。液态玻璃只是原创视觉近似，不移植新版系统控件、不提供真实背景折射。
- 新轨道运动沿用「持续动态」和速度设置，新拇指使用独立旋转开关；关闭持续动态、退后台、停用、离窗或开启减弱动态效果时停止自有动画并恢复完整静态外观。有效自定义轨道素材（包括 GIF）优先；轨道与拇指素材来源相互独立，无效素材回退内置主题。菜单缩略图静态，左侧开关预览与实际注入控件共享渲染器。
- 顶部为深紫渐变、原创四角星与「轻触之间，动感随心流转。」新文案，不照搬参考图名称、英文或宣传文字；品牌「鹏的动态开关」、作者说明和从 bundle 读取的版本号移到滚动内容底部居中，导航外观仅作用于本页面。
- 点击当前主题按钮打开原生 `UIMenu` 悬浮菜单，菜单有名称、缩略图和选中态。点选保存，点击外侧取消；不再页内展开主题网格，不增加二级设置页。
- 「开关预览」和「内置主题」横向等宽并排，左侧原生预览可点按/滑动，右侧点击选主题。选择主题不改变预览 ON/OFF、总开关或自定义素材。
- ON/OFF 拇指分别 **60%～180%**，默认均为 **100%**，各自有滑杆和恢复按钮，保存以 **5%** 为一档。拖动只实时预览，松手/取消或非 tracking 的无障碍 ValueChanged 提交当前状态的键，不强制切换预览状态。
- `thumbScaleOn` / `thumbScaleOff` 独立保存。仅对应新键缺失时回退旧 `thumbScale`；新键存在但类型非法或数值非有限时，该状态单独回到 100%。默认配置不预填新键，以免遮蔽旧值迁移。
- 两状态淡化期间也保留各自尺寸。仅改视觉图案，不改原生轨道、端点或点击区域。180% 对应直径 **48.6pt**，在 51×31pt 原轨道外最多外溢 **8.8pt**；宿主/祖先视图仍可能裁剪，不修改宿主裁剪掩盖限制。原生触摸跟踪期间仍可暂时显示原生外观。
- 自定义素材两列排列：第一行 ON 拇指 / OFF 拇指，第二行 ON 轨道 / OFF 轨道。各位置独立导入 PNG、JPEG、GIF，支持替换、单独清除及全部清除，无有效素材时回退主题。
- 通过系统照片选择器按需导入，不读取整个照片库，不上传素材。HEIC 等需先真实转换格式，改扩展名不算转码。GIF 保留原字节，缩略图只显示首帧，实际开关按预算解码播放。
- 保留持续动态、拇指旋转和速度、平滑位置/淡化过渡；减弱动态效果、退后台或离窗时停止自有动画。

## 作用范围与安全边界

使用 UIKit 框架过滤，仅在允许注入的主应用 `.app` 进程 hook 标准 UISwitch；跳过扩展和无关后台 daemon。实际覆盖受应用注入配置、沙盒读取和控件实现影响，不保证 App 自绘开关、全部 SwiftUI 自定义风格、网页、非标准尺寸或控制中心按钮。不要为外观关闭银行/支付 App 的安全设置。

装饰仅为自有 CALayer，不插入或重排原生 UISwitch 的 UIView，不覆盖命中区域、手势或无障碍。读取原生真实状态，不猜翻转、不替宿主补发事件；宿主回滚时必须跟随真实值。平滑反转使用当前 presentation 状态，过期完成回调由 serial guard 过滤。

配置后台异步读取及合并，不在 layout/主线程同步申请授权。素材使用 UUID 名、regular file、no-follow/openat 检查，最大 16MiB、120 帧、4096 单轴、1600万单帧/9600万累计像素及 12MiB 解码预算。超限、非法格式、读取失败应安全回退，不能伪装成功。首次解码性能仍需真机评估。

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
