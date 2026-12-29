import AppKit
import DrawOfferCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// 记录笔试题（Web `written/WrittenEntryPage.tsx` + `writtenEntry.css`）：左边题目列表、右边逐题填写；
/// 上传照片后换成核对：左边照片、右边只列这张照片里的题。两种方式存进同一份题单，只增改不覆盖。
struct WrittenEntryPage: View {
    let application: JSONValue
    let detail: JSONValue
    let stageName: String
    /// 进来先看哪一题：给题目 id 时翻到那一题，nil 是新增一题
    let focus: String?
    let backLabel: String
    let api: any APIClient
    let back: () -> Void
    /// 重读这一场，读完才返回：不然马上再进来看到的还是旧题
    let changed: @MainActor () async -> Void
    let notice: @MainActor (String) -> Void

    /// 题目只在进页面时读一次：背景刷新不动正在填的内容
    @State private var model: WrittenEntryModel? = nil

    var body: some View {
        Group {
            if let model { content(model) } else { Color.white }
        }
        .onAppear {
            guard model == nil else { return }
            model = WrittenEntryModel.open(detail: detail, focus: focus)
        }
        .onDisappear { model?.suspend(); model = nil }
    }

    private func content(_ model: WrittenEntryModel) -> some View {
        let list = model.list
        return WrittenPageScroll { width in
            HStack {
                MockBackCrumb(label: backLabel) {
                    if model.pending > 0 || model.reading { model.leaving = true } else { leave(model) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32)
            head(model, list: list, width: width)
            if model.checking, let photo = model.photo {
                checkSheet(model, photo: photo, list: list, width: width)
            } else if let current = list.first(where: { $0.key == model.currentKey }) ?? list.first {
                manualSheet(model, current: current, list: list, width: width)
            }
        }
        .centeredSheet(isPresented: Binding(get: { model.leaving }, set: { model.leaving = $0 })) {
            WrittenLeaveSheet(application: application, model: model, api: api, leave: { model.leaving = false; leave(model) },
                              save: { Task { await save(model) } }, stay: { model.leaving = false })
        }
        .task { await model.loadPrice(api) }
    }

    private func leave(_ model: WrittenEntryModel) {
        model.settle()
        back()
    }

    private func save(_ model: WrittenEntryModel) async {
        guard await model.save(api, notice: notice) else { return }
        await changed()
        if model.shown { back() }
    }

    private func head(_ model: WrittenEntryModel, list: [WrittenDraft], width: CGFloat) -> some View {
        let checking = model.checking
        let allReading = checking && model.photos.allSatisfy(\.reading)
        let filled = list.filter { !$0.isBlank }
        let count = checking ? model.added.count + model.edits.count : filled.count
        let label = model.saving ? "正在保存…" : checking || !filled.isEmpty ? "保存这 \(count) 题" : "保存"
        let meta: String
        if allReading {
            meta = "\(model.photos.count) 张照片"
        } else if checking {
            let read = list.filter { $0.photo != nil && !$0.isBlank }.count
            let gaps = model.photos.reduce(0) { $0 + $1.gaps(in: model.drafts) }
            meta = "\(model.photos.count) 张照片，识别出 \(read) 题" + (gaps > 0 ? "，\(gaps) 处需要补全" : "")
        } else {
            let date = CareerApplication.date(detail["session"]?.text("start_at") ?? "").map { SpokenTime.dateText($0) } ?? ""
            meta = [application.text("company_name_snapshot"), application.text("job_title_snapshot"), date + stageName].joined(separator: " · ")
        }
        return WrittenHead(lead: allReading ? "正在" : checking ? "核对" : "记录", mark: allReading ? "识别题目" : checking ? "识别结果" : "笔试题",
                           meta: meta, art: checking ? "written-check" : "written-entry", width: width) {
            Button(label) { Task { await save(model) } }
                .buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 131)).disabled(model.saving || model.reading || model.pending == 0)
            Button(checking ? "继续上传照片" : "上传题目照片") { pick(model, retry: nil) }
                .buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 131)).disabled(model.saving || model.reading)
                .help(model.priceLabel)
        }
    }

    private func pick(_ model: WrittenEntryModel, retry: String?) {
        // 核对时看不到手动填写的题，缺题干的先补上再上传
        let list = model.list
        if !model.checking, let nameless = list.first(where: { !$0.isBlank && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            model.currentKey = nameless.key
            notice("第 \((list.firstIndex(of: nameless) ?? 0) + 1) 题还没有填写题干")
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .webP]
        panel.allowsMultipleSelection = retry == nil
        guard panel.runModal() == .OK else { return }
        model.read(panel.urls, retry: retry, api: api, notice: notice)
    }

    // MARK: 逐题填写

    private func manualSheet(_ model: WrittenEntryModel, current: WrittenDraft, list: [WrittenDraft], width: CGFloat) -> some View {
        let number = (list.firstIndex(of: current) ?? 0) + 1
        return WrittenColumns(width: width) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("笔试题").font(V3.sans(16, weight: .medium))
                    Spacer()
                    Text("\(list.count) 题").font(V3.sans(14)).foregroundStyle(V3.sub)
                }
                draftList(model, current: current, list: list, maxHeight: width < 980 ? 264 : 418)
                Button { model.addNext() } label: {
                    HStack(spacing: 14) {
                        CareerArt("mark-add", width: 28, height: 28)
                        Text("添加一题")
                    }.font(V3.sans(14)).foregroundStyle(V3.fnt).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, 17)
            }
        } main: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("第 \(number) 题").font(V3.sans(16, weight: .medium))
                    Spacer()
                    if list.count > 1 || !current.isBlank || current.serverID != nil {
                        Button("删除") { model.remove(current) }.buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.sub)
                    }
                }
                typeCards(model, current: current)
                WrittenStemField(draft: current, label: "题干", underlined: true) { model.change($0) }
                    .id(current.key).padding(.top, 31)
                if current.type.choice {
                    manualOptions(model, current: current).padding(.top, 11)
                } else {
                    WrittenReplyField(draft: current) { model.change($0) }.id(current.key).padding(.top, 22)
                }
                Spacer(minLength: 0)
                if !current.isBlank {
                    let next = (list.firstIndex(where: \.isBlank) ?? list.count) + 1
                    V3TextLink(title: "继续添加第 \(next) 题 →", chevron: false) { model.addNext() }.padding(.top, 28)
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// 题目列表：题多时在栏内滚动
    private func draftList(_ model: WrittenEntryModel, current: WrittenDraft, list: [WrittenDraft], maxHeight: CGFloat) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.key) { index, draft in
                    draftRow(model, draft: draft, no: index + 1, on: draft.key == current.key)
                }
            }
        }
        .frame(height: min(maxHeight, CGFloat(list.count) * 62))
        .padding(.top, 14).padding(.leading, -8).padding(.trailing, -12)
    }

    private func draftRow(_ model: WrittenEntryModel, draft: WrittenDraft, no: Int, on: Bool) -> some View {
        let stem = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return HoverRegion { hovering in
            Button { model.currentKey = draft.key } label: {
                HStack(spacing: 14) {
                    WrittenNumberDot(no: no, warm: on)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stem.components(separatedBy: "\n").first?.nonEmptyValue ?? "未填写题干")
                            .font(V3.sans(14, weight: on || hovering ? .medium : .regular)).foregroundStyle(stem.isEmpty ? V3.fnt : V3.txt).lineLimit(1)
                        Text(draft.type.name).font(V3.sans(12)).foregroundStyle(V3.fnt)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 7).padding(.trailing, 12).frame(height: 62).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(draft.text).accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    /// 题型：五张小卡画在同一张图里，按位置取
    private func typeCards(_ model: WrittenEntryModel, current: WrittenDraft) -> some View {
        FlowLayout(spacing: 18, lineSpacing: 8) {
            ForEach(Array(WrittenDraft.types.enumerated()), id: \.element) { index, type in
                let on = current.type == type
                Button { model.change(current.with(type: type)) } label: {
                    VStack(spacing: 6) {
                        CareerArt("written-types", width: 400, height: 56).offset(x: -4 - CGFloat(index) * 82)
                            .frame(width: 64, height: 56, alignment: .topLeading).clipped()
                        Text(type.name).font(V3.sans(14, weight: on ? .medium : .regular)).foregroundStyle(on ? V3.txt : V3.sub)
                            .frame(height: 22).padding(.bottom, 8)
                            .overlay(alignment: .bottom) { if on { WrittenStroke(name: "written-pick", height: 8) } }
                    }
                    .frame(width: 64).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 20)
    }

    private func manualOptions(_ model: WrittenEntryModel, current: WrittenDraft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(current.options.enumerated()), id: \.element.key) { index, option in
                WrittenOptionField(draft: current, option: option, index: index, compact: false) { model.change($0) }
            }
            if current.options.count < WrittenDraft.letters.count {
                Button {
                    var next = current
                    next.options.append(.init())
                    model.change(next)
                } label: {
                    HStack(spacing: 18) {
                        CareerArt("mark-add-small", width: 20, height: 20)
                        Text("添加选项")
                    }.font(V3.sans(14)).foregroundStyle(V3.fnt).padding(.vertical, 11).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 核对识别结果

    private func checkSheet(_ model: WrittenEntryModel, photo: WrittenPhoto, list: [WrittenDraft], width: CGFloat) -> some View {
        let at = model.photos.firstIndex(of: photo) ?? 0
        // 从下一张开始绕一圈找还要补的；都补完了就按顺序看下一张
        let around = model.photos.dropFirst(at + 1) + model.photos.prefix(at)
        let nextGap = around.first { $0.gaps(in: list) > 0 }
        let next = nextGap ?? (at + 1 < model.photos.count ? model.photos[at + 1] : nil)
        return WrittenColumns(width: width) {
            photoSide(model, photo: photo, at: at, narrow: width < 640)
        } main: {
            VStack(alignment: .leading, spacing: 0) {
                checkBody(model, photo: photo, list: list, narrow: width < 640)
                Spacer(minLength: 0)
                if let next, !photo.reading {
                    V3TextLink(title: nextGap != nil ? "下一处需要补全 →" : "下一张照片 →", chevron: false) { model.photoID = next.id }.padding(.top, 28)
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .id(photo.id)
        }
    }

    private func photoSide(_ model: WrittenEntryModel, photo: WrittenPhoto, at: Int, narrow: Bool) -> some View {
        let rows = (model.photos.count + 4) / 5
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("第 \(at + 1) 张照片").font(V3.sans(16, weight: .medium))
                Spacer()
                Text("共 \(model.photos.count) 张").font(V3.sans(14)).foregroundStyle(V3.sub)
            }
            Button { NSWorkspace.shared.open(photo.url) } label: {
                Group {
                    if let image = model.images[photo.id] { Image(nsImage: image).resizable().scaledToFit() }
                }
                .frame(maxWidth: narrow ? .infinity : 284).frame(width: narrow ? nil : 284, height: model.photos.count > 5 ? 304 : 356)
                .background(V3.field).clipShape(RoundedRectangle(cornerRadius: 4)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("查看原图").padding(.top, 20)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 16), count: 5), alignment: .leading, spacing: 14) {
                    ForEach(Array(model.photos.enumerated()), id: \.element.id) { index, item in
                        thumbnail(model, item: item, index: index, on: item.id == photo.id)
                    }
                }
                .padding(8)
            }
            .frame(height: min(146, CGFloat(rows) * 72 + 2))
            .padding(.top, 16).padding(.horizontal, -8)
        }
    }

    private func thumbnail(_ model: WrittenEntryModel, item: WrittenPhoto, index: Int, on: Bool) -> some View {
        let todo = item.gaps(in: model.drafts) > 0
        return Button { model.photoID = item.id } label: {
            Group {
                if let image = model.images[item.id] { Image(nsImage: image).resizable().scaledToFill() }
            }
            .frame(width: 44, height: 58).background(.white).clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(V3.cl))
            .overlay(alignment: .topTrailing) { if todo { Circle().fill(V3.orange).frame(width: 8, height: 8).padding(2) } }
            .overlay {
                if on, let frame = BundledImage.named("written-frame", "svg", in: "Career/Sheet") {
                    Image(nsImage: frame).resizable().padding(-5).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(todo ? "第 \(index + 1) 张照片，需要补全" : "第 \(index + 1) 张照片")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func checkBody(_ model: WrittenEntryModel, photo: WrittenPhoto, list: [WrittenDraft], narrow: Bool) -> some View {
        let own = list.filter { $0.photo == photo.id }
        if photo.reading {
            Text("正在识别").font(V3.sans(16, weight: .medium))
            CareerArt("scan-big", width: 400, height: 212).padding(.top, 40)
        } else if own.isEmpty {
            Text("没有识别出题目").font(V3.sans(16, weight: .medium))
            CareerArt("written-unread", width: 132, height: 104).padding(.top, 26)
            Text(photo.reason == "blurry" ? "照片模糊，文字无法辨认" : "照片中没有题目")
                .font(V3.serif(20)).fontWeight(.semibold).frame(minHeight: 28).padding(.top, 26)
            HStack(spacing: 24) {
                V3TextLink(title: "重新上传这张 →", chevron: false) { pick(model, retry: photo.id) }.disabled(model.reading).opacity(model.reading ? 0.4 : 1)
                V3TextLink(title: "手动填写 →", chevron: false) { model.add(.blank(.single, photo: photo.id)) }
                Button("删除这张") { model.dropPhoto(photo.id) }.buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.sub)
            }
            .padding(.top, 20)
        } else {
            Text(own.allSatisfy { $0.source == "user" } ? "手动填写 \(own.count) 题" : "识别出 \(own.count) 题").font(V3.sans(16, weight: .medium))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(own.enumerated()), id: \.element.key) { index, draft in
                    if index > 0 { Rectangle().fill(V3.cl).frame(height: 1) }
                    WrittenReadRow(draft: draft, no: (list.firstIndex(of: draft) ?? 0) + 1, narrow: narrow,
                                   change: { model.change($0) }, remove: { model.remove(draft) })
                        .padding(.vertical, 24)
                }
            }
        }
    }
}

/// 核对时的一道题。
private struct WrittenReadRow: View {
    let draft: WrittenDraft
    let no: Int
    let narrow: Bool
    let change: (WrittenDraft) -> Void
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Text("\(no)").font(V3.serif(20)).fontWeight(.semibold).frame(width: 40, height: 28, alignment: .leading)
                WrittenStemField(draft: draft, label: "第 \(no) 题题干", underlined: false, change: change)
                HStack(spacing: 12) {
                    Button("删除", action: remove).buttonStyle(.plain).opacity(hover ? 1 : 0).accessibilityLabel("删除第 \(no) 题")
                    Menu {
                        ForEach(WrittenDraft.types, id: \.self) { type in
                            Button { change(draft.with(type: type)) } label: {
                                if type == draft.type { Label(type.name, systemImage: "checkmark") } else { Text(type.name) }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(draft.type.name)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                        }.contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("第 \(no) 题题型")
                }
                .font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 28).padding(.leading, 16)
            }
            Group {
                if draft.type.choice {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .topLeading), count: narrow ? 1 : 2), alignment: .leading, spacing: 0) {
                        ForEach(Array(draft.options.enumerated()), id: \.element.key) { index, option in
                            WrittenOptionField(draft: draft, option: option, index: index, compact: true, change: change)
                        }
                    }
                    .padding(.top, 15)
                } else {
                    WrittenReplyField(draft: draft, medium: true, change: change).padding(.top, 16)
                }
            }
            .padding(.leading, 40)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// 选项：点左边的圆圈或方框记作答，文字直接改；没认出来的标黄。
private struct WrittenOptionField: View {
    let draft: WrittenDraft
    let option: WrittenDraft.Option
    let index: Int
    /// 核对页两列排
    let compact: Bool
    let change: (WrittenDraft) -> Void

    var body: some View {
        let picked = draft.picked.contains(option.key)
        let letter = index < WrittenDraft.letters.count ? WrittenDraft.letters[index] : ""
        let weight: Font.Weight = picked && !compact ? .medium : .regular
        HStack(alignment: .top, spacing: 0) {
            Button { change(draft.toggling(option.key)) } label: {
                WrittenPickMark(multiple: draft.type == .multiple, picked: picked, seed: index + 1).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("作答选 \(letter)").accessibilityAddTraits(picked ? .isSelected : [])
            .padding(.top, 1).frame(width: compact ? 30 : 38, alignment: .leading)
            Text(letter).font(V3.sans(14, weight: weight)).frame(width: 17, height: 22, alignment: .leading).accessibilityHidden(true)
            TextField("", text: text, prompt: Text(option.gap ? "选项未识别，请补全" : "填写选项").foregroundStyle(option.gap ? V3.txt : V3.fnt), axis: .vertical)
                .textFieldStyle(.plain).font(V3.sans(14, weight: weight)).foregroundStyle(V3.txt).accessibilityLabel("选项 \(letter)")
                .frame(minHeight: 22)
                .background(alignment: .topLeading) { if option.gap { WrittenStroke(name: "highlight", height: 24).frame(width: 134) } }
        }
        .padding(.vertical, compact ? 5 : 11).padding(.trailing, compact ? 16 : 0)
    }

    private var text: Binding<String> {
        Binding(get: { option.text }, set: { value in
            var next = draft
            guard let at = next.options.firstIndex(where: { $0.key == option.key }) else { return }
            next.options[at].text = String(value.replacingOccurrences(of: "\n", with: " ").prefix(1000))
            if next != draft { change(next) }
        })
    }
}

/// 我的作答（填空、解答、算法）。
private struct WrittenReplyField: View {
    let draft: WrittenDraft
    var medium = false
    let change: (WrittenDraft) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("我的作答").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(width: 68, height: 22, alignment: .leading)
            WrittenTextArea(text: Binding(get: { draft.reply }, set: { value in
                var next = draft
                next.reply = String(value.prefix(4000))
                if next != draft { change(next) }
            }), placeholder: "填写作答",
                            face: draft.type == .algorithm ? .system(size: 13, design: .monospaced) : V3.sans(14, weight: medium ? .medium : .regular), maxHeight: 360)
                .accessibilityLabel("我的作答")
        }
    }
}

