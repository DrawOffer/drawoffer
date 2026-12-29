import DrawOfferCore
import SwiftUI

/// 投递详情页头（Web `.ps-header`）：左边公司和岗位、一句现在的状态、时间地点和这一步的按钮，右边一座山是一个阶段。
struct CareerSceneHeader: View {
    let company: String, job: String, logo: String
    let api: any APIClient
    let scene: CareerScene
    let buttons: [CareerScene.Button]
    let stops: [CareerScene.Stop]
    let picked: String?
    /// 标题和按钮要用的数据还没读到时先留白，不先写一个再换掉。
    let settled: Bool
    let disabled: Bool
    /// 内容卡的宽和左右页边：山贴着卡片右边。
    let card: CGFloat, gutter: CGFloat
    let act: (CareerScene.Action) -> Void
    let pick: (String) -> Void

    var body: some View {
        let scale: CGFloat = card <= 1120 ? 0.82 : 1
        if card <= 860 {
            VStack(alignment: .leading, spacing: 12) {
                hero(width: card - gutter * 2, title: card - gutter * 2).padding(.top, 36)
                // 山比窗口宽时横着滑，先看到现在这一站
                ScrollView(.horizontal) { hills(scale) }.scrollIndicators(.never).defaultScrollAnchor(.trailing).padding(.horizontal, -gutter)
            }
            .padding(.bottom, 28)
        } else {
            let hills = CareerHills.drawing(CareerHillsView.visible(stops).count, scene.pose).width * scale
            let width = max(280, card - gutter - hills - 8)
            // 阶段很多时山会伸到标题右下方；标题在山顶以上，可以比左栏宽一些，不折行
            hero(width: width, title: scale < 1 ? width : max(width, min(475, card - 96))).padding(.top, 56)
                .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
                .background(alignment: .topTrailing) { self.hills(scale).offset(x: gutter, y: -12) }
        }
    }

    private func hills(_ scale: CGFloat) -> some View { CareerHillsView(stops: stops, pose: scene.pose, picked: picked, scale: scale, pick: pick) }

    private func hero(width: CGFloat, title: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                CompanyLogo(name: company, url: logo, api: api, size: 28, corner: 6)
                Text(job).font(V3.sans(14, weight: .medium)).lineLimit(1).truncationMode(.tail)
            }
            .frame(width: width, height: 28, alignment: .leading)
            if settled {
                CareerSceneTitle(lead: scene.lead, mark: scene.mark, tail: scene.tail).frame(width: title, alignment: .leading).padding(.top, 16)
                if !scene.meta.isEmpty {
                    Text(scene.meta.joined(separator: " · ")).font(V3.sans(14)).foregroundStyle(V3.sub).lineLimit(1).truncationMode(.tail)
                        .frame(width: width, height: 22, alignment: .leading).padding(.top, 22)
                }
                if !buttons.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(buttons) { button in
                            Button(button.label) { act(button.action) }
                                .buttonStyle(V3ButtonStyle(kind: button.dark ? .dark : .ghost, height: 36, width: button.dark ? 116 : 104)).disabled(disabled || button.disabled)
                        }
                    }
                    .padding(.top, 25)
                }
            }
        }
    }
}

/// 一句状态：中间一段下面画一道手绘线。一行放不下时，从画线的那段起折到第二行。
private struct CareerSceneTitle: View {
    let lead: String, mark: String, tail: String
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { word(lead); marked; word(tail) }
            VStack(alignment: .leading, spacing: 0) {
                if !lead.isEmpty { word(lead) }
                HStack(spacing: 0) { marked; word(tail) }
            }
            HStack(spacing: 0) { word(lead); marked; word(tail) }.minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(lead + mark + tail).accessibilityAddTraits(.isHeader)
    }
    private func word(_ text: String) -> some View { Text(text).font(V3.serif(36)).lineLimit(1).frame(height: 48) }
    private var marked: some View {
        word(mark).overlay(alignment: .bottom) {
            if let line = BundledImage.named("title-line", "svg", in: "Branding/Flow") {
                Image(nsImage: line).resizable().frame(height: 14).offset(y: 12).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
