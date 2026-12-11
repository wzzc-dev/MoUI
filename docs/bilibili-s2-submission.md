# Bilibili AI创造公开赛 S2：MoonBit Game Kit + Moon Runner

本页是提交与录制清单，不是平台已审核证明。当前已通过本地测试、wasm 构建、
浏览器 smoke 和 zip 约束验证；**Toy 尚未上传 B站，也尚未在 B站预览页验证**。
上传、预览、发布和视频首发均由 owner 完成。

## 产品与版本说明

- 产品名：**MoonBit Game Kit**
- 作品名：**Moon Runner（月球跑酷）**
- 版本：`0.10.7`，MoonBit Game Kit 首发构建 / B站 S2 演示
- 形态：横屏 16:9、单指可玩、wasm-gc + Canvas2D、无外部运行时依赖
- 更新说明：首版包含固定步长游戏循环、种子关卡、跳跃/冲刺、晶体连击、
  粒子与相机震动、失败/重开循环，以及程序化 attract mode。

AI story 只描述**产品由 AI agents 参与开发**。Toy 内没有 LLM、生成式 AI
API 或假装成 AI 的聊天功能；attract mode 是本地程序化 autopilot，应在视频
或说明中明确称为 procedural demo，不包装成模型推理。

同一个产品后续补丁继续使用同一个作品/合集，不按每次更新新建产品。若 B站
表单要求“作品合集”或同产品归属，选择已有的 MoonBit Game Kit 合集；没有
时只创建一个，并在后续版本说明中沿用。

## 标题与标签建议

标题候选（按信息密度排序）：

1. `MoonBit Game Kit：一人一拇指，在月球跑出连击`
2. `我用 MoonBit 做了个月球跑酷，手机浏览器直接玩`
3. `Moon Runner｜MoonBit Game Kit 的 B站 S2 可玩 Toy`

简介开头建议：

> Moon Runner 是一个用 MoonBit 写的单指月球跑酷 Toy。点击跳跃，再次点击
> 冲刺，收集晶体拉高连击。引擎和 Toy 都由 AI agents 协作完成，浏览器打开
> 即玩，无需下载。

Hashtag 候选（选 3–5 个，实际以活动页支持为准）：

`#B站AI创造公开赛#` `#AI创造公开赛S2#` `#MoonBit#` `#独立游戏#`
`#游戏开发#` `#跑酷游戏#` `#Toy#`

不要堆无关标签；标题、封面和视频首帧应出现同一个产品名。

## 一分钟横屏视频分镜

目标：16:9 横屏，`1920x1080` 或 `1280x720`，60 fps 优先；字幕大、对比高，
手机端能看清分数和操作提示。

| 时间 | 画面 | 文案/旁白 |
|---|---|---|
| 0–5 s | 标题页：Moon Runner、MoonBit Game Kit、S2 Toy 标识；轻推镜或星尘粒子 | “一个拇指，够不够跑完月球？” |
| 5–12 s | 点击开始；展示跳跃、落地、第一组晶体 | “点击跳跃，收集晶体，连击会提高倍率。” |
| 12–22 s | 连续 crystal pickup；HUD 出现 `COMBO +4`/高倍率；接一次 air dash | “第二次点击冲刺，穿过障碍并刷新速度。” |
| 22–32 s | 速度提升、屏幕震动、粒子 trail；保持一次成功连击 | “速度会随时间抬升，越往后越难。” |
| 32–40 s | 故意撞上障碍；碰撞反馈；Game Over 大字和最终分数 | “撞到就结束，但重开只要一次点击。” |
| 40–48 s | 重开并跑出比刚才更高的分数；展示 restart loop | “同一 seed，可重复录制；也可以换 seed 跑新局。” |
| 48–55 s | 3 秒 Toy 实机/链接时刻：手机外框、横屏 canvas、浏览器地址或二维码 | “B站 Toy 直接打开，手机浏览器就能玩。” |
| 55–60 s | 产品名、B站 Toy 链接/二维码、活动 hashtag | “MoonBit Game Kit · Moon Runner，来跑一局。” |