/// 题干：有没认出来的地方时先整句显示并标黄，点一下改字，光标直接选中要补的位置。
private struct WrittenStemField: View {
    let draft: WrittenDraft
    let label: String
    let underlined: Bool
    let change: (WrittenDraft) -> Void
    @State private var editing = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if draft.text.contains(WrittenDraft.unreadable) && !editing {
                Button { editing = true; select() } label: {
                    Text(highlighted).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(label + "：" + draft.text.replacingOccurrences(of: WrittenDraft.unreadable, with: "此处未识别，请补全"))
            } else {
                WrittenTextArea(text: Binding(get: { draft.text }, set: { value in
                    var next = draft
                    next.text = String(value.prefix(4000))
                    if next != draft { change(next) }
                }), placeholder: "填写题干", face: V3.serif(20).weight(.semibold))
                    .focused($focused).accessibilityLabel(label)
                    .onChange(of: focused) { _, on in if !on { editing = false } }
            }
        }
        .font(V3.serif(20).weight(.semibold)).foregroundStyle(V3.txt)
        .padding(.bottom, underlined ? 12 : 0)
        .overlay(alignment: .bottom) { if underlined { Rectangle().fill(focused ? V3.txt : V3.cl).frame(height: 1) } }
    }

    private var highlighted: AttributedString {
        var result = AttributedString()
        for (index, part) in draft.text.components(separatedBy: WrittenDraft.unreadable).enumerated() {
            if index > 0 {
                var mark = AttributedString(" 此处未识别，请补全 ")
                mark.backgroundColor = Color(hex: 0xF6D27A)
                result += mark
            }
            result += AttributedString(part)
        }
        return result
    }

    private func select() {
        Task { @MainActor in
            focused = true
            // 输入框拿到焦点以后才有文字视图可选
            try? await Task.sleep(for: .milliseconds(80))
            guard let view = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
            let range = (view.string as NSString).range(of: WrittenDraft.unreadable)
            if range.location != NSNotFound { view.setSelectedRange(range) }
        }
    }
}

