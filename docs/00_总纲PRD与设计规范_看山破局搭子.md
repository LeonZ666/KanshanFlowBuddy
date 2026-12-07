# 看山·破局搭子（Kanshan FlowBuddy）— 产品需求与设计规范总纲 PRD

* **文档版本**：v2.0（防同质化差异化升级版 / 本地唯一事实源 SSOT）
* **参赛赛事**：知乎黑客松 S3 · 湾区共创季（赛道二：AI × 陪伴与交互）
* **目标平台**：macOS 14.0+（Universal：Apple Silicon `arm64` + Intel `x86_64`，Swift 6.0 + SwiftUI + AppKit）
* **开发周期**：4 天极速冲刺（2026-12-02 至 2026-12-06；报名截止 `12-04 23:59`，提交窗口 `12-05 10:00 ~ 12-07 10:00`）
* **工程基线**：Day 1 已完成 XcodeGen 骨架、`KanshanVectorAvatar` 矢量兜底、隐私脱敏、知乎单密钥客户端与 9/9 单元测试全绿；Day 2 起由**看山工作台**接力完成 v2.0 核心差异化升级

---

# 1. 产品背景与防同质化破局定位

## 1.1 痛点洞察：为什么现有 AI 桌宠与学习伴侣同质化严重？

赛道二中大量 AI 桌宠与数字伙伴作品存在三大死穴：
1. **换皮陪聊 + AI 讨好症（Sycophancy）**：要么只是 Bongo Cat 敲键盘动画，要么套壳聊天框一味顺着用户安慰、灌鸡汤，解决不了真实卡壳。
2. **打断心流的伪陪伴**：定时弹出“记得喝水/学习打卡”等通知，严重撕裂开发者编码与创作者深度写作心流。
3. **只当搜索引擎用，未激活知乎社区思辨基因**：仅仅把知乎当成资料摘要库，忽略了知乎最不可替代的资产——**高赞实操方案与评论区（`CommentInfoList`）反共识吐槽之间的张力**。

## 1.2 v2.0 核心破局主张

> **不止提供情绪价值，更在用户卡壳没有思路时，拉起一场「15 秒知乎微型圆桌」，用知乎真实思辨给出 5 分钟实际破局价值。**

1. **双形态零打扰陪伴**：
   - 默认提供 `140×164pt` 桌面透明悬浮刘看山（支持 `4pt` 阈值精准区分拖拽与点击）；
   - 右键/菜单栏支持一键切换 **「顶部通用灵动胶囊（`156×34pt`）」**——贴合主屏菜单栏正下方居中悬浮，不依赖 MacBook 硬件刘海，兼容所有外接屏与 Mac。
2. **节奏感知（零按键内容采集）**：通过全局按键时间戳频次、切屏频率与剪贴板变化计数感知 `.idle`（伴读）、`.hustling`（赶工）与 `.stuck`（卡壳）；卡壳时**绝不自动弹窗**，仅亮起柔和知乎蓝微光提示。
3. **15 秒知乎微型圆桌 + 定向追问 + 验证回流闭环**：
   - 用户主动点击桌宠/胶囊或按全局热键 `Option + Space` 后，自动读取并脱敏剪贴板上下文，基于知乎单密钥链路（`zhihu_search` + `zhida-fast-1p5` / `zhida-thinking-1p5`）拉起 3 席位微型圆桌：
     - 🛠️ **一线实操派**（基于高赞回答提炼最快跑通方案 + 原帖直达）
     - 🧨 **评论区泼冷水派**（专挖 `CommentInfoList` 精选吐槽/避坑，治好 AI 讨好症）
     - 🦊 **刘看山 · 破局拍板官**（收束分歧，给出唯一「5 分钟最小破局动作」+ 知性冷幽默补刀）
   - 支持点击任一席位旁的 **「追问他」** 进行定向反驳/抬杠二轮深挖；
   - 5 分钟冲刺结束时进入 **验证回流闭环**：选择 **「✅ 已破局（撒花庆祝 + 今日计数 +1）」** 或 **「❌ 还是卡住了（自动带入失败上下文触发二轮深度排查）」**。

---

# 2. 系统架构与知乎单密钥链路规范

## 2.1 技术栈约束（Zero-Dependency MVP）
* **语言与框架**：Swift 6.0（启用严格并发检查）、SwiftUI、AppKit（`NSPanel`, `NSStatusItem`, `NSEvent`, `NSPasteboard`, `NSWorkspace`）、Carbon `RegisterEventHotKey`（`Option + Space`）、Security（macOS Keychain）。
* **零第三方依赖**：不引入任何 SPM / CocoaPods 外部包，原生 `URLSession` + `JSONDecoder` + `NSCache`，保证 Xcode 27.2 秒级编译与 Universal 双架构打包。
* **工程配置**：通过 `project.yml`（XcodeGen）生成工程；关闭 `App Sandbox`（支持全局事件时间戳监听）；`Info.plist` 设置 `LSUIElement = YES` 隐藏 Dock 图标。

