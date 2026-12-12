# DroidBox 未来迭代与商业化路线图（未实现规划）

> 本文档汇总了基于当前版本（v1.0.3 / v1.1.0）尚未实现的产品演进、工程重构、体验优化及商业化探索方向，按阶段与优先级梳理，作为后续研发与验证的参考基线。

---

## 一、 功能迭代路线图（Roadmap）

### Phase 1（v1.2）：信任破冰、真机闭环与基础重构
**目标**：消除首次安装门槛，补齐物理真机可视交互，清理核心代码技术债。

- **P0｜Apple Developer 公证签名与自动更新**
  - 在打包与发布流程（`scripts/build_app.sh`、`.github/workflows/release.yml`）中接入 Apple Developer ID 签名与 Notarization，彻底消除 Gatekeeper 拦截（告别 `xattr -cr`）。
  - 基于现有的 `AppUpdateInfo` 模型完善应用内更新提示，或接入 Sparkle 实现静默检查与一键升级。
- **P0｜物理真机低延迟投屏与键鼠反控**
  - 按需隔离托管 `scrcpy`（与 Temurin JDK 一致的按需下载管理方式），真机卡片支持一键投屏、macOS 键鼠反控、剪贴板双向同步及熄屏控制。
- **P1｜Logcat 与性能监控可视化升级**
  - **Logcat**：支持包名/PID 过滤、正则搜索、JSON 日志格式化高亮、Crash/ANR 堆栈折叠与一键导出。
  - **性能监控**：将单次快照升级为实时时序折线图（CPU / 内存 PSS / 帧率 Jank / 网络流量），支持与录屏联动打点。
- **P1｜核心模块解耦与契约测试（技术债）**
  - 将 `DroidBoxStore.swift` 按领域拆分为 `AVDService`、`ADBDeviceService`、`WorkflowEngine`、`LogcatStreamService` 等独立服务。
  - 将 `ADBDebugSheet.swift` 按 Tab 拆分为独立视图组件，并支持将高频面板（日志/投屏/检查器）拆出为独立悬浮窗（Detachable Window）。
  - 在 `DroidBoxTests.swift` 中建立多版本 SDK 与多品牌厂商真机（MIUI/ColorOS/HarmonyOS 等）CLI 输出的快照回归测试集。

---

### Phase 2（v1.3）：深度调试套件与团队协作
**目标**：覆盖 Android Studio 最高频的重度调试场景，打通研发与 QA 的协作闭环。

- **P0｜轻量 UI 布局与无障碍检查器**
  - 新增 `Inspector` 调试标签页：通过 `uiautomator dump` + 实时截图叠加绘制元素边界，点击节点即可查看 `resource-id`、Bounds、Text、Clickable 与 ContentDescription。
- **P0｜自动化流水线（Workflow）扩容**
  - 扩展 `AutomationStepKind`：新增「等待/延时」「执行 Shell」「授予/撤销权限」「模拟点击/输入」「设置虚拟定位」等原子步骤，支持导入导出与命令行/无头模式执行。
- **P1｜`.droidbox` 团队环境包 2.0**
  - 扩展 `DroidBoxBundle`：支持打包「推荐系统镜像 + AVD 硬件配置 + 代理/DNS + 自动化测试流 + 构建产物链接」，实现 QA 提单附带配置包、研发一键 1:1 复现。
  - 增加**导出敏感信息脱敏开关**，自动剥离公司内网代理 IP、自定义 DNS、测试 Token 或内部 Deep Link 域名。
- **P1｜GPS 虚拟定位与抓包伴侣**
  - **虚拟定位**：支持地图选点经纬度、常用坐标收藏及 GPX 轨迹回放。
  - **抓包联动**：自动探测 Charles / Proxyman / mitmproxy 端口，一键建立 `adb reverse` 隧道并提供系统/用户 CA 证书安装向导。
- **P1｜多形态设备专属控制面板**
  - 针对折叠屏（展开/半折/闭合切换）、Wear OS（表冠旋转）、TV/车机（专用遥控器按键）提供差异化调试控制，而非统一展示手机按键。

---

### Phase 3（v1.4 / v2.0）：AI 原生工作流与开放生态
**目标**：成为 AI Coding Agent 与多设备自动化测试的本地基础设施。

- **P0｜本地 MCP Server 与无头 CLI（`droidbox-cli`）**
  - 将 AVD 启停、装包、UI 树提取、截屏、Logcat 读取封装为标准 **Model Context Protocol (MCP)** 服务与独立 CLI，使 Cursor / Antigravity / Claude Code 等 AI Agent 可直接驱动设备完成“编码 → 安装 → 界面验证 → 排障”闭环。
- **P1｜多设备矩阵并发测试视图**
  - 支持同时勾选多台设备（如 Phone + Tablet + Foldable），一键并发安装 APK 并执行同一套 `AutomationWorkflow`，输出横向对比的截图墙与基础性能报告。
