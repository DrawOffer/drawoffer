import Foundation

public enum ResumesAPI {
    /// 把按当前版本画出来的第一页存成列表缩略图（JPEG，不超过后端上限）；版本已经过时后端回 409，下次保存后重新截。
    public static func saveThumbnail(_ resumeID: String, lockVersion: Int, jpeg: Data) -> Endpoint<Void> {
        .init("PUT", "/api/resumes/\(resumeID)/thumbnail",
              body: ["lock_version": .number(Double(lockVersion)), "data_url": .string("data:image/jpeg;base64," + jpeg.base64EncodedString())])
    }
}

public enum AssistantAPI {
    /// 把已经传到上传通道的文件接到对话上；`key` 固定为这个文件的 UUID，重试不会接两份。
    public static func attach(uploadID: String, to sessionID: String, key: String) -> Endpoint<JSONValue> {
        .init("POST", "/api/agent/sessions/\(sessionID)/attachments/from-upload", body: ["upload_id": .string(uploadID)], idempotencyKey: key) { $0["attachment"] ?? .null }
    }
}
