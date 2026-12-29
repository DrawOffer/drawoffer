# DrawOffer macOS 客户端

SwiftPM 工程，Swift 6，macOS 14+。

| 目标 | 放什么 |
| --- | --- |
| `DrawOfferCore` | 不依赖界面的一切：接口、登录态、导航规则、各模块的计算与文案。能单测的都放这里 |
| `DrawOfferRender` | 简历纸面（WKWebView 加载离线 `paper.html` / `editor.html`） |
| `DrawOfferApp` | SwiftUI：`Shell/` 窗口与侧栏、`DesignSystem/` 令牌与公共控件、`Features/<模块>/` 各页面 |

## 接口

```
视图 / 页面 model ── send(Endpoint) ──▶ APIClient ──▶ SessionCoordinator ──▶ DesktopTransport
                                                     登录续期、读缓存        拼请求、解析响应
```

- **路由表是生成的**：`API/DesktopRoutes.generated.swift` 由 `scripts/desktop-routes.py` 从后端源码的 `client_access(desktop=True)` 抄出，不在表里的接口在本机就拒绝。不手写白名单。
- **加接口**：在 `API/Endpoints/<模块>API.swift` 加一个返回 `Endpoint<模型>` 的静态方法，模型字段用驼峰（`snake_case` 自动转换），后端枚举用 `OpenEnum`（新取值落到 `unknown`）。在 `EndpointTests` 里加一行 `check(...)`，路径或查询参数后端不认识时测试会失败。
- 调用：`try await session.api.send(JobPoolAPI.summary())`。旧页面里的 `careerRequest(path:…)` 继续可用，改到那一页时换掉。
- 只有上传、下载、流式、登录这类不是普通 JSON 的能力才加到 `APIClient` 协议里。
- **视图不判断 401**：续期失败由 `SessionCoordinator` 通知 `SessionStore` 统一退出登录。

## 导航

`WorkspaceRouter`（`DrawOfferCore/Navigation`）管当前栏目、整窗页面、额度弹窗和带去目标页的意图。跳转只写 `router.jump(.application(id))`；换账号清空等规则都在里面，有单测。没登录时整窗只有登录页 `SignInView`，登录后才出现侧栏和各页；`WorkspaceView` 外壳一直挂着，退出时的清理（草稿、上传、实时事件）都在它上面。

## 页面

- 每页一个 `@MainActor @Observable` 的 model 放加载、筛选、提交等状态，视图只留焦点、悬停、弹窗开关这类纯界面状态。`HomeImproveModel`、`LibraryModel`、`ResumeGuideFlow` 是现成的例子；大页面（`JobsBoardView`、`AssistantChatView`）还没拆，按 Web 重做到哪页就拆哪页（首页已拆：`HomeMemoryView` 只分流，三屏是 `DayHome`、`NewUserHome`、`FirstStepsHome`，人物、小绘、方块和图谱的画法在 `Features/Home/Scene/`，文案和取舍在 `DrawOfferCore/Home/HomeBoard.swift`）。
- 纯计算（排序、投影、文案）放 `DrawOfferCore` 并写测试。

## 性能约定

主线程只画界面。下面几条都是实测踩过的坑，写新页面时照着做：

- **时间**：解析用 `ISOTime`，格式化用 `Beijing.text`。不在 `body`、排序或循环里新建 `DateFormatter`。
- **`body` 里不重复算**：筛选、排序、聚合的结果在 `body` 开头取一次往下传，或像 `LibraryModel` 那样存成属性、输入变化时才重算；按文字算出来的结果用 `Memo`。
- **悬停**用 `HoverRegion`，不把“哪一行被悬停”存成整页的 `@State`。
- **页面宽度**：页面放进 `V3Page`，左右留白只由 `V3Page.gutter` 决定（内容区宽的 4%，最小 24、最大 80，正文到 1400 封顶，与 Web `v3.css` 一致），左右分栏用 `V3Page.split`。页面里不再另写最大宽度，阅读窄栏（账号设置、求职画像、对话）除外。
- **页头**：侧栏里的一级页面都用 `V3PageHead`：只有标题，行高 36、距顶 52，右侧的按钮、统计（`V3HeadStats`）、切换在同一行里垂直居中；标题上面不放小标签，下面不放说明。标签工具栏距页头 14、高 44，卡片网格距页头 24（`V3PageMetrics`）。
- **空状态和加载失败**：只用 `DesignSystem/EmptyState.swift` 里的四种：整页 `SceneEmpty`、页面里的一块 `SpotEmpty`、没加载出来 `V3LoadFailed`、弹窗和小面板里的一行字 `LineEmpty`。文案照 Web，整页为空时页头不再放同一个按钮。不放在 `V3Page` 里的页面，要在内容区外层加 `.contentCanvas(height:)`，空状态靠它定上下位置。
- **纸面卡片**：「我的简历」和「简历模板」共用 `PaperGrid` 与 `paperCard`，卡片大小、圆角、投影和文字行高只在 `PaperGrid.swift` 改。
- **顶行起点**：左边的按钮从 `TitleRow.start` 开始排，不写死 88；全屏没有红绿灯，它会变成 12。
- **顶行**（窗口最上面 52）双击空白处会放大 / 还原窗口（`TitleRowDoubleClick`）。放在这一行里的 SwiftUI 按钮要加 `.titleRowControl()`，不然连点按钮窗口也会跟着放大。
- **变得很频繁的状态**（输入框文字、流式回复、滚动位置）放进 `@Observable` 对象，用 `RedrawRegion` 圈住读它的那一小块。
- **长列表**用 `LazyVStack`（几十行以内、单行又带菜单或拖拽的用 `VStack`，边滚边新建反而更慢），`ForEach` 的标识用后端 `id`，不用 `\.self` 对整条数据求哈希。
- **上百行、每行又很重的滚动内容**（对话消息）用 `OffscreenRow`：看不见的行换成等高空白，总高度不变；行里有自己状态的把 `enabled` 关掉。平时看不见的悬停按钮用 `if` 不建，不用 `opacity(0)` 藏着。
- **随包图片**用 `BundledImage`，**公司图标**用 `CompanyLogo`，都只解码一次。
- **只看不点的纸面**（卡片缩略图）用 `PaperThumbnail`，全 App 共用一个网页进程；要滚动、选中、高亮时才用 `ResumePaperView`。
- 量性能用发布版（`scripts/bundle.sh release`）；默认的调试包没有编译优化，明显更慢。

## 构建与检查

```bash
swift build                              # 或 scripts/bundle.sh 打包（先构建渲染器）
swift test
../../scripts/desktop-routes.py --check  # 路由表是否最新、代码里的路径后端是否都有
```
