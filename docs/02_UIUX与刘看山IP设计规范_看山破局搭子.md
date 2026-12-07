# 02_UIUX 与刘看山 IP 设计规范 —《看山·破局搭子（Kanshan FlowBuddy）》

* **文档版本**：v2.0（双形态界面 + 三席位知乎微型圆桌视觉规范）

---

# 1. 设计理念与视觉基调

* **核心气质**：原生、克制、有锋芒的呼吸感。深度契合 macOS Sonoma / Sequoia / macOS 27 原生美学，采用系统级半透明毛玻璃（`.regularMaterial`）与细腻内描边，拒绝网页套壳感、高饱和霓虹渐变与情绪废话。
* **圆桌信息层级**：面板宽度提升至 `380pt`，但每个圆桌席位严格控制在 **1~2 句话（≤55 字）**，确保用户在 15 秒内扫清“正方怎么走 + 反方防什么坑 + 此刻干哪一步”。

---

# 2. 窗口空间与双形态布局规范

## 2.1 形态一：自由悬浮桌宠窗（`PetFloatingWindow`）
* **窗口画布**：`140pt × 164pt`（顶部预留 `24pt` 承载冲刺倒计时胶囊，底部 `140pt × 140pt` 为角色画布，有效视觉区域 `104pt × 104pt`，四周留安全边距防光晕裁切）。
* **默认停靠位置**：主屏幕右下角（距右边缘 `32pt`、距 Dock 上方 `32pt`），支持拖拽后自动持久化原点坐标。
* **卡壳呼吸提示灯（仅 `.stuck` 态显示）**：位于角色右上肩（相对画布 `x: 106pt, y: 30pt`），内圆 `11pt` 渐变点 + 外圈 `22pt` 柔和脉冲扩散（周期 `2.2s` 缓入缓出）。

## 2.2 形态二：顶部通用灵动胶囊（`TopCapsuleWindow`，v2.0 新增）
* **设计原则**：**不依赖 MacBook 物理刘海**，定位在主屏幕 `visibleFrame` 顶部正中央（贴近菜单栏下方 `4pt`），外接显示器与所有 Mac 机型体验完全一致。
* **常规尺寸**：`156pt × 34pt` 全圆角 `Capsule()`，`.regularMaterial` 背景 + `0.75pt` 内描边 + 轻投影。
  * 左侧：`24pt × 24pt` 迷你刘看山头像（赶工态微幅跳动）。
  * 右侧：伴读态为静默圆点；赶工态为 4 根极简声波式打字节律律动条；冲刺态为绿色等宽倒计时 `04:59` + 完成小勾按钮。
* **卡壳态微展宽**：平滑弹簧动画展宽至 `210pt × 36pt`，左侧头像旁亮起知乎蓝微光点，显示 `卡住了？⌥Space 开圆桌`。

## 2.3 微型圆桌面板（`BreakthroughPanelController` & `BreakthroughPanelView`）
* **面板尺寸**：固定宽度 `380pt`，高度随状态自适应（约 `300pt ~ 560pt`，随加载态、三席位圆桌、展开单行追问框自动重新计算 `fittingSize` 并平滑更新 window frame）。
* **圆角与材质**：连续曲率圆角 `18pt`（`.continuous`），外层 `.regularMaterial`，叠加 `Color.white.opacity(0.22)` 细描边与双层柔和阴影（`.black.opacity(0.18), radius: 22, y: 10`）。
* **定位与避让规则**：
  * **自由桌宠形态**：优先在桌宠正上方 `12pt` 居中弹出；若上方空间不足，自动切换至桌宠左侧或右侧 `12pt`；
  * **顶部胶囊形态**：直接从顶部胶囊正下方 `10pt` 居中平滑向下弹出；
  * 所有位置均强制钳制在当前屏幕 `visibleFrame` 内边距 `12pt` 安全区内。
* **内部间距**：外边距 `16pt`、模块间距 `10pt`、子卡片内边距 `12pt`、子卡片圆角 `12pt`。

