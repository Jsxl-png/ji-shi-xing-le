# switch026：23 款注册与最终合并契约

注册保持 baseline-source23 的 23 项顺序、ID 不变。第 3/4/5 款新六眼（0353）与首套双态 scan/fold/pulse，64×31pt、27pt 拇指、OFF x=2 / ON x=35；第 17 款恢复 0.2.5 完整光环白芯观感，只保留三条错峰入场：delay=(.08+i*.05)×有界 speed，入场 overshoot=(delay+.065)×speed，settle=(delay+.105)×speed，opacity1=(delay+.015)×speed；无退出淡出、无限循环、静置或重入补播。内置 wholethumb 双向/RTL 各一次 300ms、物理方向 1.2pt 微回弹，自定义成功解码 thumb 保留普通250ms；track COPY 本次实际 basic/keyframe move，不另估时钟，完成覆盖 MAX(thumb.duration,lastentrysettle)。presentation 缺失／未提交反转须解析旧动画 held 首值，并让实际 thumb 与跟随 COPY 使用同一起点，不取已写成旧终点的 model；第 19 款简约蓝熊侧睡 OFF / 醒来 ON，51×31pt，OFF 两短线 breath / ON 沿边 sweep；第 20～22 款 simple、第 23 款 ring C1 保持。以上待最终运行时合并与 final-source-bound，不以本元数据副本假称已实现。

## 第 18 款单项契约（18 是序号，不是总数量）

- 版本：0.2.6 / build 9（仅独立源码副本）
- ID：`v_voidvortex`
- 显示名：`虚空旋涡·雷`
- 几何：标准 51×31pt 轨道、27×27pt 拇指；不改变 hitbox。
- 视觉：暗黑紫渐变胶囊、紫色 neon arc/outline、红色中心 glow、黑色四弧旋涡 thumb、ON/OFF 相反方向紫色 zigzag trailing energy。
- 实现：header-only `PSVideoThemes.h` 确定性 CoreGraphics/UIBezierPath；无视频、帧、私密素材或 I/O。
- motion kind：`video.voidvortex`。新增 key：`ps.track.video.voidvortex.arc`, `.outline`, `.energy`, `.core`。
- 门禁：复用 `PSRenderer` 既有 run/stop/continuous/speed/Reduce Motion/active/enabled/visibility 门禁。
- 视频仅作设计参考未上传。
