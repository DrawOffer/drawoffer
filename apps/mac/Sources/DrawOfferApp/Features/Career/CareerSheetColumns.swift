import DrawOfferCore
import SwiftUI

/// 题单里点开的东西；弹窗和跳转在 `CareerApplicationDetailView`。
enum CareerSheetOpen {
    case practice([MockPracticeItem]), practiceQuestions(JSONValue, [CareerRound.ReviewedQuestion])
    case review(JSONValue), record(JSONValue), written(JSONValue), writtenReview(JSONValue), files(JSONValue), session(JSONValue)
    /// 公司笔试题；nil 先看投递的这家
    case bank(String?)
    case guide, note(String), notes, graph, poolJob(String), pool, job
    case resume(String), importResume, createResume, delivery, offer, application(String), board
}

/// 一张纸面分三到四栏（Web `SheetColumns.tsx` + `applicationSheet.css`）。放哪几栏由 `CareerScene.columns` 定，这里只管每栏长什么样。
struct CareerSheetPaper: View {
    let keys: [CareerScene.Column]
    let context: CareerSheetContext
    /// 纸面有多宽：窄于 980 时改成两栏、自动高。
    let width: CGFloat
    let open: (CareerSheetOpen) -> Void

    static let height: CGFloat = 484

    var body: some View {
        let narrow = width <= 980
        Group {
            if narrow { stacked } else { row(Array(keys.enumerated()), ratios: keys.count == 4 ? [416, 198, 244, 229] : [472, 346, 269]).frame(height: Self.height) }
        }
        .background(Color(hex: 0xFAF9F5), in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(V3.line))
        .background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFAF9F5)).shadow(color: Color(red: 60 / 255, green: 50 / 255, blue: 30 / 255).opacity(0.14), radius: 20, y: 10))
    }

    /// 几栏并排，按比例分宽，中间一条竖线。
    private func row(_ items: [(offset: Int, element: CareerScene.Column)], ratios: [CGFloat], fixed: Bool = true) -> some View {
        let all = ratios.prefix(items.count).reduce(0, +)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(items, id: \.element) { index, key in
                let at = items.firstIndex { $0.element == key } ?? 0
                column(key, wide: index == 0, fixed: fixed)
                    .padding(.top, 35).padding(.bottom, 32).padding(.leading, at == 0 ? 43 : 28).padding(.trailing, at == items.count - 1 ? 43 : 28)
                    .frame(width: width * (ratios.indices.contains(at) ? ratios[at] : 1) / max(1, all), alignment: .topLeading)
                    .frame(maxHeight: fixed ? .infinity : nil, alignment: .top)
                    .overlay(alignment: .leading) { if at > 0 { Rectangle().fill(V3.line).frame(width: 1).padding(.top, 47).padding(.bottom, 33) } }
            }
        }
    }

    private var stacked: some View {
        let items = Array(keys.enumerated())
        let line = Rectangle().fill(V3.line).frame(height: 1)
        return VStack(spacing: 0) {
            if keys.count == 4 {
                row(Array(items.prefix(2)), ratios: [1, 1], fixed: false); line; row(Array(items.suffix(2)), ratios: [1, 1], fixed: false)
            } else {
                row(Array(items.prefix(1)), ratios: [1], fixed: false); line; row(Array(items.dropFirst()), ratios: [1, 1], fixed: false)
            }
        }
    }

    @ViewBuilder private func column(_ key: CareerScene.Column, wide: Bool, fixed: Bool) -> some View {
        let c = context, study = c.data.study
        switch key {
        case .missed: missed(fixed)
        case .weak: weak(fixed)
        case .notes: if let notes = study?.notes { self.notes(notes, fixed) }
        case .asked: if let asked = study?.asked { self.asked(asked, wide: wide, fixed) }
        case .stages: if let asked = study?.asked { stages(asked, fixed) }
        case .requirements: if let requirements = study?.requirements { self.requirements(requirements, wide: wide, fixed) }
        case .skills: if let requirements = study?.requirements { skills(requirements, fixed) }
        case .resumes: resumes(fixed)
        case .resume:
            let id = c.application.display("resume_id")
            resumeSheet(c.data.resumes?.first ?? .init(id: id, title: c.application.text("resume_title_snapshot"), match: nil), title: "投递简历", links: id.isEmpty ? [] : [("查看投递简历", .resume(id))], fixed)
        case .fit:
            if let fit = c.data.resumes?.first {
                SheetColumn(icon: "icon-resume", title: "简历对照", aside: fit.score, links: [("查看投递简历", .resume(fit.id))], fixed: fixed, open: open) { FitList(fit: fit) }
            }
        case .job: job(fixed)
        case .delivery: facts("icon-plane", "投递信息", c.delivery, links: [("修改投递信息", .delivery)], fixed)
        case .similar:
            SheetColumn(icon: "icon-role", title: "相似岗位", links: [("查看更多岗位", .pool)], fixed: fixed, open: open) {
                SheetRows(pitch: 84, rows: c.data.similar.prefix(3).map { job in
                    .init(id: job.id, title: job.title, note: joined([job.company.name, job.locations.cities.first, job.salaryText]), action: { open(.poolJob(job.id)) })
                })
            }
        case .arrange:
            if let session = c.session {
                let resume = c.application.display("resume_id")
                facts("icon-clock", c.arrangeTitle, c.arrange, links: [!resume.isEmpty && !keys.contains(.fit) ? ("查看投递简历", .resume(resume)) : ("修改\(c.arrangeTitle)", .session(session))], fixed)
            }
        case .files:
            if let session = c.session { facts("icon-folder", CareerScene.isShort(c.station) ? "\(c.station.short)资料" : "面试资料", c.files, links: [("查看全部资料", .files(session))], fixed) }
        case .types: types(fixed)
        case .personality: personality(fixed)
        case .ready:
            SheetColumn(icon: "icon-laptop", title: "作答前准备", fixed: fixed, open: open) {
                SheetRows(pitch: 66, rows: [.init(id: "net", title: "电脑和稳定的网络", note: "提前确认测评页面可以打开"), .init(id: "paper", title: "草稿纸和笔", note: "计算和画图时使用"),
                                            .init(id: "camera", title: "摄像头", note: "部分测评需要全程开启"), .init(id: "time", title: "完整的作答时间", note: "开始后通常不能暂停")])
            }
        case .written: written(fixed)
        case .companyExam: if let company = c.data.written?.company { exam(company, fixed) }
        case .otherExams: if let sheet = c.data.written { others(sheet, fixed) }
        case .points: points(fixed)
        case .record: record(fixed)
        case .review: review(fixed)
        case .rounds: rounds(fixed)
        case .answered: answered(fixed)
        case .offer: if let pay = c.pay { offer(pay, fixed) }
        case .work: facts("icon-company", "工作安排", c.work, links: [], fixed)
        case .confirm:
            let missing = OfferPay.missing(c.application)
            SheetColumn(icon: "icon-answer", title: "待确认", links: [], fixed: fixed, open: open) { SheetRows(pitch: missing.count <= 4 ? 66 : 34, rows: missing.map { .init(id: $0, title: $0) }) }
        case .others:
            SheetColumn(icon: "icon-role", title: "其他进行中的投递", links: [("查看投递看板", .board)], fixed: fixed, open: open) {
                SheetRows(pitch: 84, rows: c.others.prefix(3).map { app in
                    .init(id: app.display("id"), title: app.text("company_name_snapshot"), note: CareerSheetContext.otherNote(app, now: c.now), action: { open(.application(app.display("id"))) })
                })
            }
        }
    }

    // MARK: 考点和面经

    private func missed(_ fixed: Bool) -> some View {
        let previous = context.previousMissed, questions = previous?.questions ?? [], shown = Array(questions.prefix(2))
        let name = previous.map { CareerScene.isShort($0.station) ? $0.station.short : "上一轮" } ?? "上一轮", session = previous?.session ?? .null
        return SheetColumn(icon: "icon-answer", title: "\(name)未答好", asideLink: questions.count > shown.count ? ("全部 \(questions.count)", .review(session)) : nil,
                           links: [("练习这 \(shown.count) 题", .practiceQuestions(session, shown))], fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, question in
                    if index > 0 { Rectangle().fill(V3.line).frame(height: 1).padding(.vertical, 18) }
                    let size: CGFloat = index == 0 ? 24 : 20, line: CGFloat = index == 0 ? 32 : 28
                    Text(question.title).font(V3.serif(size)).lineHeight(size, line, .serif).lineLimit(index == 0 ? 2 : 1).help(question.title)
                    if let text = question.line { CareerMarkedText(text: text, words: question.words, lines: index == 0 ? 2 : 1).padding(.top, index == 0 ? 10 : 8) }
                    SheetDot(bad: question.outcome == "missed", text: joined([label(question.verdict), question.follows > 0 ? "追问 \(question.follows) 次" : nil])).padding(.top, 7)
                }
            }
        }
    }

    private func weak(_ fixed: Bool) -> some View {
        let all = context.data.weak, shown = Array(all.prefix(3))
        return SheetColumn(icon: "icon-target", title: "薄弱考点", asideLink: all.count > shown.count ? ("全部 \(all.count)", .graph) : nil,
                           links: [("练习这 \(shown.count) 个考点", .practice(shown.map { .topic($0.topic.label, "retest") }))], fixed: fixed, open: open) {
            SheetRows(pitch: 84, rows: shown.map { item in
                .init(id: item.id, title: item.topic.label, note: joined([item.unmastered ? "未掌握" : "待加强", item.asked > 0 ? "考察 \(item.asked) 次" : nil]), dot: item.unmastered ? .bad : .weak)
            })
        }
    }

    private func notes(_ notes: StudySheet.Notes, _ fixed: Bool) -> some View {
        let shown = Array(notes.items.prefix(3))
        return SheetColumn(icon: "icon-book", title: context.notesTitle, asideLink: notes.total > shown.count ? ("全部 \(notes.total)", .notes) : nil,
                           links: [("练习这 \(shown.count) 题", .practice(shown.map { .note($0.question) }))], fixed: fixed, open: open) {
            SheetRows(pitch: 84, strong: false, rows: shown.enumerated().map { index, item in
                .init(id: "\(item.noteId)-\(index)", title: item.question, note: joined([item.companyName, item.roundLabel, month(item.interviewDate)]), action: { open(.note(item.noteId)) })
            })
        }
    }

    private func asked(_ asked: StudySheet.Asked, wide: Bool, _ fixed: Bool) -> some View {
        let shown = Array(asked.points.prefix(wide ? 5 : 4)), company = asked.scope == .company, bar: CGFloat = wide ? 220 : 90
        return SheetColumn(icon: company ? "icon-company" : "icon-role", title: company ? "\(asked.name)常考" : "\(asked.name)面试常考",
                           links: [("练习这 \(shown.count) 个考点", .practice(shown.map { .topic($0.name, "asked") }))], fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.node) { index, point in
                    let ratio = asked.total > 0 ? Double(point.count) / Double(asked.total) : 0
                    let art = InkFigure(art: CareerInk.art("ask \(bar) \(ratio) \(index)") { CareerInk.askBar(bar, ratio, index) }, width: bar, height: 10)
                    let count = Text("\(point.count)/\(asked.total) 场").font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize()
                    let name = Text(point.name).font(V3.sans(14, weight: .medium)).lineLimit(1).help(point.name)
                    if wide {
                        HStack(spacing: 12) { name.frame(width: 95, alignment: .leading); art; Spacer(minLength: 0); count }.frame(height: 22).frame(height: 52, alignment: .top)
                    } else {
                        VStack(alignment: .leading, spacing: 4) { name.frame(height: 22); HStack(spacing: 12) { art; Spacer(minLength: 0); count }.frame(height: 18) }.frame(height: 63, alignment: .top)
                    }
                }
            }
        }
    }

    private func stages(_ asked: StudySheet.Asked, _ fixed: Bool) -> some View {
        let early = asked.stages.first { $0.stage == .early }?.points ?? [], names: [StudyRound: String] = [.early: "前两轮", .late: "后几轮", .hr: "HR 面"]
        return SheetColumn(icon: asked.scope == .company ? "icon-company" : "icon-role", title: "\(asked.name)各轮常考",
                           links: early.isEmpty ? [] : [("练习前两轮常考", .practice(early.map { .topic($0.name, "asked") }))], fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 9) {
                CareerArt("rounds", width: 400, height: 110).padding(.top, 1)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(asked.stages, id: \.stage) { stage in
                        VStack(spacing: 0) {
                            Text(names[stage.stage] ?? "").font(V3.sans(14, weight: .medium)).frame(height: 22)
                            Text("\(stage.total) 场").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18).padding(.bottom, 10)
                            ForEach(Array((stage.points.isEmpty ? stage.questions : stage.points.map(\.name)).prefix(3)), id: \.self) { name in
                                Text(name).font(V3.sans(14)).lineLimit(1).frame(height: 30).help(name)
                            }
                        }.padding(.horizontal, 4).frame(maxWidth: .infinity)
                    }
                }.frame(maxWidth: 402)
            }
        }
    }

    /// 岗位要求的原文；考点另放一栏时，练习从那一栏开始，这里打开岗位描述。
    private func requirements(_ value: StudySheet.Requirements, wide: Bool, _ fixed: Bool) -> some View {
        let practice = Array(value.points.prefix(CareerPractice.most)), beside = keys.contains(.skills), size: CGFloat = wide ? 16 : 14
        let links: [SheetLink] = !beside ? [("练习这 \(practice.count) 个考点", .practice(practice.map { .topic($0, "required") }))]
            : context.application.display("job_description_id").isEmpty ? [] : [("查看岗位描述", .job)]
        return SheetColumn(icon: "icon-role", title: beside ? "岗位要求" : "岗位要求考点", aside: beside ? nil : "\(value.total) 个考点", links: links, fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(value.lines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { Rectangle().fill(V3.line).frame(height: 1).padding(.top, 20).padding(.bottom, 21) }
                    CareerMarkedText(text: line.text, words: line.marks, size: size, height: 24, serif: true, color: V3.txt, lines: 1, ink: 24, shift: 3)
                }
            }.padding(.top, 7)
        }
    }

    private func skills(_ value: StudySheet.Requirements, _ fixed: Bool) -> some View {
        // 笔试前叫技能，面试前叫考点
        let names = Array(value.points.prefix(CareerPractice.most)), exam = context.scene.kind == .written
        return SheetColumn(icon: keys.contains(.requirements) ? "icon-target" : "icon-role", title: exam ? "岗位要求技能" : "岗位要求考点", aside: exam ? nil : "\(value.total) 个考点",
                           links: [("练习这 \(names.count) \(exam ? "项技能" : "个考点")", .practice(names.map { .topic($0, "required") }))], fixed: fixed, open: open) {
            SheetRows(pitch: 54, rows: names.map { .init(id: $0, title: $0) })
        }
    }

    // MARK: 简历、岗位和投递信息

    /// 一份简历：左边简历图，右边和岗位要求逐条对照。
    private func resumeSheet(_ fit: CareerSheetData.Fit, title: String, links: [SheetLink], _ fixed: Bool) -> some View {
        SheetColumn(icon: "icon-resume", title: title, aside: fit.score, links: links, bodyTop: 12, fixed: fixed, open: open) {
            HStack(alignment: .top, spacing: 29) {
                VStack(spacing: 10) {
                    CareerArt("resume-big-" + Self.level(fit), width: 178, height: 236)
                    Text(fit.title).font(V3.sans(14, weight: .medium)).lineLimit(1).frame(width: 178, height: 22).help(fit.title)
                }
                FitList(fit: fit).padding(.top, 11).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private static func level(_ fit: CareerSheetData.Fit) -> String { fit.match?.score.map { $0 >= 75 ? "most" : $0 >= 55 ? "some" : "few" } ?? "few" }

    @ViewBuilder private func resumes(_ fixed: Bool) -> some View {
        let fits = context.data.resumes ?? []
        if fits.isEmpty {
            let points = Array((context.data.study?.requirements?.points ?? []).prefix(6))
            SheetColumn(icon: "icon-resume", title: "投递简历", links: [("上传简历", .importResume), ("新建简历", .createResume)], bodyTop: 12, fixed: fixed, open: open) {
                HStack(alignment: .top, spacing: 29) {
                    Button { open(.importResume) } label: { CareerArt("resume-none", width: 178, height: 236).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("上传简历")
                    if !points.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("岗位要求").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18)
                            ForEach(points, id: \.self) { Text($0).font(V3.sans(14)).lineLimit(1).frame(height: 24).frame(height: 36, alignment: .top) }
                        }.padding(.top, 9)
                    }
                }
            }
        } else if fits.count == 1 {
            resumeSheet(fits[0], title: "投递简历", links: [("修改\(fits[0].title)", .resume(fits[0].id))], fixed)
        } else {
            SheetColumn(icon: "icon-resume", title: "选择投递简历", links: [("修改\(fits[0].title)", .resume(fits[0].id))], fixed: fixed, open: open) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(fits.prefix(3).enumerated()), id: \.element.id) { index, fit in resumeCard(fit, best: index == 0 && fit.match?.score != nil).frame(maxWidth: .infinity) }
                }.frame(maxWidth: 402)
            }
        }
    }

    private func resumeCard(_ fit: CareerSheetData.Fit, best: Bool) -> some View {
        let missing = fit.match?.missing ?? [], shown = missing.count > 3 ? Array(missing.prefix(2)) : missing
        return VStack(spacing: 0) {
            HoverRegion { hovering in
                Button { open(.resume(fit.id)) } label: {
                    VStack(spacing: 0) {
                        CareerArt("resume-" + Self.level(fit), width: 92, height: 110)
                            .overlay(alignment: .topLeading) { if best { CareerArt("clip", width: 24, height: 42).offset(x: 8, y: -8).accessibilityLabel("推荐") } }
                        Text(fit.title).font(V3.sans(14, weight: .medium)).foregroundStyle(hovering ? V3.link : V3.txt).lineLimit(1).frame(height: 22).padding(.top, 14)
                        if let score = fit.score { Text(score).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(fit.title)
            }
            if !shown.isEmpty { Text("未写明").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18).padding(.top, 10) }
            ForEach(shown + (missing.count > shown.count ? ["另有 \(missing.count - shown.count) 项"] : []), id: \.self) { Text($0).font(V3.sans(14)).foregroundStyle(V3.sub).lineLimit(1).frame(height: 24).help($0) }
        }.padding(.horizontal, 6)
    }

    private func job(_ fixed: Bool) -> some View {
        let sections = Array(context.job.prefix(3)), lines = sections.count == 1 ? 10 : sections.count == 2 ? 4 : 2
        return SheetColumn(icon: "icon-role", title: "岗位描述", links: context.application.display("job_description_id").isEmpty ? [] : [("查看岗位描述", .job)], fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18)
                        Text(item.body).font(V3.sans(14)).lineHeight(14, 22).lineLimit(lines).help(item.body)
                    }.frame(minHeight: sections.count == 2 ? 130 : 88, alignment: .top)
                }
            }
        }
    }

    private func facts(_ icon: String, _ title: String, _ rows: [CareerSheetContext.Row], links: [SheetLink], _ fixed: Bool) -> some View {
        SheetColumn(icon: icon, title: title, links: links, fixed: fixed, open: open) {
            SheetRows(pitch: rows.count <= 3 ? 84 : rows.count == 4 ? 66 : 54, rows: rows.map { .init(id: $0.id, title: $0.title, note: $0.note) })
        }
    }

    // MARK: 测评

    private func types(_ fixed: Bool) -> some View {
        SheetColumn(icon: "icon-test", title: "行测常见题型", links: [("阅读测评经验介绍", .guide)], fixed: fixed, open: open) {
            LazyVGrid(columns: [GridItem(.fixed(188), spacing: 24, alignment: .leading), GridItem(.fixed(188), alignment: .leading)], alignment: .leading, spacing: 12) {
                type("图形推理", "观察位置、数量和对称", "ex-shape") { EmptyView() }
                type("数量关系", "先看相邻两个数的差", "ex-number") {
                    ForEach(Array(["+4", "+6", "+8"].enumerated()), id: \.offset) { Text($1).font(V3.sans(12)).foregroundStyle(V3.fnt).position(x: 33 + CGFloat($0) * 40, y: 14) }
                    ForEach(Array(["2", "6", "12", "20"].enumerated()), id: \.offset) { Text($1).font(V3.serif(20)).position(x: 13 + CGFloat($0) * 40, y: 56) }
                    Text("?").font(V3.serif(20)).foregroundStyle(SketchTone.accent.color).position(x: 173, y: 56)
                }
                type("资料分析", "先读题，再找对应的数据", "ex-chart") { EmptyView() }
                type("言语理解", "留意前后搭配的关联词", "ex-word") {
                    Text("他不仅写得好，").font(V3.sans(14)).fixedSize().offset(y: 14)
                    Text("讲得也好。").font(V3.sans(14)).fixedSize().offset(x: 48, y: 45)
                }
            }
        }
    }
    private func type<Words: View>(_ name: String, _ hint: String, _ art: String, @ViewBuilder words: () -> Words) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) { CareerArt(art, width: 188, height: 76); words() }.frame(width: 188, height: 76, alignment: .topLeading).padding(.bottom, 6).accessibilityHidden(true)
            Text(name).font(V3.sans(14, weight: .medium)).frame(height: 22)
            Text(hint).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 20)
        }
    }

    private func personality(_ fixed: Bool) -> some View {
        SheetColumn(icon: "icon-face", title: "性格测试", fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                Text("我习惯提前做好计划").font(V3.serif(20)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 28)
                VStack(spacing: 6) {
                    CareerArt("ex-scale", width: 290, height: 40)
                    HStack { Text("非常不符合"); Spacer(); Text("非常符合") }.font(V3.sans(12)).foregroundStyle(V3.fnt).frame(width: 290, height: 18)
                }.padding(.top, 13).padding(.bottom, 32)
                SheetRows(pitch: 66, rows: [.init(id: "true", title: "按真实情况作答", note: "没有标准答案"), .init(id: "same", title: "前后回答保持一致", note: "相近的问题会重复出现")])
            }
        }
    }

    // MARK: 笔试

    @ViewBuilder private func written(_ fixed: Bool) -> some View {
        let test = context.test, questions = test.questions
        if questions.isEmpty || context.session == nil {
            picture("icon-exam", "笔试题", "scan-big", note: "填写题目或上传照片，记录笔试题", fixed)
        } else {
            let session = context.session ?? .null, tally = test.tally, judging = test.phase == .judging, reviewed = !judging && test.judged
            let wrong = questions.filter { $0.mark == .wrong }
            // 判完先列错题；没判过或全部答对时列作答过的题
            let shown = WrittenTest.pickTwo(reviewed && !wrong.isEmpty ? wrong : questions.filter { $0.mark != .blank } + questions.filter { $0.mark == .blank })
            let aside = judging ? test.state.map { "已判 \($0.done)/\($0.total) 题" } : reviewed && tally.judged > 0 ? "答对 \(tally.correct)/\(tally.judged) 题"
                : joined(["\(questions.count) 题", tally.blank > 0 ? "\(tally.blank) 题未作答" : nil])
            let links: [SheetLink] = judging ? [] : !reviewed ? [("查看和补充题目", .written(session))] : [(wrong.isEmpty ? "查看笔试复盘" : "查看 \(wrong.count) 道错题", .writtenReview(session))]
            SheetColumn(icon: reviewed ? "icon-review" : "icon-exam", title: reviewed ? "笔试复盘" : "笔试题", aside: aside, links: links, fixed: fixed, open: open) {
                VStack(alignment: .leading, spacing: 0) {
                    WrittenOverview(test: test)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(shown) { question in
                            let mistake = reviewed ? question.mistakeLine : nil
                            VerdictRow(no: question.no, title: question.stem, lines: 1, trailing: { Text(question.kind.name).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 28) }) {
                                if let mistake { CareerMarkedText(text: mistake.text, words: [mistake.key], lines: 1) }
                                else { Text(question.answerLine.map { "我的作答：\($0)" } ?? "未作答").font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).lineLimit(1) }
                            }
                        }
                    }.padding(.top, 36)
                }
            }
        }
    }

    /// 笔试前：这家公司考过的题。
    private func exam(_ company: WrittenSheet.Company, _ fixed: Bool) -> some View {
        SheetColumn(icon: "icon-exam", title: "\(company.name)笔试题", aside: joined([company.seasonLabel, "\(company.total) 题"]),
                    links: [(company.seasonCount > 1 ? "查看往年笔试题" : "查看全部 \(company.total) 题", .bank(nil))], fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                WrittenTypeCards(counts: company.types.filter { $0.type != nil }.map { ($0.kind, $0.count) }).padding(.top, 4)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(company.items.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text).font(V3.serif(20)).lineHeight(20, 28, .serif).lineLimit(2).help(item.text)
                            Text(joined([WrittenQuestion.Kind(item.type).name, company.seasonLabel])).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 20)
                        }
                    }
                }.padding(.top, 31)
            }
        }
    }

    /// 笔试前：同方向其他公司考过的题。
    private func others(_ sheet: WrittenSheet, _ fixed: Bool) -> some View {
        let named = sheet.direction != "其他"
        return SheetColumn(icon: "icon-book", title: named ? "\(sheet.direction)笔试题" : "其他公司笔试题",
                           links: [(named ? "查看更多\(sheet.direction)笔试题" : "查看更多笔试题", .bank(sheet.others.items.first?.companyName))], fixed: fixed, open: open) {
            SheetRows(pitch: 84, strong: false, rows: sheet.others.items.enumerated().map { index, item in
                .init(id: "\(index)", title: item.text, note: joined([item.companyName, WrittenQuestion.Kind(item.type).name, month(item.testDate)]), action: { open(.bank(item.companyName)) })
            })
        }
    }

    /// 笔试里答错的题考的知识点。
    private func points(_ fixed: Bool) -> some View {
        let all = context.test.points, shown = Array(all.prefix(3)), session = context.session ?? .null
        return SheetColumn(icon: "icon-target", title: "需要复习", asideLink: all.count > shown.count ? ("全部 \(all.count)", .writtenReview(session)) : nil,
                           links: [("练习这 \(shown.count) 个知识点", .practice(shown.map { .topic($0.name, "retest") }))], fixed: fixed, open: open) {
            SheetRows(pitch: 84, rows: shown.map { .init(id: $0.id, title: $0.name, note: joined([$0.place, $0.questions.first?.kind.name])) })
        }
    }

    // MARK: 记录、复盘和回顾

    private func picture(_ icon: String, _ title: String, _ art: String, note: String, width: CGFloat = 400, height: CGFloat = 212, _ fixed: Bool) -> some View {
        SheetColumn(icon: icon, title: title, note: note, bodyTop: 0, center: true, fixed: fixed, open: open) { CareerArt(art, width: width, height: height) }
    }

    @ViewBuilder private func record(_ fixed: Bool) -> some View {
        let name = CareerScene.isShort(context.station) ? context.station.short : "", title = name.isEmpty ? "面试记录" : "\(name)记录"
        switch context.scene.phase {
        case .importing(let step): picture("icon-mic", title, "trans-mid", note: step == .uploading ? "正在上传录音" : "正在整理面试记录", width: 410, fixed)
        case .transcribing: picture("icon-mic", title, "trans-mid", note: "正在转写录音", width: 410, fixed)
        case .transcriptionFailed: picture("icon-mic", title, "record-fail", note: "录音转写未完成", fixed)
        case .answersShort:
            let count = context.session?["review_progress"]?["short_answers"]?.integer ?? 0
            picture("icon-mic", title, "fail-short", note: count > 0 ? "\(count) 道题的回答只有一句话" : "回答过短，无法生成复盘", fixed)
        case .noQuestions: picture("icon-mic", title, "fail-noq", note: "记录中没有找到面试官的提问", fixed)
        case .ready:
            let questions = context.recorded
            SheetColumn(icon: "icon-mic", title: title, aside: "\(questions.count) 道题", links: context.session.map { [("查看全部问题", .record($0))] } ?? [], fixed: fixed, open: open) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(questions.prefix(5).enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: 0) {
                            Text("\(index + 1)").font(V3.serif(14)).frame(width: 28, height: 22, alignment: .leading)
                            Text(item.question).font(V3.sans(14)).lineHeight(14, 22).lineLimit(2).help(item.question)
                        }.frame(minHeight: 52, alignment: .top)
                    }
                }
            }
        default: picture("icon-mic", title, "record-big", note: name.isEmpty ? "导入录音或文字稿，生成复盘" : "导入录音或文字稿，生成\(name)复盘", fixed)
        }
    }

    @ViewBuilder private func review(_ fixed: Bool) -> some View {
        let session = context.session ?? .null, title = CareerScene.isShort(context.station) ? "\(context.station.short)复盘" : "面试复盘"
        if context.scene.phase == .reviewFailed {
            picture("icon-review", title, "bars-cut", note: "复盘生成中断", height: 110, fixed)
        } else if context.scene.phase == .reviewing {
            let items = CareerRound.progressItems(session)
            reviewing(title, items.isEmpty ? context.recorded.filter { $0.reply == nil }.enumerated().map { .init(id: String($0), no: $0 + 1, title: $1.question, verdict: .pending) } : items, fixed)
        } else {
            let questions = CareerRound.reviewedQuestions(session), weak = CareerRound.weakestFirst(questions), past = context.scene.kind == .pastRound
            let see: SheetLink = ("查看\(title)", .review(session))
            if questions.isEmpty {
                let report = session["review_report"] ?? .null
                let text = [report.text("summary"), session.text("review_summary")].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? "复盘已生成"
                SheetColumn(icon: "icon-review", title: title, links: [see], fixed: fixed, open: open) { Text(text).font(V3.sans(14)).lineHeight(14, 24).lineLimit(10) }
            } else {
                let shown = weak.prefix(2).sorted { $0.no < $1.no }
                SheetColumn(icon: "icon-review", title: title, aside: "\(questions.count - weak.count)/\(questions.count) 道答到位",
                            links: [past || shown.isEmpty ? see : ("练习这 \(shown.count) 题", .practiceQuestions(session, shown))], fixed: fixed, open: open) {
                    VStack(alignment: .leading, spacing: 0) {
                        QuestionBars(items: questions.map { .init(no: $0.no, score: $0.score.map(Double.init), verdict: $0.verdict) }).padding(.top, -3)
                        verdicts(shown, comment: !past).padding(.top, past ? 22 : 24)
                    }
                }
            }
        }
    }

    private func reviewing(_ title: String, _ items: [CareerRound.ProgressItem], _ fixed: Bool) -> some View {
        let writing = items.firstIndex { $0.verdict == .pending }, weak = items.filter(\.verdict.weak)
        // 先列没答好的，再列正在评价和接下来的
        let shown = Array((weak.prefix(2) + (writing.map { items[$0...].filter { $0.verdict == .pending } } ?? [])).prefix(3))
        return SheetColumn(icon: "icon-review", title: title, aside: "\(items.filter { $0.verdict != .pending }.count)/\(items.count) 道已评价", fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                QuestionBars(items: items.map { .init(no: $0.no, score: nil, verdict: $0.verdict) }, writing: writing, running: true).padding(.top, -3)
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(shown) { item in
                        let waiting = item.verdict == .pending && item.no - 1 != writing
                        VerdictRow(no: item.no, title: item.title, lines: 1, faint: waiting, trailing: {
                            if item.verdict == .pending { Text(waiting ? "待评价" : "评价中").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 28) }
                            else { SheetDot(bad: item.verdict == .missed, text: label(item.verdict)).frame(height: 28) }
                        }) { EmptyView() }
                    }
                }.padding(.top, 32)
            }
        }
    }

    private func verdicts(_ questions: [CareerRound.ReviewedQuestion], comment: Bool) -> some View {
        VStack(alignment: .leading, spacing: comment ? 16 : 24) {
            ForEach(questions) { question in
                VerdictRow(no: question.no, title: question.title, lines: comment ? 1 : 2, trailing: { SheetDot(bad: question.outcome == "missed", text: label(question.verdict)).frame(height: 28) }) {
                    if comment, let line = question.line { CareerMarkedText(text: line, words: question.words, lines: 1) }
                }
            }
        }.frame(maxWidth: 400)
    }

    private func rounds(_ fixed: Bool) -> some View {
        let tallies = Array(context.tallies.suffix(3)), unit = 240 / Double(max(1, tallies.map { $0.good + $0.weak }.max() ?? 1))
        let last = tallies.last { !$0.written }, session = CareerRound.live(last?.station.session)
        let weak = CareerRound.weakestFirst(CareerRound.reviewedQuestions(session)).prefix(2).sorted { $0.no < $1.no }
        let link: [SheetLink] = last.flatMap { last in session.map { [(CareerScene.isShort(last.station) ? "查看\(last.station.short)复盘" : "查看复盘", .review($0))] } } ?? []
        return SheetColumn(icon: "icon-review", title: "各轮回顾", links: link, fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 12) {
                    ForEach(Array(tallies.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 0) {
                            Text(CareerScene.name(item.station)).font(V3.sans(14, weight: .medium)).fixedSize().frame(minWidth: 48, alignment: .leading)
                            InkFigure(art: CareerInk.art("round \(item.good) \(item.weak) \(unit) \(index)") { CareerInk.roundStrip(good: item.good, weak: item.weak, unit: unit, seed: index) }, width: 246, height: 16)
                            Spacer(minLength: 0)
                            Text("\(item.good)/\(item.good + item.weak) \(item.written ? "题" : "道")").font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize()
                        }.frame(height: 22)
                    }
                }.frame(maxWidth: 400)
                verdicts(weak, comment: true).padding(.top, 44)
            }
        }
    }

    private func answered(_ fixed: Bool) -> some View {
        let good = context.answeredWell, shown = Array(good.prefix(3)), session = context.session ?? .null
        return SheetColumn(icon: "icon-answer", title: "答到位的问题", asideLink: good.count > shown.count ? ("全部 \(good.count)", .review(session)) : nil,
                           links: [("查看面试记录", .record(session))], fixed: fixed, open: open) {
            SheetRows(pitch: 84, strong: false, rows: shown.map { .init(id: $0.id, title: $0.title, note: joined(["第 \($0.no) 题", $0.follows > 0 ? "追问 \($0.follows) 次" : nil])) })
        }
    }

    // MARK: Offer

    private func offer(_ pay: OfferPay, _ fixed: Bool) -> some View {
        let top = max(1, pay.rows.compactMap(\.yuan).max() ?? 0), kind = context.scene.kind
        let spoken = kind == .offer ? OfferPay.oral(context.application)?.total : nil
        // 口头 Offer 的修改接口没有对桌面端开放，只能看
        let link: [SheetLink] = kind == .offer ? [("修改 Offer 内容", .offer)] : context.oral && kind == .pastOral ? [] : [("查看 Offer 内容", .offer)]
        return SheetColumn(icon: "icon-offer", title: "Offer 内容", aside: spoken.map { "口头 Offer \(OfferPay.totalText($0))" }, links: link, fixed: fixed, open: open) {
            VStack(alignment: .leading, spacing: 0) {
                Text(pay.headline).font(V3.serif(24)).lineHeight(24, 34, .serif).lineLimit(2).padding(.top, -3)
                if let note = pay.note { Text(note).font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18).padding(.top, 4) }
                VStack(spacing: 12) {
                    ForEach(Array(pay.rows.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 0) {
                            Text(item.name).font(V3.sans(14)).frame(width: 76, alignment: .leading)
                            if item.yuan != 0 {
                                let width = item.yuan.map { $0 / top * 226 }
                                InkFigure(art: CareerInk.art("pay \(width ?? -1) \(index) \(item.extra)") { CareerInk.payStrip(width, seed: index, extra: item.extra) }, width: 230, height: 16)
                            }
                            Spacer(minLength: 0)
                            Text(item.yuan.map { $0 == 0 ? "无" : OfferPay.wan($0) } ?? "待确认").font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize()
                        }.frame(height: 22)
                    }
                }.frame(maxWidth: 400).padding(.top, 23)
            }
        }
    }

    private func label(_ verdict: CareerVerdict) -> String { verdict == .missed ? "未达标" : "待加强" }
    private func month(_ date: String) -> String { Int(date.dropFirst(5).prefix(2)).map { "\($0) 月" } ?? date }
    private func joined(_ parts: [String?]) -> String { parts.compactMap { $0?.nonEmptyValue }.joined(separator: " · ") }
}

