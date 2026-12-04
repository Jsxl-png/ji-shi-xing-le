# 放大镜 · 鹏gg

面向 iPhone 14 Pro / iOS 16.3 / Dopamine Rootless 的**实验性**悬浮放大镜插件。

## 当前状态（请先读）

这是测试源码，不是已真机验证的成品。构建结果请查看 Actions；只有绿色完成后才会生成实际 `.deb`，Release 自动发布测试包。编译通过不代表跨 App 取景在 iOS 16.3 可用。

取景优先动态解析私有 `UIGetScreenImage`，缺失时尝试 `CARenderServerRenderDisplay` + IOSurface 合成器后端。两个接口均为未公开接口，可能在 iOS 16 不存在、返回黑帧或不可用。接口缺失时显示“当前系统不支持取景”，不会以主屏幕视图冒充跨 App 截图。截图会短暂隐藏浮窗以避免递归，可能有闪烁；受保护的视频和安全内容不保证可捕获，锁屏主动停止。尚未处理横屏坐标映射。不建议用于敏感操作。

## 使用

安装 Rootless deb 后重新启动 SpringBoard。进入 **设置 → 放大镜**，默认关闭，开启后出现圆形窗口。拖动圆形移动，读取圆心对应的屏幕区域。长按窗口可临时隐藏，关闭再开启设置开关即可恢复。可调倍率、直径、刷新频率。

锁屏时不取景。所有图片仅在内存处理，不保存、不联网。设置关闭立即销毁浮窗与计时器。

## 构建及下载

公开仓库 push 自动触发 `.github/workflows/build.yml`：macOS + Theos + 官方 Theos SDK，编译 arm64 / arm64e、Rootless 打包并上传 Actions artifact 和预发布 Release。

本地：`THEOS=/path/to/theos make clean package FINALPACKAGE=1`。

## 安装及卸载

用 Sileo / Zebra 打开 `.deb`，安装后重启 SpringBoard。若异常先在设置关闭；可在安全模式卸载 `com.penggg.magnifier`。仅适用 Rootless，不要装到未越狱系统或 Rootful 环境。

作者：**鹏gg**。当前版本 0.1.0；未承诺 iOS 16.3 真机兼容。
