import AVFoundation
import DrawOfferCore
import SwiftUI

/// Recording player. The recording is downloaded through the owner's dataset source and played locally.
struct CareerAudioBar: View {
    let asset: JSONValue
    let api: any APIClient
    let notice: (String) -> Void
    @State private var player: AVPlayer?
    @State private var file: DatasetFile?
    @State private var playing = false
    @State private var loading = false
    @State private var playhead: Double = 0
    private var total: Double { (asset["duration_ms"]?.numberValue ?? 0) / 1000 }
    private let ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 10) {
            Button { Task { await toggle() } } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 11)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(CareerPalette.text, in: Circle())
            }.buttonStyle(.plain).disabled(loading).accessibilityLabel(playing ? "暂停录音" : "播放录音")
            Text(stamp(playhead)).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(CareerPalette.sub)
            HStack(spacing: 2) {
                ForEach(0..<48, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1).fill(total > 0 && Double(index) / 48 < playhead / total ? CareerPalette.text : Color(hex: 0xC9C9C3))
                        .frame(width: 2.5, height: CGFloat(6 + (index * 7) % 13))
                }
            }.frame(maxWidth: .infinity, maxHeight: 22).clipped().accessibilityHidden(true)
            Text(total > 0 ? stamp(total) : "—").font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(CareerPalette.sub)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(CareerPalette.soft, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CareerPalette.border))
        .accessibilityElement(children: .contain).accessibilityLabel("面试录音播放器")
        .onReceive(ticker) { _ in
            guard let player else { return }
            playhead = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
            playing = player.timeControlStatus == .playing
        }
        .onDisappear { player?.pause(); player = nil; file?.discard(); file = nil }
    }

    private func stamp(_ seconds: Double) -> String {
        let value = Int(max(0, seconds))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    private func toggle() async {
        if let player {
            if player.timeControlStatus == .playing { player.pause() } else { player.play() }
            return
        }
        loading = true; defer { loading = false }
        do {
            let downloaded = try await api.downloadDataset(id: asset.text("id"), limit: 512 * 1024 * 1024)
            let ext = (asset.text("original_file_name") as NSString).pathExtension.lowercased()
            let playable = downloaded.url.deletingLastPathComponent().appendingPathComponent("recording." + (ext.isEmpty ? "m4a" : ext))
            try FileManager.default.moveItem(at: downloaded.url, to: playable)
            file = downloaded
            let player = AVPlayer(url: playable)
            self.player = player
            player.play()
        } catch { notice("录音加载失败，请稍后重试。") }
    }
}
