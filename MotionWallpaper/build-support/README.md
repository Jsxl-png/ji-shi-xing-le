# 原生构建支持资源与来源

本目录只提供可审阅的准备脚本和链接接口，不提供运行库。设置/运行时源码由其他代理维护。

## 固定上游

- 官方 RootHide Theos：`https://github.com/roothide/theos`，`958fea4f779943505b15b93c88bb4db8d97b346d`。
- 递归子模块由提交锁定，包括 headers `e1132e2bbc3ca15c50e2311bcd349cb7353409e1`，lib `85e9b5b8aff11bbefc59525c64c8f55149926e56`。
- SDK 源 `https://github.com/theos/sdks`，`0222fd5413cf4b9af096f37b4621afa2688572f7`，只取 `iPhoneOS16.5.sdk`。
- libSandy header 源 `https://github.com/opa334/libSandy`，`9c77311172485e92bf0c439391be5a9565c877e4`；SHA256 `5b1bf6902e5df9d63fd62221f842206afab895b6362f29d5f1e929debc39bc04`。

本次重新下载核对了 header 哈希及 API `int libSandy_applyProfile(const char *)`；重新读取固定 Theos `vendor/mod/roothide/package/deb.mk` 确认原生架构为 iphoneos-arm64e；`vendor/mod/rootless/instance/rules.mk` 的普通 rootless v2 rpath 不能误判为 RootHide 链接。

## 复用 PengSwitch 已核验的原生接口

| 方案 | 文件及 SHA256 | 精确 install name |
|---|---|---|
| rootless | `libsandy.tbd` / `0f4c572d0fed4721062614cb36a7d01f7435055549f42a463a8a138150795ff4` | `@rpath/libsandy.dylib` |
| RootHide | `libsandy-roothide.tbd` / `2033519e10309ab85aa09e74205ee7e37443d325fb7b308adc8680c084dcf9a8` | `@loader_path/.jbroot/usr/lib/libsandy.dylib` |

两者均为 arm64-ios + arm64e-ios、导出 `_libSandy_applyProfile` 和 `_libSandy_works`，current/compatibility **0.0/0.0**，与官方运行库 LC_ID_DYLIB 一致；不能编造 1.0 链接版本。

继承的独立运行库审计依据（本次没有重复下载 DEB）：
- 官方普通 rootless 包：`https://raw.githubusercontent.com/opa334/opa334.github.io/86d057401672b119d363c3e43c9eb5a0d8a40e2f/debs/com.opa334.libsandy_1.1.6-4_iphoneos-arm64.deb`，SHA256 `568c98650d8b452d68a1f893ec87f02a4f7082848b1abeec80531c4c9d484065`。
- 官方 RootHide 包：`https://raw.githubusercontent.com/roothide/roothide.github.io/6ff51f2012b268335bf30c1c29476a4315ce1aeb/debfiles/com.opa334.libsandy_1.1.6-4_iphoneos-arm64e.deb`，SHA256 `81a1eeb17480b6ee200f8f4bf815892e6f58cc55f5aea6d7abe899db11da4bb5`。

CI 将对应 TBD 放入 `$THEOS/lib/iphone/{rootless,roothide}/libsandy.tbd`，安装固定头文件，**不构建/安装上游 libSandy**。真实运行库是设备依赖，绝不能放入本 DEB。

## 准备、暂存和汇总

`prepare_variant.py SOURCE --scheme rootless|roothide` 只接受本插件身份、两份精确 TBD、固定相对入口图标以及 SpringBoard 两项只读扩展；拒绝源 symlink、混合 profile、字段重复和未知架构。RootHide 修改 Architecture、移除源本地 Icon、把 profile 路径改为 `/rootfs/var/mobile/...`；同方案幂等，不允许 RootHide 副本回退 rootless。每文件原子替换不等于多文件事务；任何 I/O 失败须弃用整个副本。

canonical 入口/profile 位于 `build-support/resources/Library/`；根 Makefile after-stage 暂存到逻辑 Library，由 Theos 方案决定最终前缀。rootless 最终 `/var/jb/Library`；RootHide 最终 `Library`。不生成 `.jbroot` 包内链接。不改运行时真实素材路径。

`prepare_icons.py` 调用可信 prefs 原创 `icon_png(size)`；`prepare_store_icon.py` 仅修改解出的 `DEBIAN/control` 的固定仓库/固定 tag HTTPS Icon。工作流只规范化所有权和 Icon 元数据，不修补或转换已编译二进制。

`assemble_release.py` 要求两个不同输入目录，每目录恰好 DEB、共用 512px PNG、完整 SHA256SUMS 三个普通文件，拒绝链接/不安全清单名/缺少任何方案/哈希错误/图标不同。提交输出前再次调用完整 verify_deb；最后原子 rename 新目录。没有发布操作。
