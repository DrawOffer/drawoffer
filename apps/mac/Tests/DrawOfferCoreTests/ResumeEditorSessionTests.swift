import Foundation
import Testing
@testable import DrawOfferCore

// 编辑器顶栏 I 区、手动保存与本地草稿、小绘段旁对话（Web a667ae1ba / 96117ada3，upstream c42dbeae9）

@Test func editorHeadMenuMatchesWeb() {
    let items = ResumeEditorMenu.items(canUndo: true, canRedo: false, openCard: .template, exporting: false,
                                       typeDisabled: false, templateDisabled: false, exportDisabled: false)
    #expect(items.map(\.label) == ["撤销", "重做", "", "排版", "模板", "", "导出 PDF"])
    #expect(items.map(\.command) == [.undo, .redo, nil, .type, .template, nil, .export])
    #expect(items[0].hint == "⌘Z" && items[1].hint == "⇧⌘Z")
    #expect(items[0].enabled && !items[1].enabled)
    #expect(!items[3].checked && items[4].checked)
    // 387df9a5d：排版、模板不带省略号
    #expect(!items.contains { $0.label.contains("…") })
    let busy = ResumeEditorMenu.items(canUndo: false, canRedo: false, openCard: nil, exporting: true,
                                      typeDisabled: true, templateDisabled: true, exportDisabled: true)
    #expect(busy[6].label == "导出中…" && !busy[6].enabled)
    #expect(!busy[3].enabled && !busy[4].enabled && !busy[3].checked && !busy[4].checked)
}

@Test func saveButtonOnlyWhenDirty() {
    #expect(ResumeSave.buttonLabel(.idle) == "保存")
    #expect(ResumeSave.buttonLabel(.error) == "保存")
    #expect(ResumeSave.buttonLabel(.saving) == "保存中…")
    #expect(ResumeSave.buttonEnabled(loaded: true, dirty: true, status: .idle, pending: false))
    #expect(ResumeSave.buttonEnabled(loaded: true, dirty: true, status: .error, pending: false))
    #expect(!ResumeSave.buttonEnabled(loaded: true, dirty: false, status: .idle, pending: false))
    #expect(!ResumeSave.buttonEnabled(loaded: true, dirty: true, status: .saving, pending: false))
    #expect(!ResumeSave.buttonEnabled(loaded: true, dirty: true, status: .idle, pending: true))
    #expect(!ResumeSave.buttonEnabled(loaded: false, dirty: true, status: .idle, pending: false))
    #expect(ResumeSave.needsLeaveConfirmation(dirty: true, uploading: false))
    #expect(ResumeSave.needsLeaveConfirmation(dirty: false, uploading: true))
    #expect(!ResumeSave.needsLeaveConfirmation(dirty: false, uploading: false))
    #expect(ResumeSave.failureMessage(code: "RESUME_EDIT_CONFLICT").contains("其他地方修改"))
    #expect(ResumeSave.failureMessage(code: "RESUME_PDF_ASSET_TOO_LARGE") == "图片不能超过 10MB")
    #expect(ResumeSave.failureMessage(code: nil) == "改动还在本页，先别关闭或退出。")
    #expect(ResumeSave.pdfExportError(code: "RESUME_PDF_SNAPSHOT_STALE", status: 409) == "简历内容已变化，请重新导出")
    #expect(ResumeSave.pdfExportError(code: "X", status: 409) == "简历内容已变化，请重新导出")
    #expect(ResumeSave.pdfExportError(code: nil, status: nil) == "PDF 生成失败，请稍后重试")
    #expect(ResumeSave.leaveTitle == "修改还没保存")
    #expect(ResumeSave.leaveDiscard == "暂不保存" && ResumeSave.leaveConfirm == "保存并离开")
}

private func tempStore() -> ResumeDraftStore {
    ResumeDraftStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("drafts-\(UUID().uuidString)", isDirectory: true))
}

private func draft(user: String = "u1", resume: String = "42", lock: Int = 3, title: String = "虚构简历") -> ResumeLocalDraft {
    ResumeLocalDraft(userID: user, resumeID: resume, baseLockVersion: lock, title: title,
                     data: .object(["sections": .array([])]), style: .object(["template_snapshot": .object([:])]))
}

@Test func localDraftRoundTripsOnlyForSameLockVersion() {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    store.write(draft())
    #expect(store.read(user: "u1", resume: "42", lockVersion: 3)?.title == "虚构简历")
    // 别的账号读不到
    #expect(store.read(user: "u2", resume: "42", lockVersion: 3) == nil)
    // 服务端版本变了：不自动恢复，也不删，留给用户选
    #expect(store.read(user: "u1", resume: "42", lockVersion: 4) == nil)
    #expect(store.read(user: "u1", resume: "42")?.baseLockVersion == 3)
}

@Test func renamingFromTheListKeepsTheDraft() {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    store.write(draft())
    store.rebase(user: "u1", resume: "42", from: 3, to: 4, title: "新名字")
    let moved = store.read(user: "u1", resume: "42", lockVersion: 4)
    #expect(moved?.title == "新名字")
    #expect(moved?.data == draft().data)
    // 草稿写在更早的版本上：不动，打开时由用户选
    store.rebase(user: "u1", resume: "42", from: 9, to: 10, title: "又一个名字")
    #expect(store.read(user: "u1", resume: "42")?.baseLockVersion == 4)
}

@Test func localDraftDropsCorruptFilesAndClearsPerUser() throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let url = store.file(user: "u1", resume: "7")
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{bad".utf8).write(to: url)
    #expect(store.read(user: "u1", resume: "7", lockVersion: 1) == nil)
    #expect(!FileManager.default.fileExists(atPath: url.path))
    store.write(draft(resume: "1")); store.write(draft(resume: "2")); store.write(draft(user: "u2", resume: "1"))
    store.clearAll(user: "u1")
    #expect(store.read(user: "u1", resume: "1", lockVersion: 3) == nil)
    #expect(store.read(user: "u2", resume: "1", lockVersion: 3) != nil)
    // 路径里不会拼出上级目录
    #expect(!ResumeDraftStore.component("../x").contains("/"))
}

@MainActor @Test func draftKeeperWritesOncePerIntervalAndClearsAfterSave() {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let keeper = ResumeDraftKeeper(store: store)
    #expect(keeper.note(draft(title: "第一版")))
    // 计时开始后再改不重新计时
    #expect(!keeper.note(draft(title: "第二版")))
    #expect(store.read(user: "u1", resume: "42", lockVersion: 3) == nil)
    keeper.flush()
    #expect(!keeper.armed && keeper.pending == nil)
    #expect(store.read(user: "u1", resume: "42", lockVersion: 3)?.title == "第二版")
    // 已保存：本地草稿删掉
    #expect(keeper.note(draft(title: "第三版")))
    keeper.clear(user: "u1", resume: "42")
    keeper.flush()
    #expect(store.read(user: "u1", resume: "42", lockVersion: 3) == nil)
    // 换了一份简历：上一份立刻写出去
    keeper.note(draft(resume: "1", title: "甲"))
    keeper.note(draft(resume: "2", title: "乙"))
    #expect(store.read(user: "u1", resume: "1", lockVersion: 3)?.title == "甲")
}