## 2.4 冲刺倒计时与验证回流气泡
* **悬浮倒计时胶囊（`SprintMiniBadgeView`）**：`102pt × 28pt` 全圆角胶囊，左侧 `6pt` 行动绿脉冲圆点 + 中间等宽倒计时（`.monospacedDigit()`）+ 右侧完成小勾。
* **验证回流二选一气泡**：冲刺归零或点击小勾时在桌宠/胶囊旁显示紧凑确认条：**「✅ 已破局」**（行动绿）与 **「❌ 还是卡住了」**（暖琥珀）。

---

# 3. 色彩与排版系统（Light / Dark 自适应）

## 3.1 语义色彩规范（`KanshanTheme`）
* **一线实操派 / 知乎主色（Zhihu Blue）**：Light `#1772F6` / Dark `#3B82F6`（用于实操派卡片高亮、原帖溯源链接、卡壳呼吸灯主色）。
* **评论区泼冷水派 / 警示暖色（Amber / Coral）**：`#F59E0B` 搭配柔和琥珀浅底（`opacity(0.07)`），与实操派蓝底形成清晰冷暖对比，让“正反思辨”一眼可读。
* **刘看山拍板 / 行动破局色（Action Emerald）**：Light `#059669` / Dark `#10B981`（用于 5 分钟行动卡片、主行动按钮、隐私脱敏盾牌、今日破局徽章与庆祝动效）。
* **普通子卡片底色与边框**：`Color.primary.opacity(0.04)` 叠加 `0.6pt` `Color.primary.opacity(0.10)` 边框。

## 3.2 字体层级规范
* **字体族**：中文优先系统 `PingFang SC`，数字与计时强制 `.monospacedDigit()` 防止跳动。
* **字号层级**：
  * 顶部面板标题：`12pt Semibold`（`.secondary`）
  * 一句话卡点摘要：`13.5pt Semibold`（`.primary`）
  * 席位角标（一线实操派 / 评论区泼冷水派 / 5 分钟动作）：`11pt Bold`
  * 圆桌观点正文：`13pt Regular`，行间距 `3.5pt`
  * 原帖溯源标签：`11.5pt Medium`，单行截断（`.lineLimit(1)`）
  * 看山补刀：`12pt Regular`（`.secondary`），左侧 `2.5pt` 知乎蓝竖线引用装饰条

---

# 4. 刘看山 IP 素材接入与矢量兜底规范

## 4.1 官方素材路径（`Assets.xcassets/KanshanStates/`）
启用 `provides-namespace: true`，从官方《看山三视图.zip》与《刘看山动态.zip》裁切透明底 PNG（推荐 `@2x` `280×280 px`）放入对应 `.imageset`：
* `kanshan_idle_01` / `kanshan_idle_02`（伴读/眨眼，每 4 秒交替）
* `kanshan_hustle_01` / `kanshan_hustle_02`（左右爪高速敲击，随键盘脉冲交替）
* `kanshan_stuck_01`（歪头探脑/举放大镜）
* `kanshan_sprint_01`（戴运动头带监工）
* `kanshan_celebrate_01`（开心举手庆祝）

同时补齐 `Assets.xcassets/AppIcon.appiconset` 全尺寸图标（16/32/128/256/512 `@1x/@2x`）。

## 4.2 零素材可运行矢量兜底（`KanshanVectorAvatar`）
`PetAvatarView` 运行时优先检查 `NSImage(named: "KanshanStates/\(frameName)")`，未导入官方切图时无缝渲染纯 SwiftUI 绘制的北极狐刘看山：
* 包含标志性尖耳朵、粉色内耳、知乎蓝围巾与垂尾、动态眨眼；
* `.hustling` 态左右小爪随击键脉冲交替拍击桌面；
* `.stuck` 态歪头 `12°` 并在眼旁绘出浮动放大镜；
* `.sprint` 态头戴绿色 `GO` 运动头带；
* `isCelebrating` 态触发 `.spring` 弹性跳跃、举起双爪、弯弯笑眼与彩色撒花微粒。
