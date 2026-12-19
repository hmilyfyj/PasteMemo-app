# App Capability Registry

> 登记 `Sources/` 中已验证可复用的公共封装；新增 UI/Engine 能力前先查此表避免重复造轮子。

### ShelfAppColorCache

- 领域：QuickPanel / Shelf 外观与性能
- 状态：已可用
- 外部依赖：无（纯 CoreGraphics + Swift Concurrency）
- 项目封装：`Sources/Engine/ShelfAppColorCache.swift`
- 配置/env：无
- 已覆盖能力：按 `sourceAppBundleID` 缓存并合并并发采色请求；后台 `Task.detached` 提取来源 App 图标主色并预计算 WCAG AA（≥ 4.5:1）对比度文字色；未命中零阻塞返回类型回退色
- 已知限制：无 `bundleID` 的条目统一走低饱和类型回退色，不做磁盘持久化
- 复用入口：`ShelfCardView`、`ShelfStripView`
- 首次引入任务：`ISSUE-1939`（PR `#35`，`main@4ce4a42c`）
- 最近复盘：2026-12-19（`ISSUE-2021`）
- 验证命令：`swift test --filter ShelfAppColorCacheTests`、`make check`
