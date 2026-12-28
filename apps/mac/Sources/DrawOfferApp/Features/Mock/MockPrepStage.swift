import AppKit
import DrawOfferCore
import SwiftUI

/// 准备题目，语音面试随后检查设备（Figma 09 · 03；Web `v2/PrepAndCheck.tsx`）：两步是同一个画面，准备动画的最后一步留下两个方块，接着在原处检查。
/// 准备中只能离开（后台继续准备），不能取消；题目准备好后也要等动画走完才往下走。打开时题目已经准备好的语音面试直接检查设备。
struct MockPrepStage: View {
    /// 只有语音面试才有的几件事
    struct Voice {
        let busy: Bool
        let start: () -> Void
        let switchToText: () -> Void
        /// 题目准备好后可以取消本场（积分不退）
        let cancel: () -> Void
    }
    @Environment(SessionStore.self) private var session
    let detail: JSONValue
    let changed: () -> Void
    let home: () -> Void
    var voice: Voice? = nil
    /// 文字面试：准备完成的画面看完了
    var onDone: (() -> Void)? = nil
    @State private var checking: Bool
    @State private var working = false
    @State private var notice: MockNotice?
    @State private var speaker = SpeakerTest()

    init(detail: JSONValue, changed: @escaping () -> Void, home: @escaping () -> Void, voice: Voice? = nil, onDone: (() -> Void)? = nil) {
        self.detail = detail; self.changed = changed; self.home = home; self.voice = voice; self.onDone = onDone
        _checking = State(initialValue: voice != nil && detail.text("status") == "in_progress")
        _sceneShown = State(initialValue: !(voice != nil && detail.text("status") == "in_progress"))
    }
    /// 直接打开设备检查时不演准备动画
    @State private var sceneShown: Bool

    private var failed: Bool { detail.text("status") == "preparation_failed" }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            if failed {
                let reason = MockInterviewText.messages[detail.text("error_code")] ?? "模型服务暂时没有响应"
                MockPrepCanvas {
                    MockPrepHead(title: "题目准备失败", desc: "\(reason.hasSuffix("。") ? String(reason.dropLast()) : reason)，本次未扣除积分")
                    Button(working ? "正在重新准备…" : "重新准备") { run { try await command("retry") } }
                        .buttonStyle(.mock()).disabled(working).sketchTop(600, 140, .middle)
                }
            } else {
                if sceneShown { MockPrepSceneView(detail: detail, voice: voice != nil) { if voice != nil { checking = true } else { onDone?() } } }
                if checking, let voice { MockDeviceCheck(speaker: speaker, busy: voice.busy, start: voice.start) }
            }
            MockSessionFrame {
                MockSessionHead(detail: detail, back: ("模拟面试", working || voice?.busy == true, back)) {
                    if let voice, !failed {
                        if checking { Button("取消本场", action: voice.cancel).buttonStyle(MockLinkStyle(color: MockPalette.ink)).disabled(voice.busy) }
                        Button("切换为文字面试", action: voice.switchToText).buttonStyle(MockLinkStyle(color: MockPalette.ink)).disabled(voice.busy)
                    }
                }
            }
            .frame(height: 72)
        }
        .overlay { MockNoticeToast(notice: $notice) }
        // 准备题目时就把试听的语音取好，检查设备时可以马上播放
        .task(id: voice != nil && !failed) {
            guard voice != nil, !failed else { return }
            let api = session.api, path = "/api/mock-interviews/\(detail.display("id"))/speech/playback"
            speaker.prepare { try await api.mockAudio(path: path, method: "POST", body: .object([:])) }
        }
        .onDisappear { speaker.stop() }
    }

    /// 准备失败时返回：这场记为放弃，回模拟面试首页。
    private func back() { if failed { run({ try await command("abandon") }, after: home) } else { home() } }
    private func command(_ name: String) async throws {
        _ = try await session.api.careerRequest(path: "/api/mock-interviews/\(detail.display("id"))/\(name)", method: "POST", query: [:], body: nil)
    }
    private func run(_ action: @escaping () async throws -> Void, after: (() -> Void)? = nil) {
        working = true
        Task {
            do { try await action(); after?(); changed() } catch { notice = MockNotice(title: "操作没有完成", message: MockInterviewText.error(error)) }
            working = false
        }
    }
}