/// 随内容长高的多行输入框，回车换行。
private struct WrittenTextArea: View {
    @Binding var text: String
    let placeholder: String
    let face: Font
    /// 长到这么高就不再长，多出来的在框里滚
    var maxHeight: CGFloat? = nil
    @State private var natural: CGFloat = 0

    var body: some View {
        Text(text.isEmpty ? placeholder : text + " ").font(face).lineSpacing(5)
            .foregroundStyle(V3.fnt).opacity(text.isEmpty ? 1 : 0).accessibilityHidden(true)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { geometry in
                Color.clear.onChange(of: geometry.size.height, initial: true) { _, height in natural = height }
            })
            .frame(height: maxHeight.flatMap { natural > $0 ? $0 : nil }, alignment: .top).clipped()
            .overlay(alignment: .topLeading) {
                TextEditor(text: $text).font(face).lineSpacing(5).foregroundStyle(V3.txt)
                    .scrollContentBackground(.hidden).scrollIndicators(.never)
                    .padding(.horizontal, -5)
            }
    }
}

/// 有没保存的内容时点返回。
private struct WrittenLeaveSheet: View {
    let application: JSONValue
    let model: WrittenEntryModel
    let api: any APIClient
    let leave: () -> Void
    let save: () -> Void
    let stay: () -> Void

