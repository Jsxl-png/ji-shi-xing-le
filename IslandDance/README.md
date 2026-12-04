# 鹏的灵动岛跳舞

作者：鹏gg · 包名：`com.penggg.islanddance` · 0.1.0 实验版

## 目标与功能

目标设备：iPhone 14 Pro / iOS 16.3 / Dopamine Rootless。
仅针对灵动岛紧凑音乐活动右侧波形；不是桌面悬浮窗，也不是锁屏或控制中心音乐面板美化。

- 设置 → 鹏的灵动岛跳舞：总开关、显示大小、动画速度。
- 内置跳舞小人，无需先导入素材。
- 通过系统相册选择器导入 GIF 或静态图片，照片不会上传到 GitHub。
- 静态图片只受大小影响，速度对 GIF/内置动画生效。
- 恢复默认素材、设置内预览。

## 安装与测试

1. 下载本项目 Release 的 `com.penggg.islanddance_0.1.0_iphoneos-arm64.deb`，用 Sileo 安装。
2. 注销 SpringBoard，打开设置确认入口和开关。
3. 播放音乐并回到桌面，观察紧凑灵动岛右侧；分别测试 Apple Music 与常用音乐应用。
4. 测试暂停/继续、切换歌曲、锁屏/解锁、亮灭屏和长按展开/收回灵动岛。
5. 导入短小 GIF，分别设置 0.5×、1×、2×，再导入 PNG/JPEG 测试大小。
6. 关闭总开关必须恢复原始系统波形；恢复默认素材应重新出现内置舞者。

## 兼容性与风险

此插件依赖 iOS 私有视图。远端编译和 Debian 包检查通过不等于真机效果已验证，也不能保证所有音乐 App、系统版本和灵动岛活动形态都兼容。为了避免误改系统其它区域，无法确认目标的视图应保持原状。

图片在系统分配的右侧图标区域内显示，尺寸设置不能扩大系统传感器开孔或强制修改灵动岛几何形状。大 GIF 可能被安全限制拒绝，请改用短小、低分辨率的 GIF。

若进入安全模式，请通过 Sileo 禁用或卸载本插件后注销，不要反复强制退出安全模式。提交问题时提供 iOS 版本、播放器、触发步骤以及脱敏后的错误信息，不要公开个人照片、完整设备日志或凭据。

## 构建

```sh
export THEOS=/path/to/theos
cd IslandDance
make clean package FINALPACKAGE=1
python3 verify_deb.py packages/com.penggg.islanddance_0.1.0_iphoneos-arm64.deb
```

GitHub Actions 工作流：`.github/workflows/island-dance.yml`。构建 `arm64 + arm64e` 插件和设置 bundle，校验 Rootless 布局、双架构、Info.plist/设置入口后发布实验版 Release。
