import DrawOfferCore
import SwiftUI

/// 账号页左侧的工牌（Figma 01 页 417:549；Web `badgeArt.ts`）：挂绳、牌面、头像框和底部的方案色带。268×462，坐标与 Web 一致。
enum AccountBadgeArt {
    static let size = CGSize(width: 268, height: 462)
    static let member = SketchArt(card(.amberSoft)), free = SketchArt(card(.sandSoft))

    private static func strap(_ corners: SketchPoints, _ fill: SketchFill, _ seed: Int) -> [SketchMark] {
        var outline = [corners[0]]
        for (index, a) in corners.enumerated() {
            let b = corners[(index + 1) % corners.count]
            for t in [0.25, 0.5, 0.75, 1] { outline.append(pt(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)) }
        }
        return Sketch.filled(corners, fill, seed: seed + 7) + [Sketch.mark(Sketch.brush(outline, { _ in 1.8 }, SketchRandom(seed), 0.08))]
    }

    private static func corner(_ cx: Double, _ cy: Double, _ start: Double, _ radius: Double) -> SketchPoints {
        (0...6).map { step in
            let angle = (start + Double(step) * 15) * .pi / 180
            return pt(cx + radius * cos(angle), cy + radius * sin(angle))
        }
    }

    private static func card(_ tone: SketchTone) -> [SketchMark] {
        let left = 4.5, right = 253.5, top = 364.0, bottom = 447.0, r = 15.0
        let band = [pt(left, top), pt(90, top + 1.2), pt(170, top - 0.6), pt(right, top + 0.6)]
            + corner(right - r, bottom - r, 0, r) + corner(left + r, bottom - r, 90, r)
        var marks = strap([pt(84, -6), pt(104, -6), pt(141, 78), pt(123, 78)], .wood, 31)
        marks += strap([pt(160, -6), pt(180, -6), pt(141, 78), pt(123, 78)], .orange, 37)
        marks += Sketch.box(119, 74, 26, 16, 4, .paper, 1.8, 41)
        marks += Sketch.moved(Sketch.box(6, 116, 252, 336, 16, .paperBack, 1.6, 43), .rotate(1.6, 132, 280))
        marks += Sketch.box(3, 112, 252, 336, 16, .paper, 2, 47)
        marks.append(Sketch.mark(Sketch.area(band), .init(tone)))
        marks.append(Sketch.stroke([pt(4, top), pt(90, top + 1.2), pt(170, top - 0.6), pt(254, top + 0.6)], 1.6, 53))
        marks += Sketch.box(3, 112, 252, 336, 16, nil, 2, 47)
        marks += Sketch.box(105, 124, 48, 11, 5, .flat(.init(.sandSoft)), 1.5, 59)
        marks.append(Sketch.stroke([pt(132, 88), pt(139, 97), pt(139, 112), pt(132, 131), pt(126, 118), pt(127, 100), pt(132, 88)], 2.4, 61))
        marks += Sketch.box(79, 156, 100, 100, 14, .flat(.init(.sandSoft)), 1.8, 67)
        return marks
    }

    /// 用量条 256×18：剩多少（或用了多少）涂多少。
    static func bar(_ share: Double, _ fill: SketchFill) -> SketchArt {
        let width = 252.0, filled = max(16, width * min(1, share))
        var marks = Sketch.box(2, 2, width, 14, 6, .paper, 0, 71)
        if share > 0 { marks += Sketch.box(2, 2, filled, 14, 6, fill, 0, 73) }
        marks += Sketch.box(2, 2, width, 14, 6, nil, 1.5, 71)
        if share > 0, filled < width * 0.97 {
            marks.append(Sketch.stroke([pt(2 + filled, 3), pt(2.4 + filled, 9), pt(2 + filled, 15)], 1.4, 79))
        }
        return SketchArt(marks)
    }
}

