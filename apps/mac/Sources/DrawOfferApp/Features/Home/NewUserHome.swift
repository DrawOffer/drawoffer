import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: 01 新用户首页（Figma 02A·01 P1–P5）

struct NewUserHome: View {
    @Environment(SessionStore.self) private var session
    let reload: () -> Void
    let editResume: (String) -> Void
    /// 游客：所有入口先登录，不读接口
    var guest: (() -> Void)? = nil

    private enum Mode { case idle, drag }
    @State private var mode: Mode = .idle
    @State private var hovering = false
    @State private var importFile: URL?
    @State private var importOpen = false
    @State private var readingID: String?
    @State private var read = 0
    @State private var busy = false
    @State private var notice: String?

    private static let parts = ["基本信息", "教育经历", "实习经历", "项目经历", "技能"]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            HStack(spacing: 10) {
                BrandMark().frame(width: 28, height: 28)
                Text("欢迎来到职绘").font(V3.sans(18, weight: .medium)).foregroundStyle(V3.txt)
            }.offset(x: 120, y: 210)
            Text(readingID != nil ? "正在读你的简历" : "从第一份简历开始")
                .font(V3.sans(52, weight: .medium)).foregroundStyle(V3.txt).slot(120, 261.8, size: 52)
            Text(readingID != nil ? "读完以后，经历和技术都会记下来，" : "职绘会记住你写过的经历、练过的题、面过的每一场，")
                .font(V3.sans(17)).foregroundStyle(V3.sub).slot(120, 350.8, size: 17)
            Text(readingID != nil ? "可以先去别处看看，这里会自动更新。" : "之后改简历、练面试、复盘，都接着这些往下帮你。")
                .font(V3.sans(17)).foregroundStyle(V3.sub).slot(120, 380.8, size: 17)
            if readingID == nil {
                // Web `.nuh-btn`：内边距 24 / 20，字和箭头间距 8；`.nuh-textlink`：间距 3
                HStack(spacing: 24) {
                    Button(action: pickFile) {
                        HStack(spacing: 8) { Text("导入简历"); Image(systemName: "arrow.right").font(.system(size: 13, weight: .medium)) }
                    }.buttonStyle(HomePillStyle(leading: 24, trailing: 20))
                    Button(action: writeOne) {
                        HStack(spacing: 3) { Text("没有现成的，写一份"); Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)) }
                    }.buttonStyle(HomeTextLinkStyle()).disabled(busy)
                }.frame(height: 44).offset(x: 120, y: 446)
            }
            stack.frame(width: 460, height: 600, alignment: .topLeading).offset(x: 600, y: 100)
            if let notice {
                Text(notice).font(V3.sans(13)).foregroundStyle(V3.sub).slot(120, 510, size: 13)
            }
        }
        .frame(width: 1151, height: 828, alignment: .topLeading)
        .centeredSheet(isPresented: $importOpen) {
            ResumeImportSheet(initialFile: importFile, close: { importOpen = false }, accepted: { _ in
                importOpen = false
                Task { await findReading() }
            })
        }
        .task { if guest == nil { await findReading() } }
        .task(id: readingID) { await pollReading() }
    }

    // 右边的纸（Web `.nuh-stack`，画布坐标减去 (600,100)）：默认后面一张反向倾 5°、前面一张顺时针 4°（都绕纸的中心）；
    // 悬停、拖文件进来、正在读时前一张摆正抬起、后一张收起。点纸和“导入简历”一样直接选文件。纸 360×480，圆角 6。
    private var stack: some View {
        let flat = mode != .idle || hovering || readingID != nil
        let lifted = flat && readingID == nil
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xF6F5F0))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0xE7E5DE)))
                .frame(width: 360, height: 480)
                .shadow(color: .black.opacity(0.05), radius: 9, y: 6)
                .rotationEffect(.degrees(flat ? -2 : -5))
                .opacity(flat ? 0 : 1)
                .offset(x: 30.2, y: 33.4)
            paper
                .frame(width: 360, height: 480)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(mode == .drag ? V3.blue : Color(hex: 0xE7E5DE), style: StrokeStyle(lineWidth: mode == .drag ? 1.5 : 1, dash: mode == .drag ? [5, 4] : [])))
                .shadow(color: .black.opacity(lifted ? 0.12 : 0.08), radius: lifted ? 22 : 14, y: lifted ? 22 : 10)
                .rotationEffect(.degrees(flat ? 0 : 4))
                .offset(x: flat ? 40 : 62.8, y: flat ? (readingID != nil ? 20 : 10) : 32)
            if let hint {
                Text(hint).font(V3.sans(13)).foregroundStyle(readingID != nil ? V3.blue : Color(hex: 0xA5A39B))
                    .slotC(40, flat ? 551 : 563, size: 13, width: 360, center: true)
            }
        }
        .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.32), value: flat)
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { mode == .drag }, set: { targeted in
            guard readingID == nil else { return }
            mode = targeted ? .drag : .idle
        })) { providers in
            if let guest { guest(); return false }
            guard readingID == nil, let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in mode = .idle; importFile = url; importOpen = true }
            }
            return true
        }
    }

    private var hint: String? {
        if readingID != nil { return "正在读\(Self.parts[read])…  大约还要 \([40, 32, 20, 12, 6][min(read, 4)]) 秒" }
        switch mode {
        case .drag: return nil
        case .idle: return hovering ? "支持 PDF、Word、Markdown" : "点这张纸，或者把简历文件拖上来"
        }
    }

    @ViewBuilder private var paper: some View {
        if readingID != nil {
            PaperSkeleton(read: read).background(Color(hex: 0xFCFBF8))
        } else if mode == .drag {
            VStack(spacing: 14) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 30, weight: .light))
                Text("松手，开始读这份简历").font(V3.sans(17, weight: .medium))
            }.foregroundStyle(V3.blue).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0xF3F6FD))
        } else {
            Button(action: pickFile) {
                ZStack {
                    PaperSkeleton(read: -1)
                    if hovering {
                        Color.white.opacity(0.6)
                        Text("点一下，放进你的简历").font(V3.sans(17, weight: .medium)).foregroundStyle(V3.txt)
                    }
                }.background(Color(hex: 0xFCFBF8)).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { hovering = $0 }.accessibilityLabel("放进你的简历")
        }
    }

    /// “导入简历”和点纸：打开导入窗口选文件（游客先登录）。Web 2026-12-01 起点纸不再展开“上传 / 从空白写”两个选项。
    private func pickFile() {
        if let guest { guest(); return }
        importFile = nil; importOpen = true
    }

    /// 首页“写一份”：用默认模板新建（固定名字，重名加序号）并进编辑器引导。
    private func writeOne() {
        if let guest { guest(); return }
        guard !busy else { return }
        busy = true; notice = nil
        Task {
            defer { busy = false }
            for title in ["我的第一份简历", "我的第一份简历 2", "我的第一份简历 3"] {
                do {
                    let result = try await session.api.careerRequest(path: "/api/resumes", method: "POST", query: [:],
                                                                     body: .object(["title": .string(title), "guide": .bool(true)]))
                    let id = (result["resume"] ?? result).display("id")
                    if !id.isEmpty { editResume(id) }
                    return
                } catch APIError.server(_, "RESUME_TITLE_CONFLICT") {
                    continue
                } catch APIError.server(_, let code) {
                    notice = code == "RESUME_LIMIT_REACHED" ? "简历数量已到上限，删掉一份再新建。" : code == "TEMPLATE_INACTIVE" ? "暂时没有可用的模板，稍后再试。" : "没能新建简历，请重试。"
                    return
                } catch { notice = "没能新建简历，请重试。"; return }
            }
            notice = "没能新建简历，请重试。"
        }
    }

    /// 刷新后也要知道还有一份在读：取导入列表里还没读完的一份。
    /// 导入任务只在 `/api/resume-overview` 里（简历列表接口不带）；它不进读缓存，轮询直接查它。
    private func findReading() async {
        guard let result = try? await session.api.careerRequest(path: "/api/resume-overview", method: "GET", query: [:], body: nil) else { return }
        let active = (result["active_imports"]?.items ?? []).first { item in
            !["failed"].contains(item.text("upload_status")) && !["failed", "succeeded"].contains(item.text("parse_status"))
        }
        let wasReading = readingID != nil
        readingID = active.map { $0.display("id") }.flatMap { $0.isEmpty ? nil : $0 }
        if readingID == nil, !(result["resumes"]?.items ?? []).isEmpty {
            if wasReading { await session.api.purgeCache() }
            reload()
        }
    }

    /// P5 正在读：纸上每 2.4 秒亮一段；每 3 秒查一次，读完由首页重新取数换成有简历的首页。
    private func pollReading() async {
        guard readingID != nil else { return }
        read = 0
        var tick = 0
        var parseMark = EventHub.shared.mark("parse_task", nil)
        while !Task.isCancelled, readingID != nil {
            try? await Task.sleep(for: .milliseconds(600))
            tick += 1
            if tick % 4 == 0 { withAnimation(.easeOut(duration: 0.42)) { read = min(read + 1, Self.parts.count - 1) } }
            // 每 3 秒查一次；实时事件连着时只在导入任务有变化或每 30 秒兜底时查。App 不在前台时只走动画不查
            let changed = EventHub.shared.mark("parse_task", nil) != parseMark
            if NSApp.isActive, EventHub.shared.live ? (changed || tick % 50 == 0) : tick % 5 == 0 {
                parseMark = EventHub.shared.mark("parse_task", nil)
                await findReading()
            }
        }
    }
}