    var body: some View {
        FlowDialog(art: .exam, busy: model.saving) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(lead: "题目", mark: "未保存")
        } fields: {
            if model.reading { FlowFact(label: "正在识别", value: "\(model.photos.filter(\.reading).count) 张照片") }
            else { FlowFact(label: "未保存", value: "\(model.pending) 题") }
        } foot: {
            Spacer(minLength: 0)
            Button("取消", action: stay).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 72)).disabled(model.saving).keyboardShortcut(.cancelAction)
            Button("不保存", action: leave).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 72)).disabled(model.saving)
            Button(model.saving ? "正在保存…" : "保存并离开", action: save)
                .buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 108)).disabled(model.saving || model.reading)
        }
    }
}

// MARK: - 状态

@MainActor @Observable
private final class WrittenEntryModel {
    /// 没保存就去了别的页面：内容按场次留着，回到录题页接着填；保存或选“不保存”后不留
    private static var unsaved: [String: WrittenEntryModel] = [:]
    private static let maxPhotos = 10

    let sessionID: String
    private var savedContent: [String: JSONValue] = [:]
    var drafts: [WrittenDraft] = []
    private var removed: [String] = []
    var currentKey = ""
    var photos: [WrittenPhoto] = []
    var photoID: String?
    private(set) var images: [String: NSImage] = [:]
    var saving = false
    var leaving = false
    private(set) var priceLabel = ""
    /// 页面还开着
    private(set) var shown = true
    private var settled = false
    /// 已经提示过在别处改过的题：再点一次保存就以这里的为准
    private var warned: [String: JSONValue] = [:]
    private var reader: Task<Void, Never>?
    private var readerUndo: (() -> Void)?

