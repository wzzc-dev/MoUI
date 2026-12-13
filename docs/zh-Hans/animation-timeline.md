# 动画时间线

状态：`canonical`。类型位于 `moui/core/animation_timeline.mbt`。时间线是渲染器中立的
运动协议数据：runtime 采样，渲染器只看到最终样式或绘制值。

## 范围

时间线 API 是增量能力。现有 `Easing`、`TransitionSpec`、`SpringSpec`、pressable
transition 和 overlay fade 保持原语义。播放器由调用方持有：在 app/framework state
中创建 `TimelinePlayer`，从 `FrameTick` 推进，结束后移除。没有全局可变注册表。

## 关键帧与轨道

`Keyframe[T]` 包含 `[0, 1]` 内的 `offset`、类型化 `value`，以及结束于该关键帧的段
使用的 `EasingCurve`。

- offset 构造时夹紧，NaN 变为 `0`；关键帧按 offset 排序，相同 offset 最后一个生效。
- 首尾之外保持端点值，不外推；首个关键帧的 easing 不使用，目标关键帧的 easing 决定段形状。
- 三条轨道复用现有采样器：`ScalarTrack`（`animated_value`）、`PointTrack`
  （`animated_point`）、`ColorTrack`（`animated_color`）。
- 每条轨道有调用方选择的字符串 `key`，`TrackSample` 和 `TimelineSample` 按键读取值。

## 缓动

`EasingCurve` 覆盖四种旧 easing，并新增 CSS 风格
`cubic_bezier(x1~, y1~, x2~, y2~)`（X 夹到 `[0, 1]` 保证单调，Y 可越界）和
ease-out-back `back(overshoot~ = 1.70158)`（overshoot 夹到 `[0, 5]`）。两条曲线在
progress `0`/`1` 时固定在 `0`/`1`；可能 overshoot，使用方需夹紧 opacity、alpha 等
有界属性。`Easing::to_curve` 适配旧枚举，不修改 variant。

## 组合

| 组合 | 总时长 | 采样 |
|---|---|---|
| `sequence` | 子时长之和 | 首尾相接，完成的子节点保持最终值 |
| `parallel` | 最长子时长 | 所有子节点使用同一 elapsed 采样 |
| `stagger` | `max(i * stagger_ms + child_i.duration)` | 子节点 `i` 在 `i * stagger_ms` 开始，未开始的子节点不贡献轨道 |

采样按 track key 合并：冲突时后开始的活跃子节点获胜，结束时最后一个子节点的最终值
获胜。零或负 duration 夹到 `0` 并立即采样最终值。

## 播放控制

状态为 `Idle`、`Playing`、`Paused`、`Completed`、`Cancelled`。

- `play()` 开始或恢复；在 `Completed`/`Cancelled` 后调用从 `0` 重启。
- `pause()` 仅播放时生效，`resume()` 仅暂停时生效。
- `cancel()` 冻结 `elapsed_ms` 并释放帧所有权，不回退、不重置值。
- `seek(progress~)` 夹到 `[0, 1]`：`1` 完成，较小值使播放器暂停。
- `advance(frame~)` 仅播放时推进，忽略负 delta，在 duration 处夹紧。
- `is_active()` 仅播放时为 true；任意状态都可读取 `progress()`/`sample()`。

`Timeline::sample(progress)` 是纯采样入口；`sample_elapsed` 和 `progress_at` 负责
时间到 progress 的转换。`reduced_motion=true` 时立即解析为 progress `1` 和最终值。

## 帧预算

runtime 暴露调用方持有的 `set_timeline_driver` hook，`TimelineTick` 三态是边界：

- `Idle`：未推进，不标记 damage，不请求下一帧；暂停、取消、完成、未启动都在此。
- `Active`：仍需帧，标记 root dirty 并保持 redraw latch。
- `Completed`：需要一次终止绘制，但绘制前释放 latch，不调度后续帧。

driver 每个 `FrameTick` 运行一次；活跃时间线保持 `needs_presentation()`，结束后
scheduler 回到 idle。`clear_timeline_driver()` 立即释放 latch；改变可见采样的显式
state 变更仍需主动请求一次 redraw。

## 边界与剩余工作

runtime 没有 track 到元素的映射，因此 `Active` 使用全 root damage，而不是逐属性
damage rect。大树的绘制量会高于专用属性动画器。逐元素绑定和 compositor layer
交接仍是后续工作；本切片不引入渲染器侧动画或全局注册表。