/// 手绘图按原坐标摆：画布可以超出边框一点。
private struct AccountArt: View {
    let art: SketchArt
    let width: CGFloat, height: CGFloat
    var body: some View {
        Color.clear.frame(width: width, height: height).overlay(alignment: .topLeading) {
            SketchInk(art: art, k: 1).equatable().frame(width: art.box.width, height: art.box.height).offset(x: art.box.minX, y: art.box.minY)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 工牌和下面的两条用量：积分、资料库空间。
struct AccountBadge: View {
    let user: JSONValue
    let avatar: NSImage?
    let summary: BillingSummary?
    let changeAvatar: () -> Void
    let saveName: (String) async -> String?
    let copied: (Bool) -> Void
    let open: (WorkspaceRouter.Jump) -> Void
    @State private var editing = false

    private var initial: String { String((user.text("nickname").trimmingCharacters(in: .whitespaces).nonEmptyValue ?? "我").prefix(1)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                AccountArt(art: summary?.membership == nil ? AccountBadgeArt.free : AccountBadgeArt.member, width: AccountBadgeArt.size.width, height: AccountBadgeArt.size.height)
                person.frame(width: 228).offset(x: 15, y: 162)
                plan.offset(x: 5, y: 365)
            }.frame(width: AccountBadgeArt.size.width, height: AccountBadgeArt.size.height, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 25) {
                credits
                storage
            }.padding(.top, 27).padding(.leading, 2)
        }.frame(width: AccountBadgeArt.size.width, alignment: .leading)
    }

    private var person: some View {
        VStack(spacing: 0) {
            Button(action: changeAvatar) {
                Group {
                    if let avatar { Image(nsImage: avatar).resizable().scaledToFill() }
                    else { Text(initial).font(.system(size: 34, weight: .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(V3.txt) }
                }.frame(width: 88, height: 88).clipShape(RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }.buttonStyle(.plain).pointingHandCursor().help("更换头像").accessibilityLabel("更换头像")
            AccountNameField(name: user.text("nickname"), editing: $editing, save: saveName).padding(.top, 24)
            if !editing {
                let registered = PlanCopy.fullDate(user.text("registered_at").nonEmptyValue), id = user.display("id")
                if !registered.isEmpty { Text("\(registered)注册").font(V3.sans(13)).foregroundStyle(V3.sub).frame(height: 20).padding(.top, 4) }
                if !id.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        copied(NSPasteboard.general.setString(id, forType: .string))
                    } label: {
                        HStack(spacing: 5) {
                            Text("No. \(id)").font(V3.sans(12)).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "square.on.square").font(.system(size: 10))
                        }.foregroundStyle(V3.fnt).frame(height: 18).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("复制用户 ID").accessibilityLabel("复制用户 ID \(id)").padding(.top, 4)
                }
            }
        }
    }

    private var plan: some View {
        let member = summary?.membership
        return Button { open(.plans) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary?.tierLabel ?? "—").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).frame(height: 24)
                    Text(planNote(member)).font(V3.sans(13)).foregroundStyle(expiring(member) ? V3.warn : V3.sub).lineLimit(1).minimumScaleFactor(0.85).frame(height: 20)
                }
                Spacer(minLength: 0)
                if expiring(member) { Text("续费").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).fixedSize() }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(V3.sub)
            }.padding(.leading, 18).padding(.trailing, 16).frame(width: 248, height: 81).contentShape(Rectangle())
        }.buttonStyle(.plain).pointingHandCursor().accessibilityHint("打开会员中心")
    }

    private func expiring(_ member: MembershipView?) -> Bool { member.map { $0.renewable && !$0.legacy && $0.next == nil } ?? false }

    private func planNote(_ member: MembershipView?) -> String {
        guard summary != nil else { return " " }
        guard let member else { return "开通会员，积分更多" }
        if let next = member.next { return "\(PlanCopy.monthDay(member.currentEndTime))到期后接\(next.title)" }
        if expiring(member) { return member.daysLeft <= 0 ? "今天到期" : "还有 \(member.daysLeft) 天，\(PlanCopy.monthDay(member.endTime))到期" }
        return "\(PlanCopy.fullDate(member.endTime))到期"
    }

    private var credits: some View {
        // 条和说明都只看本期那一份：会员看会员积分，免费版看每月赠送（Web `creditsShare`）
        let balances = summary?.balances, member = summary?.membership, warn = expiring(member)
        var share = 0.0, note = " "
        if let balances {
            let remaining = member == nil ? balances.freeMonthly.remaining : balances.membership.remaining
            let total = member == nil ? balances.freeMonthly.total : balances.membership.total
            let left = max(0, PlanCopy.number(remaining) ?? 0), all = PlanCopy.number(total) ?? 0
            share = all > 0 ? left / all : left > 0 ? 1 : 0
            let shown = BillingSummary.credits(remaining)
            note = member == nil ? "每月 \(BillingSummary.credits(balances.freeMonthly.total))，\(PlanCopy.monthDay(balances.freeMonthly.resetTime))重置"
                : warn ? "会员积分剩 \(shown)，到期后清零"
                : total.map { "会员积分剩 \(shown) / \(BillingSummary.credits($0))" } ?? "会员积分剩 \(shown)"
        }
        return AccountUsage(label: "可用积分", value: summary?.availableText ?? "—", low: summary?.exhausted == true, note: note, warn: warn,
                            share: share, fill: .orange) { open(.credits) }
    }

    private var storage: some View {
        let space = summary?.storage
        return AccountUsage(label: "资料库空间", value: space.map { JobProjects.size($0.used) } ?? "—", low: false,
                            note: space.map { "已用，共 \(JobProjects.size($0.limit))" } ?? " ", warn: false,
                            share: space.map { $0.limit > 0 ? $0.used / $0.limit : 0 } ?? 0, fill: .yellow) { open(.section(.datasets)) }
    }
}