    private init(detail: JSONValue, focus: String?) {
        sessionID = detail["session"]?.display("id") ?? ""
        let saved = WrittenTest(session: nil, detail: detail).questions.map(WrittenDraft.saved)
        for draft in saved { if let id = draft.serverID { savedContent[id] = draft.input } }
        drafts = saved.isEmpty || focus == nil ? saved + [.blank()] : saved
        currentKey = (focus == nil ? drafts.last : drafts.first { $0.serverID == focus } ?? drafts.first)?.key ?? ""
    }

    static func open(detail: JSONValue, focus: String?) -> WrittenEntryModel {
        let id = detail["session"]?.display("id") ?? ""
        guard let left = unsaved.removeValue(forKey: id) else { return WrittenEntryModel(detail: detail, focus: focus) }
        left.shown = true; left.settled = false; left.leaving = false
        if let focus, let draft = left.drafts.first(where: { $0.serverID == focus }) { left.currentKey = draft.key }
        return left
    }

    /// 离开页面：还在识别的照片等不到结果，不留
    func suspend() {
        shown = false
        let keep = !settled && pending > 0
        reader?.cancel(); reader = nil
        readerUndo?(); readerUndo = nil
        if keep { Self.unsaved[sessionID] = self }
    }

    func settle() {
        settled = true
        Self.unsaved[sessionID] = nil
    }