// MARK: 检查设备（Figma 03.12–03.18；Web `DeviceCheck`）

/// 左边扬声器，右边麦克风。进来就播放面试官的一句话，点图标可以暂停、继续或重播；麦克风拿到权限、收到信号（环境底噪也算）就算正常，
/// 不用用户开口。没权限、没有设备或 3 秒内完全没信号时说明原因。
private struct MockDeviceCheck: View {
    let speaker: SpeakerTest
    let busy: Bool
    let start: () -> Void
    @State private var mic = MicrophoneProbe()
    @State private var quiet = false
    @State private var inputs = AudioDevice.list(.input)
    @State private var outputs = AudioDevice.list(.output)
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let missing = mic.permission == .unavailable
        let blocked = mic.permission == .denied || mic.permission == .error
        let micOk = mic.permission == .granted && mic.signal
        let silent = mic.permission == .granted && quiet && !mic.signal
        let bad = missing || blocked || silent
        let (title, desc) = missing ? ("未检测到麦克风", "请连接麦克风后重新检测，或切换为文字面试")
            : mic.permission == .denied ? ("无法使用麦克风", "请在“系统设置 › 隐私与安全性 › 麦克风”中允许 DrawOffer，或切换为文字面试")
            : blocked ? ("无法使用麦克风", "请重新检测或更换设备，也可以切换为文字面试")
            : silent ? ("未检测到麦克风声音", "请检查麦克风是否静音，或更换设备")
            : ("设备检查", "请确认可以听到面试官的声音")
        MockPrepCanvas {
            MockPrepHead(title: title, desc: desc)
            Button(action: speaker.toggle) { DeviceTile { SpeakerIcon(playing: speaker.state == .playing) } }
                .buttonStyle(.plain).accessibilityLabel(speaker.state == .playing ? "暂停面试官的声音" : "播放面试官的声音").sketchTop(440, 206, .middle)
            DevicePick(label: "选择扬声器", devices: outputs, direction: .output, empty: "系统默认扬声器", pick: speaker.select).sketchTop(440, 400, .middle)
            DeviceNote(text: speakerText, bad: speaker.state == .failed).sketchTop(440, 442, .middle)

            DeviceTile { MicIcon(level: micOk ? min(1, Double(mic.level) * 2.25) : 0) }
                .overlay(alignment: .topTrailing) { if micOk || bad { DeviceMark(bad: bad) } }
                .accessibilityHidden(true).sketchTop(760, 206, .middle)
            DevicePick(label: "选择麦克风", devices: missing ? [] : inputs, direction: .input, empty: missing ? "未连接" : "默认麦克风") { id in
                quiet = false
                Task { await mic.select(id) }
            }
            .sketchTop(760, 400, .middle)
            DeviceNote(text: missing ? "不可用" : blocked ? "未获得权限" : silent ? "未检测到声音" : micOk ? "正常" : "正在检测", bad: bad).sketchTop(760, 442, .middle)

            HStack(spacing: 8) {
                if mic.permission == .denied {
                    Button("打开系统设置") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }
                        .buttonStyle(.mock())
                    Button("重新检测", action: recheck).buttonStyle(.mock(false))
                } else if bad {
                    Button("重新检测", action: recheck).buttonStyle(.mock())
                } else {
                    Button("开始面试") { speaker.stop(); mic.stop(); start() }.buttonStyle(.mock()).disabled(!micOk || busy)
                }
            }
            .sketchTop(600, 560, .middle)
        }
        .opacity(shown || still ? 1 : 0).onAppear { withAnimation(.easeOut(duration: 0.5)) { shown = true } }
        .task { speaker.play(); await mic.start() }
        .task(id: "\(mic.permission == .granted)-\(mic.signal)") {
            quiet = false
            guard mic.permission == .granted, !mic.signal else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { quiet = true }
        }
        // 插拔耳机后列表跟着变
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                let (mics, speakers) = (AudioDevice.list(.input), AudioDevice.list(.output))
                if mics != inputs { inputs = mics }
                if speakers != outputs { outputs = speakers }
            }
        }
        .onDisappear { mic.stop(); speaker.stop() }
    }

    private var speakerText: String {
        switch speaker.state {
        case .idle: "点击图标播放"
        case .loading: "正在加载"
        case .playing: "播放中，点击图标暂停"
        case .paused: "已暂停，点击图标继续"
        case .played: "点击图标重新播放"
        case .failed: "播放失败，点击图标重试"
        }
    }
    private func recheck() { quiet = false; inputs = AudioDevice.list(.input); Task { await mic.start() } }
}