// MARK: - 版式

typealias SheetLink = (label: String, open: CareerSheetOpen)

/// 蓝色跳转：文字后跟「→」。
struct CareerBlueLink: View {
    let label: String
    let action: () -> Void
    @State private var hover = false
    init(_ label: String, action: @escaping () -> Void) { self.label = label; self.action = action }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { Text(label).underline(hover).lineLimit(1); Text("→") }.font(V3.sans(14, weight: .medium)).foregroundStyle(V3.link).frame(height: 20).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.pointingHandCursor().accessibilityLabel(label)
    }
}

/// 一栏：图标、标题（右边灰字或跳转）、内容、底部的跳转或一句话。
private struct SheetColumn<Content: View>: View {
    let icon: String, title: String
    var aside: String? = nil
    var asideLink: SheetLink? = nil
    var links: [SheetLink] = []
    var note: String? = nil
    var bodyTop: CGFloat = 16
    var center = false
    let fixed: Bool
    let open: (CareerSheetOpen) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CareerArt(icon, width: 64, height: 64).padding(.leading, -9)
            HStack(spacing: 12) {
                Text(title).font(V3.sans(16, weight: .medium)).lineLimit(1).help(title).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let aside { Text(aside).font(V3.sans(14)).foregroundStyle(V3.sub).fixedSize() }
                if let asideLink { CareerBlueLink(asideLink.label) { open(asideLink.open) }.fixedSize() }
            }.frame(height: 24).padding(.top, 9)
            // 内容放不下时只裁下边，笔迹和荧光笔可以画出两侧
            content().fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: fixed ? .infinity : nil, alignment: center ? .leading : .topLeading)
                .clipShape(BottomClip()).padding(.top, bodyTop).padding(.bottom, center ? 8 : 16)
            if let note { Text(note).font(V3.serif(20)).lineHeight(20, 28, .serif).fixedSize(horizontal: false, vertical: true).padding(.bottom, -3) }
            else if !links.isEmpty {
                HStack(spacing: 29) { ForEach(links, id: \.label) { link in CareerBlueLink(link.label) { open(link.open) } } }.frame(height: 22)
            }
        }.foregroundStyle(V3.txt)
    }
    private struct BottomClip: Shape { func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX - 20, y: rect.minY - 20, width: rect.width + 40, height: rect.height + 20)) } }
}