    var list: [WrittenDraft] { WrittenDraft.inOrder(drafts, photos: photos) }
    var added: [WrittenDraft] { list.filter { !$0.isBlank && $0.serverID == nil } }
    /// 清空了的已存题目也算改过，保存时会提示补题干
    var edits: [WrittenDraft] { drafts.filter { draft in draft.serverID.map { savedContent[$0] != draft.input } ?? false } }
    var pending: Int { added.count + edits.count + removed.count }
    var reading: Bool { photos.contains(where: \.reading) }
    var checking: Bool { !photos.isEmpty }
    var photo: WrittenPhoto? { photos.first { $0.id == photoID } ?? photos.first }

    func change(_ draft: WrittenDraft) {
        guard let at = drafts.firstIndex(where: { $0.key == draft.key }) else { return }
        drafts[at] = drafts[at].edited(to: draft)
    }

    func add(_ draft: WrittenDraft) {
        drafts.append(draft)
        currentKey = draft.key
    }

    func addNext() {
        let list = self.list
        if let blank = list.first(where: \.isBlank) { currentKey = blank.key }
        else { add(.blank((list.first { $0.key == currentKey } ?? list.first)?.type ?? .single)) }
    }

    func remove(_ draft: WrittenDraft) {
        let list = self.list
        let at = list.firstIndex(of: draft) ?? 0
        let rest = drafts.filter { $0.key != draft.key }
        let next = !rest.isEmpty || checking ? rest : [.blank(draft.type)]
        if let id = draft.serverID { removed.append(id) }
        drafts = next
        let neighbour = at + 1 < list.count ? list[at + 1] : at > 0 ? list[at - 1] : next.first
        if let neighbour { currentKey = neighbour.key }
    }

