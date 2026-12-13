# 动画时间线

状态：`canonical`。增量时间线 API 位于 `moui/core/animation_timeline.mbt`，
属于渲染器中立的运动协议数据。播放器由调用方持有，从 `FrameTick` 推进；
没有全局注册表，现有 `Easing`、`TransitionSpec`、`SpringSpec` 与过渡语义不变。

## 关键帧与轨道

`Keyframe[T]` 含 `[0, 1]` 内的 offset、类型化 value 和段末 easing。offset
构造时夹紧并稳定排序，相同 offset 最后一个生效，首尾之外保持端点值。
`ScalarTrack`、`PointTrack`、`ColorTrack` 分别复用 `animated_value`、
`animated_point`、`animated_color`；每条轨道有调用方选择的 key，
`TimelineSample` 按键读取。

## 缓动与组合

`EasingCurve` 覆盖四种旧 easing，并新增 `cubic_bezier`（X 夹到 `[0, 1]`）
和 `back(overshoot~)`（夹到 `[0, 5]`）；`Easing::to_curve` 适配旧枚举。
`sequence` 首尾相接、`parallel` 共用 elapsed、`stagger` 从
`i * stagger_ms` 开始。采样按 key 合并，后开始的活跃子节点获胜；
零或负 duration 立即采样最终值。overshoot 属性由使用方夹紧。

## 播放与帧预算

`TimelinePlayer` 状态为 `Idle`/`Playing`/`Paused`/`Completed`/`Cancelled`。
`play` 开始或重启，`pause`/`resume` 仅在对应状态生效，`cancel` 冻结当前
采样并释放帧所有权，`seek` 夹到 `[0, 1]`，`advance` 忽略负 delta。
`set_timeline_driver` 每个 `FrameTick` 返回 `TimelineTick`：`Idle` 不请求帧，
`Active` 标记 root dirty 并保持 redraw latch，`Completed` 只绘制一次并释放
latch；`clear_timeline_driver` 立即释放。

`reduced_motion=true` 立即解析到 progress 1 和最终值。runtime 不拥有
track 到元素的映射，因此 `Active` 使用全 root damage；逐元素绑定和
compositor 交接仍是后续工作。
