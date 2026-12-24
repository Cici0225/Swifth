// Swifth batch12 贴吧模型补齐（见 batch12/tieba/NOTES.md）
// 源：Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c Modules/Tieba/TiebaPure/Core/Network/MultipartFormData.swift
// 原样迁入，未手改逻辑；发布/签到/消息模型不带。

import Foundation

final class MultipartFormData {
    let boundary: String
    private var data = Data()

    init(boundary: String) {
        self.boundary = boundary
    }

    func addField(name: String, value: String) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        append("\(value)\r\n")
    }

    func addFile(
        name: String,
        filename: String,
        contentType: String? = "application/octet-stream",
        data fileData: Data
    ) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
        if let contentType {
            append("Content-Type: \(contentType)\r\n")
        }
        append("\r\n")
        data.append(fileData)
        append("\r\n")
    }

    func finalize() -> Data {
        var result = data
        result.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return result
    }

    private func append(_ string: String) {
        data.append(string.data(using: .utf8)!)
    }
}