    func dropPhoto(_ id: String) {
        let at = photos.firstIndex { $0.id == id } ?? 0
        photos.removeAll { $0.id == id }
        images[id] = nil
        photoID = at < photos.count ? photos[at].id : photos.last?.id
        if photos.isEmpty && drafts.isEmpty { drafts = [.blank()] }
    }

    func loadPrice(_ api: any APIClient) async {
        if let price = try? await api.send(WrittenAPI.featurePrice("written_import")) { priceLabel = "笔试题提取 " + price.label }
    }

    func read(_ chosen: [URL], retry: String?, api: any APIClient, notice: @escaping @MainActor (String) -> Void) {
        // 一次只认一批：两批同时识别时，离开页面只能撤回后一批
        guard !reading else { return }
        let usable = chosen.filter { ["png", "jpg", "jpeg", "webp"].contains($0.pathExtension.lowercased()) }
        if usable.count < chosen.count { notice("仅支持 PNG、JPG 和 WebP 格式的照片") }
        guard !usable.isEmpty else { return }
        if retry == nil && usable.count > Self.maxPhotos { notice("一次最多上传 \(Self.maxPhotos) 张照片，已选取前 \(Self.maxPhotos) 张") }
        let batch = usable.prefix(retry == nil ? Self.maxPhotos : 1).map(WrittenPhoto.init)
        for item in batch { images[item.id] = NSImage(contentsOf: item.url) }
        let before = photos
        drafts.removeAll { $0.serverID == nil && $0.photo == nil && $0.isBlank }
        if let retry { photos = before.map { $0.id == retry ? batch[0] : $0 } } else { photos = before + batch }
        photoID = batch[0].id
        readerUndo = { [weak self] in self?.undo(batch, retry: retry, before: before) }
        let urls = batch.map(\.url)
        reader = Task {
            do {
                let encoded = try await Task.detached { try urls.map(WrittenImage.encode) }.value
                if Task.isCancelled { return }
                let result = try await api.send(WrittenAPI.extract(sessionID, images: encoded))
                if Task.isCancelled { return }
                apply(result, batch: batch)
            } catch {
                if Task.isCancelled { return }
                if case APIError.server(_, "INTERVIEW_QUESTIONS_NOT_FOUND") = error {
                    finish(batch, reasons: [:])
                } else {
                    // 识别没有完成：回到上传之前
                    notice(error is WrittenImage.Unreadable ? "照片无法读取，请更换后重新上传。" : WrittenErrors.message(error))
                    undo(batch, retry: retry, before: before)
                }
            }
            readerUndo = nil
        }
    }

    private func apply(_ result: JSONValue, batch: [WrittenPhoto]) {
        let read = (result["questions"]?.items ?? []).map { question -> WrittenDraft in
            let number = question["photo"]?.integer ?? 1
            return .read(question, photo: batch[max(1, min(number, batch.count)) - 1].id)
        }
        var reasons: [String: String] = [:]
        for item in result["unread_photos"]?.items ?? [] {
            let number = item["photo"]?.integer ?? 0
            if number >= 1 && number <= batch.count { reasons[batch[number - 1].id] = item.text("reason") }
        }
        drafts += read
        finish(batch, reasons: reasons)
    }

