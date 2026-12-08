# 0.2.6 第20款：星月拖尾·蓝

- ID `v_suntrailbear`，独立于旧 `v_sunmoon`；原第20款按用户删除齿片款后的顺序成为第19款，后续三款简约主题排20–22。
- 原创 UIKit/CoreGraphics：51×31pt 蓝色拟态胶囊，27×27pt 熊舷窗 thumb；固定 2×，不改原生 hitbox。
- 主色 `#4F6FA8` 附近；柔和内阴影、高光、六枚星点。OFF 只在右侧画月牙；ON 只在左侧画太阳、八根短光芒、三条向左外拖短尾。
- 静态完整绘制与运行时共享所有前景路径。运行时先换纯材质底图，停止/clear 立即恢复完整缓存图像，避免双重太阳/月亮或拖尾。
- motion kind `video.suntrailblue`。新增 key 前缀 `ps.track.video.suntrail.`，后缀为 `starDrift`、`starTwinkle`、`trailTravel`、`trailFade`、`sheen`。
- 每状态最多 ON 8 / OFF 4 个 CAShapeLayer，ON 11 / OFF 5 条动画，均 clip 于 51×31 胶囊。无 timer/display link/新增 I/O。
- continuous/speed/Reduce Motion/active/enabled/离窗/stop/clear 复用既有 PSRenderer 门禁；用户自定义资源优先级保持原样。
- `verify_features026_theme20.py` 为独立 stdlib 源码/数学测试；不改历史 `verify_features023.py` 的17款契约。
- 当前已合并主工作树；齿片主题没有注册，不再等待其实现。当前19款严格检查使用 `python3 verify_features026_theme20.py --require19`；加入简约三款后的22款整合必须另行核验，不能冒用这次19款结果。
- 0.2.6 / build 9 元数据已存在，本功能无需修改版本或安全接口。未编译、未上机、未打包、未seal/CI/上传/发布；源码测试不能证明 UIKit 视觉或设备兼容性。