## 2.2 统一工程目录结构（与现有代码基线对齐）

```text
KanshanFlowBuddy/
├── project.yml
├── README.md
├── docs/
│   ├── 00_总纲PRD与设计规范_看山破局搭子.md
│   ├── 01_PRD与核心交互闭环_看山破局搭子.md
│   ├── 02_UIUX与刘看山IP设计规范_看山破局搭子.md
│   ├── 03_技术架构与依赖清单_看山破局搭子.md
│   ├── 04_看山工作台开发指令与4天冲刺计划_看山破局搭子.md
│   └── 开发计划与架构设计_看山破局搭子.md
├── scripts/
│   └── build_release.sh
├── Sources/
│   ├── App/
│   │   ├── KanshanFlowBuddyApp.swift
│   │   ├── AppDelegate.swift
│   │   └── FlowCoordinator.swift
│   ├── Core/
│   │   ├── Models/
│   │   │   ├── BuddyState.swift
│   │   │   ├── BreakthroughCard.swift
│   │   │   └── AppPreferences.swift
│   │   ├── Security/
│   │   │   ├── KeychainHelper.swift
│   │   │   └── PrivacySanitizer.swift
│   │   ├── Monitors/
│   │   │   ├── FlowActivityMonitor.swift
│   │   │   └── HotKeyManager.swift
│   │   └── Services/
│   │       ├── QueryRefiner.swift
│   │       ├── ZhihuSearchService.swift
│   │       ├── ZhihuZhidaService.swift
│   │       └── DemoFallbackService.swift
│   ├── UI/
│   │   ├── Theme/KanshanTheme.swift
│   │   ├── FloatingPet/
│   │   │   ├── PetFloatingWindow.swift
│   │   │   ├── TopCapsuleWindow.swift        # v2.0 新增：顶部通用灵动胶囊窗
│   │   │   ├── PetAvatarView.swift
│   │   │   ├── KanshanVectorAvatar.swift
│   │   │   └── SprintMiniBadgeView.swift
│   │   ├── BreakthroughCard/
│   │   │   ├── BreakthroughPanelController.swift
│   │   │   ├── BreakthroughPanelView.swift
│   │   │   └── SourceLinkChipView.swift
│   │   └── Settings/
│   │       └── QuickConfigView.swift
│   └── Resources/
│       ├── Info.plist
│       ├── DemoFallbackPresets.json
│       └── Assets.xcassets/
└── Tests/KanshanFlowBuddyTests/
```

## 2.3 知乎开放平台单密钥 HTTP 契约

仅需用户在设置页配置 **1 个知乎 `Access Secret`**（存储于 macOS Keychain），所有接口统一携带 `Authorization: Bearer <Access Secret>` 与秒级 `X-Request-Timestamp`：
1. **知乎站内搜索**：`GET https://developer.zhihu.com/api/v1/content/zhihu_search?Query=<encoded>&Count=5`（提取 `Title`、`ContentText`、`Url`、`VoteUpCount` 及 `CommentInfoList` 精选评论，`NSCache` 缓存 30 分钟）。
2. **知乎直答结构化推理**：`POST https://developer.zhihu.com/v1/chat/completions`（仅传官方保证支持的 `model` [`zhida-fast-1p5` / `zhida-thinking-1p5`]、`messages`、`stream: false`）。
3. **免费额度查询**：`GET https://developer.zhihu.com/api/v1/quota?APIIDs=zhihu_search,zhida_openai`（不消耗业务额度，兼作连通性验证）。

---

# 3. 隐私安全与赛事审核红线

1. **零按键内容采集**：`FlowActivityMonitor` 回调中严禁读取 `event.characters`、`event.charactersIgnoringModifiers` 或 `keyCode`，仅记录 `Date()` 时间戳；未获 `AXIsProcessTrusted()` 辅助功能权限时静默降级为「切屏 + 剪贴板变动 + 热键触发」，不弹出系统权限轰炸。
2. **剪贴板最小读取与自动脱敏**：仅在主动触发破局的一瞬间读取前 600 字，经 `PrivacySanitizer` 自动拦截替换 `sk-`、`AIza`、JWT (`eyJ...`)、`Bearer ...`、`ghp_`、`AKIA` 与常见密码赋值，并在面板顶部展示绿色脱敏盾牌条。
3. **诚实降级与开关解耦**：拆分解耦「演示加速模式（8 秒卡壳 / 15 秒冲刺）」与「离线示例模式」；任何未填密钥、网络超时或 `30001` 限流均在面板顶部明示降级原因并提供「去配置」入口，绝不以模拟数据冒充实时结果。
4. **零密钥泄露**：严禁在源码、配置文件、日志或演示视频中出现真实 `Access Secret`。