    private func finish(_ batch: [WrittenPhoto], reasons: [String: String]) {
        for at in photos.indices where batch.contains(where: { $0.id == photos[at].id }) {
            photos[at].reading = false
            photos[at].reason = reasons[photos[at].id] ?? (drafts.contains { $0.photo == photos[at].id } ? nil : "no_question")
        }
    }

    private func undo(_ batch: [WrittenPhoto], retry: String?, before: [WrittenPhoto]) {
        let ids = Set(batch.map(\.id))
        let old = before.first { $0.id == retry }
        photos = photos.flatMap { item in ids.contains(item.id) ? [old].compactMap { $0 } : [item] }
        photoID = retry ?? before.first?.id
        if drafts.isEmpty && before.isEmpty { drafts = [.blank()] }
    }

    /// 存好了返回 true。
    func save(_ api: any APIClient, notice: (String) -> Void) async -> Bool {
        guard !saving, !reading else { return false }
        let list = self.list, added = self.added, edits = self.edits
        func number(_ draft: WrittenDraft) -> Int { (list.firstIndex { $0.key == draft.key } ?? 0) + 1 }
        if let nameless = (added + edits).first(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            leaving = false
            if let photo = nameless.photo { photoID = photo } else { currentKey = nameless.key }
            notice("第 \(number(nameless)) 题还没有填写题干")
            return false
        }
        saving = true; defer { saving = false }
        do {
            let fresh = try await api.send(WrittenAPI.session(sessionID))
            var now: [String: JSONValue] = [:]
            for draft in WrittenTest(session: nil, detail: fresh).questions.map(WrittenDraft.saved) { if let id = draft.serverID { now[id] = draft.input } }
            let clash = edits.first { draft in
                guard let id = draft.serverID, let theirs = now[id] else { return false }
                return theirs != savedContent[id] && theirs != draft.input && theirs != warned[id]
            }
            if let clash, let id = clash.serverID {
                warned[id] = now[id]
                leaving = false
                currentKey = clash.key
                notice("第 \(number(clash)) 题已在其他页面修改，再次保存将以当前内容为准")
                return false
            }
            // 题目在别处被整份改写时编号会变：改过的内容当作新题保存，不丢
            let keys = Set((added + edits).map(\.key))
            let items = list.filter { keys.contains($0.key) }.map { draft -> JSONValue in
                var next = draft
                if let id = next.serverID, now[id] == nil { next.serverID = nil }
                return next.input
            }
            let gone = removed.filter { now[$0] != nil }
            if !items.isEmpty || !gone.isEmpty {
                let lock = fresh["session"]?["lock_version"]?.integer ?? 1
                try await api.send(WrittenAPI.save(sessionID, questions: items, baseLockVersion: lock, deleted: gone))
            }
            leaving = false
            settle()
            return true
        } catch {
            notice(WrittenErrors.message(error))
            leaving = false
            return false
        }
    }
}

/// 上传前把大照片压小（Web `lib/uploads/compress.ts` 的 `compressImage`）：长边 2560、JPEG 0.86，没小两成就用原文件。
private enum WrittenImage {
    struct Unreadable: Error {}

    static func encode(_ url: URL) throws -> JSONValue {
        guard let data = try? Data(contentsOf: url), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { throw Unreadable() }
        let type = ["png": "image/png", "webp": "image/webp"][url.pathExtension.lowercased()] ?? "image/jpeg"
        let side = max(properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0)
        func payload(_ data: Data, _ type: String) -> JSONValue { .object(["base64": .string(data.base64EncodedString()), "content_type": .string(type)]) }
        if data.count < 3 * 1024 * 1024 / 2 && side <= 2560 { return payload(data, type) }
        guard let small = jpeg(source, side: min(side, 2560)), Double(small.count) <= Double(data.count) * 0.8 else { return payload(data, type) }
        return payload(small, "image/jpeg")
    }

    private static func jpeg(_ source: CGImageSource, side: Int) -> Data? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: side]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(frame)
        context.draw(image, in: frame)
        let output = NSMutableData()
        guard let flat = context.makeImage(), let target = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, flat, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        return CGImageDestinationFinalize(target) ? output as Data : nil
    }
}
