import DrawOfferCore
import SwiftUI

/// 看板弹窗底部的胶囊按钮，36 高：墨黑、白底细边、红色（永久删除）。
struct CareerPillStyle: ButtonStyle {
    enum Kind { case dark, light, danger }
    var kind = Kind.light
    /// 撑满可用宽度（居中确认的两个按钮）
    var fill = false
    var height: CGFloat = 36
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        HStack(spacing: 6) { configuration.label }
            .font(V3.sans(height < 36 ? 13 : 14, weight: .medium)).lineLimit(1).fixedSize()
            .foregroundStyle(kind == .light ? V3.txt : .white)
            .padding(.horizontal, height < 36 ? 14 : 19).frame(maxWidth: fill ? .infinity : nil).frame(height: height)
            .glass(kind == .dark ? .dark : kind == .danger ? .danger : .light, pressed: pressed).opacity(enabled ? 1 : 0.38)
    }
}

/// 弹窗右上角的 ×。
struct CareerCloseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 24, height: 24).contentShape(Rectangle())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭")
    }
}

/// 修改求职分类：四个固定选项平铺单选。
struct CareerCategorySheet: View {
    let application: CareerApplication
    let api: any APIClient
    let close: () -> Void
    let saved: () -> Void
    @State private var category: String
    @State private var busy = false
    @State private var error: String?

    init(application: CareerApplication, api: any APIClient, close: @escaping () -> Void, saved: @escaping () -> Void) {
        self.application = application; self.api = api; self.close = close; self.saved = saved
        let known = ["internship", "campus", "full_time"].contains(application.category)
        _category = State(initialValue: known ? application.category : "")
    }

    var body: some View {
        V3StandardDialog(title: "修改求职分类", subtitle: application.company + " · " + application.title, close: { if !busy { close() } }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    ForEach([("internship", "实习"), ("campus", "校招"), ("full_time", "正式"), ("", "未分类")], id: \.0) { value, label in
                        let on = category == value
                        Button { category = value } label: {
                            Text(label).font(V3.sans(13, weight: on ? .medium : .regular)).foregroundStyle(on ? V3.txt : V3.sub)
                                .frame(maxWidth: .infinity).frame(height: 30)
                                .background { if on { RoundedRectangle(cornerRadius: 7).fill(.white).shadow(color: .black.opacity(0.06), radius: 1.5, y: 1) } }
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(4).background(V3.field, in: RoundedRectangle(cornerRadius: 10)).disabled(busy)
                .accessibilityElement(children: .contain).accessibilityLabel("求职分类")
                if let error { Text(error).font(V3.sans(12.5)).foregroundStyle(V3.red).fixedSize(horizontal: false, vertical: true) }
            }
        } note: { EmptyView() } actions: {
            Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).disabled(busy)
            Button(busy ? "保存中…" : "保存") { Task { await save() } }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36)).keyboardShortcut(.defaultAction).disabled(busy)
        }
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        do { try await api.send(CareerAPI.setCategory(category, of: application)); saved() }
        catch APIError.server(_, "INTERVIEW_EDIT_CONFLICT") { error = "求职记录已在其他页面更新，请关闭后重新修改分类。" }
        catch { self.error = CareerBoardFailure.text(error, "分类没有保存，请稍后重试。") }
    }
}

/// 终止这条求职记录？
struct CareerTerminateSheet: View {
    let application: CareerApplication
    let api: any APIClient
    let close: () -> Void
    let done: () -> Void
    @State private var busy = false
    @State private var error: String?
    /// 同一次操作重试用同一个编号，不会终止两次
    @State private var requestID = UUID().uuidString.lowercased()

    var body: some View {
        V3StandardDialog(title: "终止这条求职记录？", subtitle: "状态会变为“已主动结束”，笔试、面试和 Offer 历史仍保留。", width: 400, error: error, close: { if !busy { close() } }) {
            EmptyView()
        } actions: {
            Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).disabled(busy)
            Button(busy ? "正在终止…" : "确认终止") { Task { await confirm() } }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36)).disabled(busy)
        }
    }

    private func confirm() async {
        busy = true; error = nil
        defer { busy = false }
        do { try await api.send(CareerAPI.withdraw(application, requestID: requestID)); done() }
        catch APIError.server(_, "INTERVIEW_EDIT_CONFLICT") { error = "求职记录已在其他页面更新，请关闭后重试。" }
        catch { self.error = CareerBoardFailure.text(error, "没有终止成功，请稍后重试。") }
    }
}