private struct DeviceTile<Icon: View>: View {
    @ViewBuilder var icon: () -> Icon
    @Environment(\.sketchScale) private var k
    var body: some View {
        RoundedRectangle(cornerRadius: 46 * k).fill(MockPrepInk.tile).frame(width: 176 * k, height: 176 * k)
            .overlay { icon().frame(width: 92 * k, height: 92 * k) }.contentShape(RoundedRectangle(cornerRadius: 46 * k))
    }
}

/// 46 × 46 坐标里的线条，按所在方框放大。
private struct DeviceStroke: Shape {
    let draw: @Sendable (inout Path) -> Void
    func path(in rect: CGRect) -> Path {
        var path = Path()
        draw(&path)
        return path.applying(.init(scaleX: rect.width / 46, y: rect.height / 46))
    }
}

private struct SpeakerIcon: View {
    let playing: Bool
    @Environment(\.sketchScale) private var k
    @Environment(\.accessibilityReduceMotion) private var still
    private static let horn = DeviceStroke { p in
        p.addLines([CGPoint(x: 7, y: 18), CGPoint(x: 7, y: 28), CGPoint(x: 13.5, y: 28), CGPoint(x: 23, y: 36), CGPoint(x: 23, y: 10), CGPoint(x: 13.5, y: 18)]); p.closeSubpath()
    }
    /// 过右边两点的圆弧：半径 r，上下各到 y
    private static func wave(_ x: Double, _ top: Double, _ r: Double) -> DeviceStroke {
        let half = 23 - top, back = (r * r - half * half).squareRoot(), angle = asin(half / r)
        return DeviceStroke { $0.addArc(center: CGPoint(x: x - back, y: 23), radius: r, startAngle: .radians(-angle), endAngle: .radians(angle), clockwise: false) }
    }
    private func glow(_ t: Double) -> Double { playing && !still ? 0.6 - 0.4 * cos(t / 0.9 * 2 * .pi) : 1 }
    private static let near = wave(29, 18, 7), far = wave(33.5, 13, 14)

    var body: some View {
        let line = StrokeStyle(lineWidth: 4.4 * k, lineCap: .round, lineJoin: .round)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || still)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                Self.horn.fill(MockPalette.ink)
                Self.horn.stroke(MockPalette.ink, style: line)
                Self.near.stroke(playing ? MockPrep.Kind.practice.color : MockPalette.ink, style: line).opacity(glow(t))
                Self.far.stroke(playing ? MockPrep.Kind.practice.color : MockPalette.ink, style: line).opacity(glow(t - 0.2))
            }
        }
    }
}

