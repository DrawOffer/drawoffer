import Foundation

/// 复盘报告的版本、总分和列表里的一句状态（Web `reviewReport.ts`）；整页内容见 `RealReviewModel`。
public enum CareerReview {
    public static func isV2(_ report: JSONValue?) -> Bool { report?["schema_version"]?.integer == 2 }

    /// 0–100 total for both report versions; v1 stored a 0–10 average.
    public static func score100(_ report: JSONValue?) -> Int? {
        guard let report, report != .null else { return nil }
        if isV2(report) { return report["total_score"]?.numberValue.map { Int($0.rounded()) } }
        return report["overall_score"]?.numberValue.map { Int(($0 * 10).rounded()) }
    }

    /// Short status line for lists and timeline rows.
    public static func statusText(_ session: JSONValue) -> String {
        if session["review_stale"]?.bool == true { return "记录已修改，待重新生成" }
        if session.text("review_status") == "generating" { return "正在生成…" }
        if let report = session["review_report"], report != .null {
            return score100(report).map { "复盘 \($0)" } ?? "已复盘"
        }
        return session.text("review_status") == "failed" ? "生成失败" : "待复盘"
    }
}

/// 面试记录文本与导入报错。
public enum CareerTranscript {
    /// A numbered (`1.` `1)` `1、`) or bulleted (`-` `*`) line, without its marker.
    public static func questionText(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var rest = Substring(trimmed)
        if let first = rest.first, first == "-" || first == "*" { rest = rest.dropFirst() }
        else {
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty else { return nil }
            rest = rest.dropFirst(digits.count)
            guard let marker = rest.first, [".", ")", "、"].contains(marker) else { return nil }
            rest = rest.dropFirst()
        }
        guard let space = rest.first, space == " " || space == "\t" else { return nil }
        let text = rest.drop { $0 == " " || $0 == "\t" }
        return text.isEmpty ? nil : String(text)
    }

    public static func importError(_ code: String) -> String? {
        [
            "INTERVIEW_QUESTIONS_NOT_FOUND": "没有识别到题目，请检查内容后重试。",
            "INTERVIEW_IMPORT_MODEL_NOT_CONFIGURED": "识别模型还没有配置，请联系管理员。",
            "INTERVIEW_IMPORT_TEXT_TOO_LONG": "内容超过 20,000 字，请分批导入。",
            "INTERVIEW_IMPORT_IMAGE_TOO_LARGE": "每张截图不能超过 5MB。",
            "INTERVIEW_IMPORT_IMAGE_INVALID": "截图无法识别，请上传 png、jpg 或 webp 图片。",
            "INTERVIEW_IMPORT_IMAGE_COUNT": "一次最多上传 5 张截图。",
            "INTERVIEW_IMPORT_DATASET_NOT_READY": "这份文件还没有解析完成，请稍后再试。",
            "INTERVIEW_IMPORT_TIMEOUT": "识别超时，请稍后重试。",
        ][code]
    }
}

/// Multipart bodies for career endpoints that take files.
public enum CareerUpload {
    public static let maxImages = 10
    public static let maxImageBytes = 5 * 1024 * 1024

    /// `written-questions:extract`: `{source: text|dataset|images, text?, dataset_id?, images?: [{base64, content_type}]}`.
    public static func writtenImport(_ body: JSONValue) throws -> (Data, String) {
        let boundary = "DrawOffer-" + UUID().uuidString
        var data = Data()
        func append(_ text: String) { data.append(Data(text.utf8)) }
        func field(_ name: String, _ value: String) { append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n") }
        let source = body.text("source")
        guard ["text", "dataset", "images"].contains(source) else { throw APIError.invalidResponse }
        field("source", source)
        switch source {
        case "text": field("text", body.text("text"))
        case "dataset":
            guard DatasetRequest.id(body.text("dataset_id")) else { throw APIError.invalidResponse }
            field("dataset_id", body.text("dataset_id"))
        default:
            let images = body["images"]?.items ?? []
            guard !images.isEmpty, images.count <= maxImages else { throw APIError.server(status: 400, code: "INTERVIEW_IMPORT_IMAGE_COUNT") }
            for (index, image) in images.enumerated() {
                let type = image.text("content_type")
                guard let bytes = Data(base64Encoded: image.text("base64")), bytes.count <= maxImageBytes else { throw APIError.server(status: 400, code: "INTERVIEW_IMPORT_IMAGE_TOO_LARGE") }
                guard let ext = ["image/png": "png", "image/jpeg": "jpg", "image/webp": "webp"][type] else { throw APIError.server(status: 400, code: "INTERVIEW_IMPORT_IMAGE_INVALID") }
                append("--\(boundary)\r\nContent-Disposition: form-data; name=\"files\"; filename=\"image-\(index + 1).\(ext)\"\r\nContent-Type: \(type)\r\n\r\n")
                data.append(bytes); append("\r\n")
            }
        }
        append("--\(boundary)--\r\n")
        return (data, "multipart/form-data; boundary=\(boundary)")
    }
}