private struct AccountUsage: View {
    let label: String, value: String
    let low: Bool
    let note: String
    let warn: Bool
    let share: Double
    let fill: SketchFill
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Text(label).font(V3.sans(13))
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .medium))
                    Spacer(minLength: 8)
                    Text(value).font(V3.sans(16, weight: .medium)).foregroundStyle(low ? V3.red : V3.txt)
                }.foregroundStyle(hover ? V3.txt : V3.sub).frame(height: 24)
                AccountArt(art: AccountBadgeArt.bar(share, fill), width: 256, height: 18).padding(.leading, -2)
                Text(note).font(V3.sans(12)).foregroundStyle(warn ? V3.warn : V3.sub).lineLimit(1).frame(height: 18)
            }.frame(width: 254, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.accessibilityElement(children: .ignore).accessibilityLabel("\(label) \(value)，\(note)").accessibilityAddTraits(.isButton)
    }
}

/// 宋体昵称加小笔；点笔就地改，回车或点别处保存，Esc 取消。
private struct AccountNameField: View {
    let name: String
    @Binding var editing: Bool
    let save: (String) async -> String?
    @State private var draft = ""
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            VStack(spacing: 8) {
                TextField("", text: $draft).textFieldStyle(.plain).font(V3.serif(24)).foregroundStyle(V3.txt).multilineTextAlignment(.center)
                    .focused($focused).disabled(saving).frame(width: 200, height: 32)
                    .overlay(alignment: .bottom) { Rectangle().fill(error == nil ? V3.txt : V3.red).frame(height: 1).offset(y: 2) }
                    .onSubmit { Task { await commit() } }
                    .onExitCommand { editing = false }
                    .onChange(of: draft) { if draft.count > 50 { draft = String(draft.prefix(50)) } }
                    .onChange(of: focused) { was, now in if was, !now, editing, error == nil { Task { await commit() } } }
                    .onAppear { draft = name; error = nil; focused = true }
                    .accessibilityLabel("昵称")
                Text(error ?? "回车保存 · Esc 取消 · 最多 50 个字").font(V3.sans(12)).foregroundStyle(error == nil ? V3.fnt : V3.red).fixedSize()
            }
        } else {
            HStack(spacing: 6) {
                Text(name.nonEmptyValue ?? "未设置昵称").font(V3.serif(24)).foregroundStyle(V3.txt).lineLimit(1)
                Button { editing = true } label: {
                    Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(V3.sub).frame(width: 20, height: 20).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("修改昵称").help("修改昵称")
            }.padding(.leading, 26).frame(height: 32)
        }
    }

    private func commit() async {
        guard !saving, editing else { return }
        saving = true
        let message = await save(draft)
        saving = false
        error = message
        if message == nil { editing = false } else { focused = true }
    }
}