/// 纸面骨架（Web `PaperSkeleton`，取自 02A·01 P2）；part：0 抬头 1 教育 2 实习 3 项目 4 技能，“正在读”按 part 依次变深。
private struct PaperSkeleton: View {
    let read: Int
    private enum Kind { case name, role, dot, contact, rule, brand, head, unit, date, bullet, line, tag, avatar }
    private struct Bar { let kind: Kind; let x, y, w, h: CGFloat; let part: Int }
    private static func entry(_ y: CGFloat, _ lines: [CGFloat], _ part: Int) -> [Bar] {
        [Bar(kind: .unit, x: 31, y: y, w: 116, h: 6, part: part), Bar(kind: .date, x: 281, y: y, w: 46, h: 5, part: part)]
            + lines.enumerated().flatMap { i, w in
                [Bar(kind: .bullet, x: 33, y: y + 15 + CGFloat(i) * 12, w: 3, h: 3, part: part), Bar(kind: .line, x: 42, y: y + 14 + CGFloat(i) * 12, w: w, h: 5, part: part)]
            }
    }
    private static let bars: [Bar] = [
        Bar(kind: .name, x: 31, y: 33, w: 132, h: 15, part: 0), Bar(kind: .role, x: 31, y: 57, w: 86, h: 8, part: 0), Bar(kind: .avatar, x: 281, y: 29, w: 46, h: 46, part: 0),
        Bar(kind: .dot, x: 31, y: 81, w: 6, h: 6, part: 0), Bar(kind: .contact, x: 42, y: 81.5, w: 52, h: 5, part: 0),
        Bar(kind: .dot, x: 113, y: 81, w: 6, h: 6, part: 0), Bar(kind: .contact, x: 124, y: 81.5, w: 60, h: 5, part: 0),
        Bar(kind: .dot, x: 195, y: 81, w: 6, h: 6, part: 0), Bar(kind: .contact, x: 206, y: 81.5, w: 44, h: 5, part: 0),
        Bar(kind: .rule, x: 31, y: 105, w: 296, h: 1, part: 0), Bar(kind: .brand, x: 31, y: 104, w: 28, h: 3, part: 0),
        Bar(kind: .head, x: 31, y: 125, w: 54, h: 7, part: 1),
    ] + entry(143, [176.7], 1) + [Bar(kind: .head, x: 31, y: 185, w: 54, h: 7, part: 2)] + entry(203, [262.2, 222.3, 156.75], 2)
      + [Bar(kind: .head, x: 31, y: 269, w: 54, h: 7, part: 3)] + entry(287, [250.8, 199.5], 3) + entry(331, [228], 3)
      + [Bar(kind: .head, x: 31, y: 373, w: 40, h: 7, part: 4)]
      + [(31, 44), (82, 58), (147, 38), (192, 52), (251, 46)].map { Bar(kind: .tag, x: $0.0, y: 391, w: $0.1, h: 15, part: 4) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(Self.bars.enumerated()), id: \.offset) { _, bar in
                shape(bar).frame(width: bar.w, height: bar.h).offset(x: bar.x, y: bar.y)
            }
        }.frame(width: 360, height: 480, alignment: .topLeading).accessibilityHidden(true)
    }

    @ViewBuilder private func shape(_ bar: Bar) -> some View {
        let on = bar.part <= read
        switch bar.kind {
        case .avatar, .dot, .bullet: Circle().fill(color(bar.kind, on))
        case .tag: RoundedRectangle(cornerRadius: 8).fill(.white).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Color(hex: 0xBDBBB3) : Color(hex: 0xD6D4CC)))
        case .rule: Rectangle().fill(color(bar.kind, on))
        case .name, .role: RoundedRectangle(cornerRadius: 4).fill(color(bar.kind, on))
        default: RoundedRectangle(cornerRadius: bar.kind == .head || bar.kind == .brand ? 2 : 3).fill(color(bar.kind, on))
        }
    }

    private func color(_ kind: Kind, _ on: Bool) -> Color {
        switch kind {
        case .name: on ? Color(hex: 0x2D2D2A) : Color(hex: 0xCBC9C0)
        case .role: on ? Color(hex: 0x8F8D86) : Color(hex: 0xDAD8D0)
        case .avatar: on ? Color(hex: 0xDCDAD3) : Color(hex: 0xEBE9E3)
        case .dot, .bullet: on ? Color(hex: 0x8F8D86) : Color(hex: 0xD3D1C9)
        case .contact: on ? Color(hex: 0xB3B1A9) : Color(hex: 0xDDDBD4)
        case .rule: Color(hex: 0xE7E5DE)
        case .brand: on ? V3.blue : Color(hex: 0x9FB6EA)
        case .head: on ? Color(hex: 0x2D2D2A) : Color(hex: 0xC2C0B7)
        case .unit: on ? Color(hex: 0x6F6E68) : Color(hex: 0xD3D1C9)
        case .date: on ? Color(hex: 0xAEACA4) : Color(hex: 0xE0DED7)
        case .line: on ? Color(hex: 0xCFCDC5) : Color(hex: 0xE4E2DC)
        case .tag: .white
        }
    }
}
