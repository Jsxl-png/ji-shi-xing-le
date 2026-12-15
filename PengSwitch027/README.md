# 鹏的动态开关 0.2.10 · Build 15｜正式版本候选

这是源码和构建工具，不是可安装包。Build 15 修正全局 `setOn:` / `setOn:animated:NO` 把主题状态直接写到终态、后续事件失去动画起点的问题。可见、已初始化的 UIKit UISwitch 状态变化先保留已渲染状态，合并同一轮应用回写后再从原生最终值启动所选主题过渡；取消固定 80ms 截止时间。支持不同有效尺寸的 UISwitch，不修改原生值、事件、手势或命中区域。第 1–23 款保留 0.2.6 主题动画，第 24–40 款保留 0.2.8 图案、专属时长和分层过渡；首绘/后台/禁用/减弱动态仍静态恢复。

本候选正式版号为 **0.2.10**，内部构建号 **Build 15**。本地源码、静态验证通过不代表包已发布或真机适配已完成。适配目标包含微信、Shadowrocket、时钟、系统设置及国内外应用使用的 UIKit UISwitch，并非逐个 App 真机验收结论。未加载插件的进程、自绘控件、网页和非 UISwitch 的自定义 SwiftUI 风格不能由此 Hook 自动覆盖。保留设置预览及设置首页。

## 验证

从解压目录执行，使用 Python 3.12（含 lzma）、C++17，禁止 `-O/-OO`。macOS 建议先将 `$TMPDIR` 换为 `pwd -P` 得到的物理目录。插件源码不能经过软链接路径。内层树中不能提前生成图标、`.theos` 或包文件。

```sh
cd PengSwitch027
python3 -B run_local.py
python3 -B test_deb027.py
bash -n build_native027.sh
```

前者执行源码、布局、原版交互对照、旋转、负测和变体检查。后者执行独立的归档与资源单元测试，不生成 DEB。可选参数 `--release17 目录` 要求本机持有原始 #17 两个 DEB，使用固定哈希，不联网；`--objects 目录` 使用候选编译的四个 `.o` 与 `objects.json` 验证特征。旧包和目标文件不随源码分发。没有使用旧版完整 1126 回归作为新版合格证明。

## 原生构建

独立工作流只允许 `workflow_dispatch`，不会因 push 自动运行。GitHub 要求工作流文件在默认分支存在才能手动触发；此归档不是上传或合并授权。仅凭本地 YAML 检查不能保证远端 runner、依赖、链接及打包成功。若未来只允许在新分支运行，需要另行规划触发方式，不能直接调用旧版发布工作流。

原生环境参照工作流的 Theos、递归子模块、SDK、头文件、链接接口固定版本及构建工具。预备好环境并设置 `THEOS` 后，可从本目录在 macOS 使用全新输出路径：

```sh
bash build_native027.sh rootless "$PWD/out/rootless"
bash build_native027.sh roothide "$PWD/out/roothide"
```

每种方案从全新源树准备和编译，不从另一 DEB 转换。两个二进制均要求 arm64 + arm64e。SDK 路径名为 16.5，但本基线 `LC_BUILD_VERSION` 为 16.4，最低 iOS 15.0；不一致时停下核对。原生输出必须仅有一个 DEB，重包后以另一个干净副本验收。每个方案包含一个 DEB、单独的 512px 图标、`verification.json`、`SHA256SUMS`。只将通过验证的方案作为临时 artifact；矩阵可能单边成功，不能当作双包完成。普通无根的 `Icon` 沿用本地路径，RootHide 省略该字段；不写虚构的 Release 地址。

## 产物复核

对每个方案在产物目录执行 `shasum -a 256 -c SHA256SUMS`，再用相同源码的 `verify_deb027.py` 独立复验，例如：

```sh
python3 -B verify_deb027.py --scheme rootless out/rootless/com.penggg.dynamicswitch_0.2.10_iphoneos-arm64.deb --store-icon out/rootless/PengSwitch-icon.png
python3 -B verify_deb027.py --scheme roothide out/roothide/com.penggg.dynamicswitch_0.2.10_iphoneos-arm64e.deb --store-icon out/roothide/PengSwitch-icon.png
```

按锁定版本的项目格式验收，不是通用 DEB 解析器。校验代码页哈希不等同于验证签名者身份；静态字符串、选择器及资源不能证明运行行为，也不能证明编译源与二进制完全对应。图标要求生成字节一致，跨平台压缩库差异可能需人工复核。真实安装、注入和真机效果仍未验证。发布流程与商店图标政策不在此草案范围内。