- **P1｜AI 辅助崩溃诊断（BYOK / 本地模型）**
  - 在启动失败诊断与 Logcat Crash 捕获处增加 AI 根因分析；支持自然语言直接生成 `AutomationWorkflow` 配置。
- **P2｜外部生态联动与系统集成**
  - 基于 `droidbox://` URL Scheme 推出 Raycast Extension 与 GitHub Actions / Fastlane 模板。
  - 接入 macOS 原生 `AppIntents` 框架，支持通过系统「快捷指令（Shortcuts）」与 Spotlight 编排设备动作。

---

## 二、 专项体验与工程治理（未实现）

1. **首日激活防流失（国内网络与等待体验）**
   - **国内镜像源与下载代理**：支持一键切换国内开源镜像源（SDK / Temurin JDK）、自动继承系统代理及大文件断点续传。
   - **零等待期引导**：在 `OnboardingSheet` 下载系统镜像的等待期，允许最小化进度条并优先引导连接 USB/Wi-Fi 真机或配置场景预设。
2. **跨平台框架（Flutter / React Native）专属快捷预设**
   - 内置 React Native `adb reverse tcp:8081 tcp:8081` 一键开关与状态指示。
   - 内置 Flutter / KMP 环境自检与静默 `sdkmanager --licenses` 授权修复。
3. **磁盘瘦身与资源熔断**
   - 在现有 `StorageBreakdown` 基础上增加**主动清理建议**：识别无 AVD 引用的闲置系统镜像、过期快照与残留缓存，支持一键回收虚拟磁盘空间。
   - 监测多模拟器并发导致的 Mac 内存高压，在菜单栏提供预警与一键休眠后台实例。
4. **故障自愈与诊断反馈闭环**
   - 致命报错由纯 Toast 升级为**可行动的诊断卡片**（如端口 5037 冲突、HVF 权限异常时直接提供“一键清理并重试”）。
   - 控制台抽屉增加「复制脱敏诊断报告」，自动汇总系统信息、芯片架构与脱敏日志并预填 GitHub Issue 模板。
5. **国际化工程化与多通道发布**
   - 从硬编码 `L10n.pick` 迁移至 Xcode String Catalog（`.xcstrings`），便于社区扩展更多语言。
   - 建立 `Stable` 与 `Beta / Nightly` 双更新通道（如 `droidbox` vs `droidbox-beta`）。
6. **传播钩子（增长闭环）**
   - 截屏/录屏支持可选叠加「手机外壳边框 + 设备参数水印（机型/API/分辨率/前台 Activity）」，方便研发与 QA 在工单中直接贴图流转。

---

## 三、 商业化与战略边界规划

### 1. 商业化切入点（避免“基础 GUI 付费墙”陷阱）
个人开发者对基础 ADB/AVD 图形界面的付费意愿极低，商业化应聚焦于高价值场景：
- **B2B 团队协作版（面向 QA / PM / 设计等非研发角色）**：打通 CI/CD 产物分发（GitHub Actions / GitLab / Firebase App Distribution），实现零门槛取包验证，并支持一键将「录屏 + Logcat + UI 树 + `.droidbox` 复现包」推送至 Jira / Linear / 飞书项目。
- **Enterprise 私有化与合规版**：支持内网私有 SDK/镜像 Registry、黄金 AVD 模板分发、无外网请求透明审计，以及支持 Jamf 等 MDM 批量部署的已公证 `.pkg` 安装包。
- **AI Agent 沙盒运行时（DroidBox Sandbox / MCP Pro）**：提供高可靠、秒级快照重置的本地或 Mac Mini 集群设备沙盒，按并发实例或节点授权收费。

### 2. 开源协议隔离与分发策略
- **协议边界**：当前仓库使用宽松的 **Apache License 2.0**。若推进 Open-Core 模式，需尽早做好代码仓库隔离——开源核心引擎保持 Apache-2.0 获取流量与口碑，团队协作、云端同步、企业私有源及高级 AI/矩阵模块置于独立商业仓库。
- **分发与支付**：避开 Mac App Store 强沙盒限制，坚持「Homebrew Cask + 公证 DMG + Sparkle 自动更新」，结合 LemonSqueezy / Paddle / Stripe 实现 License 激活；后续可评估接入 Setapp 触达更广泛的 Mac 付费用户群。

### 3. 产品“减法”清单（Anti-Roadmap）
- **❌ 不做代码编辑器与 Gradle 构建器**：不侵入 IDE 编码与编译心智。
- **❌ 不做重型云真机集群平台**：保持本地 Mac 极致响应体验。
- **❌ 不引入 Electron / WebView 套壳**：坚守原生 SwiftUI 低内存与系统级交互优势。
