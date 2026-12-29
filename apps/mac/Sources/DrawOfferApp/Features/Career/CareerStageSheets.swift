import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// 05.N20 添加记录: upload a recording or document to the session, attach from the library, or paste text.
struct CareerAddContentSheet: View {
    enum Mode: String, CaseIterable { case upload, library, text }
    let session: JSONValue
    let recordKind: String
    let initialMode: Mode
    let api: any APIClient
    let close: () -> Void
    let saved: () -> Void
    @State private var mode: Mode = .upload
    @State private var file: URL?
    @State private var text = ""
    @State private var datasets: [JSONValue]?
    @State private var busy = false
    @State private var error: String?
    @State private var upload: DatasetUpload?

    var body: some View {
        CareerSheet(title: "添加\(recordKind)内容", subtitle: "选择一种方式保存本场\(recordKind)记录。", width: 640) {
            HStack(spacing: 10) {
                ForEach(Mode.allCases, id: \.self) { item in
                    Button { mode = item; error = nil } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item == .upload ? "square.and.arrow.up" : item == .library ? "folder" : "doc.text").font(.system(size: 14))
                            Text(item == .upload ? "上传文件" : item == .library ? "从资料库选择" : "粘贴文字").font(LibraryTypography.sans(12, weight: mode == item ? .medium : .regular))
                        }
                        .foregroundStyle(mode == item ? CareerPalette.text : CareerPalette.sub)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(mode == item ? CareerPalette.text : CareerPalette.border, lineWidth: mode == item ? 1.5 : 1))
                    }.buttonStyle(.plain).disabled(busy)
                }
            }
            switch mode {
            case .upload:
                Button { choose() } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 18)).foregroundStyle(CareerPalette.sub)
                        Text(file?.lastPathComponent ?? "点击选择或拖放文件").font(LibraryTypography.sans(13, weight: .medium))
                        Text(file.map { _ in "已选择" } ?? "支持音视频与 PDF、DOCX、Markdown、TXT").font(LibraryTypography.sans(12)).foregroundStyle(CareerPalette.faint)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 32)
                    .background(CareerPalette.soft, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(CareerPalette.rail, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }.buttonStyle(.plain).disabled(busy || upload != nil)
                    .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                        guard let provider = providers.first else { return false }
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in file = url } } }
                        return true
                    }
                if !recordKind.isEmpty && recordKind == "面试" { Text("录音上传后会自动转写为文字稿。").font(LibraryTypography.sans(12)).foregroundStyle(CareerPalette.hint) }
            case .library:
                if let datasets {
                    if datasets.isEmpty { Text("资料库还没有可用的文件。").font(LibraryTypography.sans(12)).foregroundStyle(CareerPalette.hint) }
                    VStack(spacing: 8) {
                        ForEach(Array(datasets.enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 12) {
                                CareerFileBadge(name: item.text("file_name"), size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.text("file_name")).font(LibraryTypography.sans(13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                    Text(["audio": "录音", "video": "视频"][item.text("asset_kind")] ?? "文档").font(LibraryTypography.sans(11)).foregroundStyle(CareerPalette.faint)
                                }
                                Spacer()
                                Button("添加") { Task { await attach(item.text("id")) } }.buttonStyle(CareerActionStyle()).disabled(busy)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(CareerPalette.border))
                        }
                    }
                } else { V3SpinnerLine(label: "正在加载资料库…").frame(maxWidth: .infinity, minHeight: 80) }
            case .text:
                CareerTextArea(title: "", text: $text, placeholder: "粘贴\(recordKind)过程、逐字稿或整理后的文字记录…", minHeight: 220)
            }
            if let error { Text(error).font(LibraryTypography.sans(12)).foregroundStyle(CareerPalette.red) }
        } footer: {
            Button("取消") { upload?.discard(); close() }.buttonStyle(CareerActionStyle(large: true)).disabled(busy)
            if mode != .library {
                Button(busy ? "保存中…" : upload != nil ? "重试上传" : "保存内容") { Task { await save() } }
                    .buttonStyle(CareerActionStyle(kind: .primary, large: true))
                    .disabled(busy || (mode == .text ? text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : file == nil))
            }
        }
        .frame(height: 560).interactiveDismissDisabled(busy)
        .task { mode = initialMode }
        .task(id: mode) {
            guard mode == .library, datasets == nil else { return }
            do {
                let result = try await api.careerRequest(path: "/api/datasets", method: "GET", query: [:], body: nil)
                datasets = (result["datasets"]?.items ?? result["items"]?.items ?? []).filter { DatasetRecord($0).ready }
            } catch { datasets = []; self.error = CareerErrors.message(error) }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie, .pdf, .plainText, UTType(filenameExtension: "docx") ?? .data, UTType(filenameExtension: "md") ?? .plainText]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK { file = panel.url; error = nil }
    }

    private func save() async {
        busy = true; error = nil; defer { busy = false }
        do {
            if mode == .text {
                _ = try await api.careerRequest(path: "/api/interview-sessions/\(session.text("id"))", method: "PUT", query: [:],
                                                body: .object(["questions_markdown": .string(text.trimmingCharacters(in: .whitespacesAndNewlines)), "base_lock_version": session["lock_version"] ?? .number(1)]))
            } else if let file {
                // The snapshot and its idempotency key survive a failed attempt, so a retry cannot create a second copy.
                if upload == nil { upload = try DatasetUpload.snapshot(file, session: session.text("id"), limit: 512 * 1024 * 1024) }
                guard let upload else { return }
                _ = try await api.uploadDataset(upload)
                upload.discard(); self.upload = nil
            }
            saved()
        } catch {
            if case APIError.server(let status, _) = error, (400..<500).contains(status), status != 409 { upload?.discard(); upload = nil }
            self.error = CareerErrors.message(error)
        }
    }

    private func attach(_ datasetID: String) async {
        busy = true; error = nil; defer { busy = false }
        do {
            _ = try await api.careerRequest(path: "/api/interview-sessions/\(session.text("id"))/assets/attach", method: "POST", query: [:], body: .object(["dataset_id": .string(datasetID)]))
            saved()
        } catch { self.error = CareerErrors.message(error) }
    }
}