/// 上面一行内容、下面一行来源；strong 是考点、岗位这类名称，pitch 是行距。
private struct SheetRows: View {
    struct Row: Identifiable {
        enum Dot { case bad, weak }
        let id, title: String
        var note: String? = nil
        var dot: Dot? = nil
        var action: (() -> Void)? = nil
    }
    let pitch: CGFloat
    var strong = true
    let rows: [Row]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                HoverRegion { hovering in
                    let text = VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(V3.sans(14, weight: strong ? .medium : .regular)).foregroundStyle(hovering && row.action != nil ? V3.link : V3.txt).lineHeight(14, 22).lineLimit(strong ? 1 : 2)
                        if let note = row.note?.nonEmptyValue {
                            if let dot = row.dot { SheetDot(bad: dot == .bad, text: note).frame(height: 20) } else { Text(note).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 20) }
                        }
                    }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    if let action = row.action { Button(action: action) { text }.buttonStyle(.plain).pointingHandCursor() } else { text }
                }
                .help(row.title).frame(minHeight: pitch, alignment: .top)
            }
        }
    }
}

private struct SheetDot: View {
    let bad: Bool
    let text: String
    var body: some View {
        HStack(spacing: 6) { Circle().fill(bad ? V3.red : V3.orange).frame(width: 6, height: 6); Text(text).font(V3.sans(12)).foregroundStyle(V3.fnt) }.lineLimit(1).fixedSize().frame(height: 18)
    }
}

