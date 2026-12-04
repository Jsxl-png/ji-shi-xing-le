# 鹏的锁屏视频

作者：**鹏gg** · 包名 `com.penggg.lockvideo` · 版本 `0.1.0`

面向 **iPhone 14 Pro / iOS 16.3 / Dopamine（多巴胺）Rootless** 的实验性锁屏与桌面视频壁纸插件。**编译通过不代表已真机验证**；SpringBoard 私有视图结构可能随系统版本改变。

## 功能

- 设置入口：**设置 → 鹏的锁屏视频**。
- 锁屏和主屏幕分别开关、分别从相册导入视频。
- 两套视频分别循环播放，分别调节播放器音量（默认静音）。
- 音量控制不修改系统铃声/媒体音量；最终响度仍受系统媒体音量、静音模式与音频路由影响。
- 在后台、熄屏时暂停；不在其他 App 上方覆盖视频。
- 相册选取使用系统 PHPicker，仅复制你选中的视频，不上传视频或联网。

## 安装与使用

1. 从本仓库 **Releases** 下载 `com.penggg.lockvideo_*_iphoneos-arm64.deb`，用 Sileo / Zebra 安装，然后重新启动 SpringBoard。
2. 进入设置，分别为「锁屏」和「桌面」导入视频。首次建议用 5–15 秒的 1080p SDR 短视频，音量设为 0。
3. 导入会转码，长视频或 iCloud 视频需等待下载、导出完成。锁屏和桌面各保留一个文件，重新导入会替换原视频；不会删除相册原件。
4. 开启对应开关后返回主屏幕或锁屏检查。导入过程中不要强制关闭设置。
5. 如没有立即显示，可重启 SpringBoard。若壁纸层与其他插件冲突，先关闭其他动态壁纸/锁屏美化插件。

## 限制及安全说明

- **尚未在目标真机上验证**。锁屏遮罩、景深、壁纸层位置、常亮显示、来电/通知动画和音频切换可能存在兼容问题。
- 为节电，熄屏/常亮低功耗显示不保证播放；不要依赖 AOD 播放视频。
- 受 DRM 保护或无法由系统转码的视频不支持。视频按填充裁切，超长、4K、HDR 视频可能耗电、发热或导入缓慢。
- 视频音频不应强占其他应用；静音开关和系统音量可能使其无声。
- 视频储存在 `/var/mobile/Library/PengLockVideo/`，设置储存在 `/var/mobile/Library/Preferences/com.penggg.lockvideo.plist`。
- 卸载包不主动删除你导入的视频；可先在面板清除。若 SpringBoard 异常，请用 Dopamine 禁用插件/进入安全模式，再卸载 `com.penggg.lockvideo`。
- 仅 Rootless；不要安装到 Rootful、未越狱设备或 iOS 17+。

## 构建

```sh
cd PengVideo
THEOS=/path/to/theos make clean package FINALPACKAGE=1
```

使用 iPhoneOS16.5 SDK、Theos、`arm64 + arm64e` 架构、Rootless `/var/jb` 布局。`.github/workflows/video.yml` 在 macOS 上实际编译，校验两套架构及设置入口后上传 `.deb` 并发布预发行 Release。源码与原放大镜工程相互独立，不替换旧插件。
