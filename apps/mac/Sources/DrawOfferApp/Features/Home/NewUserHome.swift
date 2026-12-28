import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// 新用户首页（Web `home/NewUserHome.tsx`，Figma 02A1）：左边欢迎和两个入口，右边小人推着一张空白简历，点它或把文件拖上来就开始导入。
/// 正在读：纸上铺开用户自己的简历原件，小绘逐行读、把读到的技术搬到左下角（`HomeReadingPlan`）；读完直接打开编辑器。
/// 这一屏里小绘只提示怎么开始，不能点。
struct NewUserHome: View {
    let reload: () -> Void
    let editResume: (String) -> Void

    @Environment(SessionStore.self) private var session
    @Environment(\.sketchScale) private var k
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var intake = ResumeIntake()
    @State private var hovered = false
    @State private var dragging = false
    @State private var creating = false
    @State private var cost = FeatureCostLabel.label(nil)
    @State private var notice: MockNotice?
    /// 进场只放一次
    @State private var entered = false
    @State private var clock = HomeReadingClock()
    @State private var sheet: HomeResumeSheet?
    @State private var plan = HomeReadingPlan(nil)
    @State private var unreadable = false

    private var file: URL? { unreadable ? nil : intake.file }

    var body: some View {
        SketchCanvas {
            if intake.active { reading } else if entered { idle(.infinity) } else { SketchTimeline(2700, key: "enter", content: idle) }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { dragging }, set: { dragging = $0 && !intake.active && !creating })) { providers in
            guard !intake.active, !creating, let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in dragging = false; upload(url) }
            }
            return true
        }
        .overlay { MockNoticeToast(notice: $notice) }
        .task {
            await intake.refresh(session.api)
            let prices = try? await session.api.careerRequest(path: "/api/billing/feature-prices", method: "GET", query: [:], body: nil)
            cost = FeatureCostLabel.label(prices?["items"]?.items.first { $0.text("featureCode") == "resume_import" })
        }
        .task(id: intake.taskID) { await intake.watch(session.api) }
        .task(id: intake.file) { await open() }
        .onChange(of: intake.active) { _, active in if active { entered = true; clock.reset() } }
        .onChange(of: intake.parsed) { _, parsed in
            guard parsed else { return }
            if let id = intake.resultID { editResume(id) } else { reload() }
        }
        .onChange(of: intake.problem) { _, text in if let text { notice = MockNotice(title: "没有导入简历", message: text); intake.problem = nil } }
        .centeredSheet(isPresented: Binding(get: { intake.fallback != nil }, set: { if !$0 { intake.fallback = nil } })) {
            ResumeImportSheet(initialFile: intake.fallback?.url, close: { intake.fallback = nil }, accepted: { _ in
                intake.fallback = nil
                Task { await intake.refresh(session.api) }
            })
        }
    }

    // MARK: 还没开始

    private func idle(_ time: Double) -> some View {
        SketchCanvas {
            HomeIntro(eyebrow: "欢迎来到职绘", title: "从第一份简历开始", word: "简历", lines: ["职绘会记住你写过的经历、练过的题、面过的每一场，", "之后改简历、练面试、复盘，都接着这些往下帮你。"])
            HStack(spacing: 12 * k) {
                Button("导入简历", action: pick).buttonStyle(SketchButton(height: .xl))
                Button("新建一份", action: create).buttonStyle(SketchButton(dark: false, height: .xl)).disabled(creating)
            }.sketchTop(56, 248)
            HomePaperScene(time: time) {
                blank.opacity(dragging ? 0.3 : 1).animation(still ? nil : .easeOut(duration: 0.2), value: dragging)
                if dragging { Text("松手，开始读这份简历").font(V3.sans(SketchType.size(18, k), weight: .medium)).foregroundStyle(V3.txt).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            HomeHit(box: HomeFigures.paper, action: pick).disabled(creating).onHover { hovered = $0 }.accessibilityLabel("放进你的简历").sketchTop(HomeFigures.paper.minX, HomeFigures.paper.minY)
            HomeXiaohui(perch: .paper, speech: HomeSpeech(hovered ? ["支持 PDF、Word、Markdown", cost] : ["点一下这张纸，", "或者把简历文件拖上来"], at: .paper), time: time, from: 1250, to: 2350)
        }
    }

    /// 空白简历，按纸里面的位置摆。
    private var blank: some View {
        let inside = HomePaperScene<EmptyView>.inside
        return SketchCanvas { SketchLayer(HomeArt.blank) }.frame(width: HomeFigures.stage.width * k, height: HomeFigures.stage.height * k)
            .offset(x: -inside.minX * k, y: -inside.minY * k)
    }

    // MARK: 正在读

    private var reading: some View {
        let ready = !intake.uploading && (sheet != nil || file == nil), skip = intake.seen || still
        return TimelineView(.animation(paused: still)) { context in
            let b = still ? plan.end : clock.step(context.date, plan: plan, ready: ready, skip: skip), frame = plan.frame(b)
            SketchCanvas {
                HomeIntro(eyebrow: intake.fileName ?? "你的简历", title: "正在读你的简历", word: "简历", lines: ["读完会自动打开，经历和技能都会记下来。", "可以先去别处看看。"])
                SketchWords(status, x: 56, y: 276, size: 13, tone: .faint)
                HomeReadingTiles(plan: plan, frame: frame)
                HomePaperScene(gaze: frame.gaze) {
                    blank
                    HomeReadingSheet(sheet: sheet, plan: plan, frame: frame)
                }
                HomeFlower(floating: false).frame(width: HomePerch.size * k, height: HomePerch.size * k)
                    .offset(x: (frame.flower.x - HomePerch.size / 2) * k, y: (frame.flower.y - HomePerch.size / 2) * k).accessibilityHidden(true).sketchTop(0, 0)
            }
            .onChange(of: ready && b >= plan.end, initial: true) { _, over in if over { intake.markSeen() } }
        }
    }

    private var status: String { intake.uploading ? "正在上传…" : file != nil && !intake.seen ? "正在逐行读" : "正在整理成可以编辑的简历" }

    /// 打开原文件；打不开时照着空白简历看。
    private func open() async {
        sheet = nil; unreadable = false; plan = HomeReadingPlan(nil)
        guard let url = intake.file else { return }
        let next = await HomeResumeSheet.open(url)
        guard !Task.isCancelled else { return }
        if let next { plan = HomeReadingPlan(next); sheet = next } else { unreadable = true }
    }

    // MARK: 操作

    private func pick() { if !creating, let url = intake.pick() { upload(url) } }
    private func upload(_ url: URL) { Task { await intake.upload(url, api: session.api) } }

    /// 用默认模板新建一份进编辑器。
    private func create() {
        guard !creating else { return }
        creating = true
        Task {
            defer { creating = false }
            do throws(ResumeIntake.CreateFailure) { if let id = try await ResumeIntake.create(session.api) { editResume(id) } }
            catch { notice = MockNotice(title: "没有新建简历", message: error.message) }
        }
    }
}