/// 居中确认（Web `V3ConfirmDialog`）：上方插图，标题、说明居中，两个等宽按钮。
struct CareerConfirmDialog<Art: View>: View {
    let title: String
    let message: String
    let confirm: String
    let busyLabel: String
    var danger = false
    let busy: Bool
    let error: String?
    let cancel: () -> Void
    let run: () -> Void
    @ViewBuilder let art: () -> Art

    var body: some View {
        VStack(spacing: 20) {
            V3DotlessStage(content: art)
            VStack(spacing: 6) {
                Text(title).font(V3.serif(20)).foregroundStyle(V3.txt).lineHeight(20, 28).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(message).font(V3.sans(14)).foregroundStyle(V3.fnt).lineHeight(14, 22).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if let error { Text(error).font(V3.sans(12.5)).foregroundStyle(V3.red).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            }
            HStack(spacing: 8) {
                Button("取消", action: cancel).buttonStyle(CareerPillStyle(fill: true)).keyboardShortcut(.cancelAction)
                Button(busy ? busyLabel : confirm, action: run).buttonStyle(CareerPillStyle(kind: danger ? .danger : .dark, fill: true))
            }.disabled(busy)
        }
        .padding(24).frame(width: 400).background(.white)
    }
}

/// 确认框上方 128 高的灰底插图区，内容按左上角坐标摆。
private struct V3DotlessStage<Content: View>: View {
    let content: () -> Content
    var body: some View {
        ZStack(alignment: .topLeading) { content() }.frame(width: 372, height: 128, alignment: .topLeading).frame(width: 352).clipped()
            .background(V3.stage, in: RoundedRectangle(cornerRadius: 11)).accessibilityHidden(true)
    }
}

/// 永久删除一条已结束的求职。
struct CareerDeleteSheet: View {
    let application: CareerApplication
    let api: any APIClient
    let close: () -> Void
    let done: () -> Void
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        CareerConfirmDialog(title: "永久删除「\(application.company) · \(application.title)」？",
                            message: "删除后，该岗位及其求职进程、阶段、排期和复盘都将无法恢复；在面试里上传的文件会一起删除，从资料库关联的文件仍保留在资料库。",
                            confirm: "永久删除", busyLabel: "正在删除…", danger: true, busy: busy, error: error, cancel: close, run: { Task { await remove() } }) {
            ArtPaper(x: 91, y: 29, w: 190, h: 67) {
                ArtBar(x: 15, y: 16, w: 131, h: 20, r: 10, color: V3.field)
                ArtBar(x: 26, y: 24, w: 79, h: 5, r: 2.5, color: V3.cl)
                ArtBar(x: 47, y: 43, w: 130, h: 14, r: 7, color: V3.txt)
            }
            ArtBadge(x: 265, y: 82, size: 30, symbol: "trash", fill: V3.redSoft, color: V3.red, border: Color(hex: 0xF0CFCF))
        }
    }

    private func remove() async {
        busy = true; error = nil
        defer { busy = false }
        do { try await api.send(CareerAPI.delete(application)); done() }
        catch { self.error = CareerBoardFailure.text(error, "没有删除成功，请稍后重试。") }
    }
}

enum CareerBoardFailure {
    static func text(_ error: Error, _ fallback: String) -> String {
        if case APIError.unauthorized = error { return "登录状态已失效，请重新登录。" }
        return fallback
    }
}

/// 导入成功后留在看板，底部出一条深色提示，6 秒后消失；点「查看详情」打开这条求职。
struct CareerAddedToast: View {
    struct Item: Equatable { let application: String; let text: String }
    @Binding var item: Item?
    let open: (String) -> Void

    var body: some View {
        ZStack {
            if let shown = item {
                HStack(spacing: 12) {
                    Text(shown.text).font(V3.sans(13)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
                    Button { item = nil; open(shown.application) } label: {
                        Text("查看详情").font(V3.sans(12.5, weight: .medium)).foregroundStyle(.white).fixedSize()
                            .padding(.horizontal, 12).frame(height: 28).background(.white.opacity(0.14), in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
                .padding(.leading, 18).padding(.trailing, 8).frame(height: 44).frame(maxWidth: 560).fixedSize(horizontal: true, vertical: false)
                .background { Capsule().fill(V3.txt).shadow(color: .black.opacity(0.2), radius: 12, y: 6) }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: shown.application) {
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled { item = nil }
                }
            }
        }
        .animation(.easeOut(duration: 0.18), value: item)
    }
}