/// 题号、题目、右边的判定，下面一句讲评。
private struct VerdictRow<Trailing: View, Comment: View>: View {
    let no: Int
    let title: String
    let lines: Int
    var faint = false
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let comment: () -> Comment
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("\(no)").font(V3.serif(20)).frame(width: 28, height: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 16) {
                    Text(title).font(V3.serif(20)).lineHeight(20, 28, .serif).lineLimit(lines).help(title).frame(maxWidth: .infinity, alignment: .leading)
                    trailing().fixedSize()
                }
                comment()
            }
        }.foregroundStyle(faint ? V3.fnt : V3.txt)
    }
}

/// 逐题的柱子和题号；没答好的题号写深。
private struct QuestionBars: View {
    struct Item { let no: Int; let score: Double?; let verdict: CareerVerdict }
    let items: [Item]
    var writing: Int? = nil
    var running = false
    var body: some View {
        let centers = CareerInk.barCenters(items.count)
        let key = "bars " + items.map { "\($0.score ?? -1)\($0.verdict)" }.joined(separator: ",")
        VStack(alignment: .leading, spacing: 4) {
            InkFigure(art: CareerInk.art(key) { CareerInk.bars(items.map { ($0.score, $0.verdict) }) }, width: CareerInk.barsWidth, height: CareerInk.barsHeight)
                .overlay(alignment: .topLeading) { if let writing { CareerArt("pencil", width: 44, height: 50).offset(x: centers[writing] - 6, y: 20) } }
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    Text("\(item.no)").font(V3.sans(12)).foregroundStyle((running ? item.verdict != .pending : item.verdict.weak) ? V3.txt : V3.fnt).fixedSize().position(x: centers[index], y: 9)
                }
            }.frame(width: CareerInk.barsWidth, height: 18)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(items.count) 道题，\(items.filter(\.verdict.weak).count) 道未答好")
    }
}