剪辑要点：

- 前 5 秒必须出现标题页和可读产品名，不要用长 Logo 动画。
- 至少保留一次清晰的 `fail → restart`，让观众理解循环。
- 连击镜头要真实发生；不要用后期叠一个不存在的分数。
- Toy/Toy-link 时刻至少 3 秒，最好让观众看到横屏画面在手机尺寸下仍清晰。
- 结尾放 B站 Toy 入口或活动页链接；若链接尚未生成，用“活动页搜索 Moon Runner”
  的明确占位，发布前替换，不要留假 URL。

## “必须录到什么”清单

- [ ] 标题页 + 产品名（约 2–3 秒）
- [ ] 一次完整 run：跳跃、晶体、至少一次 dash
- [ ] 一次失败和一次重开
- [ ] 一次成功连击，HUD 明确显示 combo/倍率
- [ ] 3 秒 Toy/Toy-link 时刻，展示手机浏览器的可玩画面
- [ ] 结尾产品名 + 真实 Toy 入口（发布前填入）

## Toy 上传步骤

1. 在本地仓库运行 `node examples/moon_runner/package-toy.mjs`。
2. 使用生成的 `artifacts/moon-runner-toy.zip`，不要上传整个仓库、
   `toy_source/` 源码目录或 `_build/`。
3. 登录 B站，进入 AI创造公开赛 S2 活动页，选择 Toy/小游戏创作或上传入口。
4. 产品名填 `MoonBit Game Kit`，作品名填 `Moon Runner`，按活动页要求选择
   游戏/互动作品分类、横屏和移动端适配。
5. 上传 zip，确认预览页从 `index.html` 启动；测试点击跳跃、二次点击冲刺、
   长按冲刺、暂停和重开。
6. 在手机尺寸预览一次；确认 16:9 canvas 不被裁切，文字和分数可读。
7. 保存预览 URL，填入视频结尾和简介。未拿到 URL 前不要写“已上传”。
8. 发布后把 Toy URL、上传时间、包 SHA-256 和预览截图留在提交记录中。

上传页字段可能随活动版本变化；以 B站当前上传页为准。若平台对 favicon/SVG
有额外限制，可移除 `favicon.svg` 和 HTML 的 icon link；游戏本体不依赖它。

本地已通过的包约束：

- zip 根目录有 `index.html`，五文件均为相对路径；
- 无 `.map`、`.git`、`node_modules`、iframe 或外部运行时 URL；
- `index.html` 1250 B，解包 74026 B，zip 28257 B；
- `app.wasm` 约 61 KB；
- 浏览器 smoke：桌面 `1280x720` 与手机 `390x844` 均 running，无 console error。

## 独家与发布检查

- [ ] 视频**首次公开发布在 B站**，发布时间早于其他平台任何公开副本。
- [ ] YouTube、抖音、小红书、X、itch.io 等若出现同片，按活动规则在获奖后
      删除或下架；不要把“其他平台也发了”当作交叉宣传。
- [ ] 源码可以继续保持开源；源码公开不等同于视频在其他平台首发。
- [ ] 所有画面、字体、音乐、音效和素材有明确来源。当前 Toy 不加音频，
      运行时也不下载第三方素材。
- [ ] 不在 Toy 内伪造 LLM/模型功能；attract mode 标注为程序化演示。
- [ ] 只在 B站活动页上传最终 zip；保留 package 报告和 SHA-256 以便复核同一
      构建。
- [ ] 发布前再次检查：标题、封面、Toy 入口、二维码、hashtag 指向同一产品。

## 证据边界

- `moon test`、`moon check` 和 `package-toy.mjs` 通过表示**本地代码与包约束
  已通过**。
- Playwright 本地 smoke 表示**页面在本次 Chromium 中能启动并渲染**，不代表
  B站活动页的 iframe、审核、转码、CDN 或 Toy 预览已通过。
- “Toy upload verified”只能由 owner 在 B站后台上传并打开预览页后勾选。
- 视频首发、独家状态和获奖后的其他平台下架，也只能由 owner 在发布当天确认。