private struct MicIcon: View {
    let level: Double
    @Environment(\.sketchScale) private var k
    private static let stand = DeviceStroke { p in
        p.addArc(center: CGPoint(x: 23, y: 22), radius: 13.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.move(to: CGPoint(x: 23, y: 35.5)); p.addLine(to: CGPoint(x: 23, y: 41))
    }
    var body: some View {
        let line = StrokeStyle(lineWidth: 4.4 * k, lineCap: .round, lineJoin: .round), head = RoundedRectangle(cornerRadius: 14 * k)
        ZStack(alignment: .topLeading) {
            head.fill(.clear).overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x3B9A5B)).frame(height: max(0, 24 * level - 1) * 2 * k).animation(.linear(duration: 0.1), value: level) }
                .clipShape(head).overlay { head.stroke(MockPalette.ink, style: line) }
                .frame(width: 28 * k, height: 48 * k).offset(x: 32 * k, y: 10 * k)
            Self.stand.stroke(MockPalette.ink, style: line)
        }
    }
}

/// 右上角的勾或叉
private struct DeviceMark: View {
    let bad: Bool
    @Environment(\.sketchScale) private var k
    var body: some View {
        ZStack {
            Circle().fill(.white).frame(width: 44 * k, height: 44 * k)
            Circle().fill(bad ? MockPrepInk.weak : MockPrepInk.good).frame(width: 36 * k, height: 36 * k)
            Path { p in
                let s = 36 * k / 20
                func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
                if bad { p.move(to: at(7.2, 7.2)); p.addLine(to: at(12.8, 12.8)); p.move(to: at(12.8, 7.2)); p.addLine(to: at(7.2, 12.8)) }
                else { p.addLines([at(6, 10.3), at(8.7, 13), at(14, 7.5)]) }
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 2.2 * 36 * k / 20, lineCap: .round, lineJoin: .round)).frame(width: 36 * k, height: 36 * k)
        }
        .offset(x: 5 * k, y: -5 * k)
    }
}

private struct DeviceNote: View {
    let text: String
    let bad: Bool
    @Environment(\.sketchScale) private var k
    var body: some View {
        Text(verbatim: text).font(V3.sans(MockSessionLayout.font(14, k))).foregroundStyle(bad ? MockPrepInk.weak : MockPalette.sub).lineLimit(1).fixedSize().frame(height: 24 * k)
    }
}

/// 设备名：点开用系统菜单列出这台 Mac 上的设备，选中后马上换过去。
private struct DevicePick: View {
    let label: String
    let devices: [AudioDevice]
    let direction: AudioDevice.Direction
    let empty: String
    let pick: (String) -> Void
    @State private var chosen: String?
    @Environment(\.sketchScale) private var k

    var body: some View {
        let system = AudioDevice.system(direction)?.id
        let own = chosen ?? (direction == .input ? AudioRoute.input : AudioRoute.output)
        let current = devices.first { $0.id == own } ?? devices.first { $0.id == system } ?? devices.first
        func name(_ device: AudioDevice) -> String { device.name + (device.id == system ? "（系统默认）" : "") }
        let point = MockSessionLayout.font(16, k)
        return Group {
            if let current {
                Menu {
                    Picker(label, selection: Binding(get: { current.id }, set: { id in if id != current.id { chosen = id; pick(id) } })) {
                        ForEach(devices) { Text(verbatim: name($0)).tag($0.id) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } label: {
                    HStack(spacing: 8 * k) {
                        Text(verbatim: name(current)).font(V3.sans(point)).foregroundStyle(MockPalette.ink).lineLimit(1).truncationMode(.tail)
                        Image(systemName: "chevron.down").font(.system(size: point * 0.55, weight: .medium)).foregroundStyle(MockPalette.sub)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("\(label)，\(name(current))").help(name(current))
            } else {
                Text(verbatim: empty).font(V3.sans(point)).foregroundStyle(MockPalette.ink)
            }
        }
        .frame(maxWidth: 260 * k).fixedSize(horizontal: false, vertical: true).frame(height: 42 * k)
    }
}