/// 和岗位要求逐条对照：写明的打勾，没写明的画圈。
private struct FitList: View {
    let fit: CareerSheetData.Fit
    var body: some View {
        let covered = fit.match?.covered ?? [], missing = fit.match?.missing ?? [], limit = 6
        // 缺的至少留两行，看得出还差什么
        let kept = Array(covered.prefix(max(limit - missing.count, limit - 2)))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(kept, id: \.self) { row($0, done: true) }
            ForEach(Array(missing.prefix(limit - kept.count)), id: \.self) { row($0, done: false) }
        }.padding(.top, -2)
    }
    private func row(_ name: String, done: Bool) -> some View {
        HStack(spacing: 0) {
            CareerArt(done ? "mark-check" : "mark-ring", width: 26, height: 24).padding(.trailing, 10)
            Text(name).font(V3.sans(14)).lineLimit(1).help(name)
            Spacer(minLength: 8)
            if !done { Text("未写明").font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize() }
        }.frame(height: 24).frame(height: 36, alignment: .top).accessibilityElement(children: .ignore).accessibilityLabel(name + (done ? "，已写明" : "，未写明"))
    }
}

// MARK: - 练习

/// 从投递详情带题去模拟面试（Web `practicePlan.ts`）。
enum CareerPractice {
    static let most = 5
    /// 没答好的题：最后一问的原话加没说到的点，带着上次的场次和题号，复盘时好比较。
    static func item(_ question: CareerRound.ReviewedQuestion, session: String) -> MockPracticeItem {
        let reached = question.level.map { $0 <= 0 ? "没到「了解」" : "答到「\(MockRV.levelLabel($0))」" } ?? "没记下回答", gaps = question.gaps
        return MockPracticeItem(label: String(question.title.prefix(120)), question: String(question.ask.prefix(500)), signals: gaps.prefix(5).map { String($0.prefix(300)) }, note: question.line,
                                last: [reached, question.line].compactMap { $0 }.joined(separator: "，"),
                                goal: ["答到「\(MockRV.levelLabel(question.expected))」", gaps.isEmpty ? nil : "把\(gaps.prefix(2).joined(separator: "和"))讲清楚"].compactMap { $0 }.joined(separator: "，"),
                                source: "real:\(session):\(question.id)")
    }
}
extension MockPracticeItem {
    /// 只给考点，题目由面试官出。
    static func topic(_ name: String, _ basis: String) -> MockPracticeItem { .init(label: String(name.prefix(120)), question: "", signals: [], last: "", goal: "", basis: basis) }
    /// 照面经里的原题问。
    static func note(_ question: String) -> MockPracticeItem { .init(label: String(question.prefix(120)), question: String(question.prefix(500)), signals: [], last: "", goal: "", basis: "note") }
}
