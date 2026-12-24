// Swifth batch11-live 贴吧续取（见 TIEBA-STATUS.md）
// 源：Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c Modules/Tieba/TiebaPure/Core/Network/TiebaRequestBuilder.swift
// 原样迁入，未手改逻辑；发布/签到/消息残留核查见 TIEBA-STATUS.md。

import Foundation
import SwiftProtobuf
import UIKit

enum TiebaClientVersion: String {
    case v12 = "12.52.1.0"
    case v22 = "22.5.1.0"
    case mini = "7.2.0.0"
}

// batch14（E-13）：字段改 let + 显式 Sendable；live() 标 @MainActor
// 在主线程装配后注入（UIScreen/UIDevice 只在装配时读一次，
// osVersion/model 捕获为值字段，请求路径不再触 UIKit）。
struct TiebaRequestBuilder: Sendable {
    static let boundary = "--------7da3d81520810*"

    let screenScale: Double
    let screenWidth: Int
    let screenHeight: Int
    let clientID: String
    let osVersion: String
    let model: String

    @MainActor
    static func live() -> TiebaRequestBuilder {
        let screen = UIScreen.main
        return TiebaRequestBuilder(
            screenScale: Double(screen.scale),
            screenWidth: Int(screen.bounds.width * screen.scale),
            screenHeight: Int(screen.bounds.height * screen.scale),
            clientID: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            osVersion: UIDevice.current.systemVersion,
            model: UIDevice.current.model
        )
    }

    func common(account: Account?) -> Tieba_CommonRequest {
        var request = Tieba_CommonRequest()
        request.bduss = account?.bduss ?? ""
        request.clientID = clientID
        request.clientType = 2
        request.clientVersion = TiebaClientVersion.v12.rawValue
        request.osVersion = osVersion
        request.timestamp = Int64(Date().timeIntervalSince1970 * 1000)
        request.brand = "Apple"
        request.cuid = clientID
        request.cuidGalaxy2 = clientID
        request.cuidGid = ""
        request.from = "1020031h"
        request.isTeenager = 0
        request.model = model
        request.netType = 1
        request.pversion = "1.0.3"
        request.personalizedRecSwitch = 1
        request.qType = 0
        request.scrDip = screenScale
        request.scrW = Int32(clamping: screenWidth)
        request.scrH = Int32(clamping: screenHeight)
        request.stoken = account?.stoken ?? ""
        request.userAgent = "tieba/\(TiebaClientVersion.v12.rawValue)"
        return request
    }

    func miniCommonFields(timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> [String: String] {
        let cuid = miniCUID
        return [
            "_client_id": clientID,
            "_client_type": "2",
            "_client_version": TiebaClientVersion.mini.rawValue,
            "_os_version": osVersion,
            "_phone_imei": "000000000000000",
            "cuid": cuid,
            "cuid_galaxy2": cuid,
            "from": "1021636m",
            "model": model,
            "net_type": "1",
            "subapp_type": "mini",
            "timestamp": "\(timestamp)"
        ]
    }

    func officialCommonFields(
        bduss: String? = nil,
        baiduID: String? = nil,
        clientVersion: String = "11.10.8.6",
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> [String: String] {
        let cuid = miniCUID
        var fields = [
            "_client_id": clientID,
            "_client_type": "2",
            "_client_version": clientVersion,
            "_os_version": osVersion,
            "_phone_imei": "000000000000000",
            "active_timestamp": "\(timestamp)",
            "brand": "Apple",
            "cmode": "1",
            "cuid": cuid,
            "cuid_galaxy2": cuid,
            "cuid_gid": "",
            "from": "tieba",
            "is_teenager": "0",
            "mac": "02:00:00:00:00:00",
            "model": model,
            "net_type": "1",
            "start_scheme": "",
            "start_type": "1",
            "timestamp": "\(timestamp)"
        ]
        if let bduss, bduss.isEmpty == false {
            fields["BDUSS"] = bduss
        }
        if let baiduID, baiduID.isEmpty == false {
            fields["baiduid"] = baiduID
        }
        return fields
    }

    func officialHeaders(
        baiduID: String? = nil,
        clientVersion: String = "11.10.8.6",
        timestamp: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> [String: String] {
        let cuid = miniCUID
        var cookieParts = [
            "CUID=\(cuid)",
            "ka=open",
            "TBBRAND=Apple"
        ]
        if let baiduID, baiduID.isEmpty == false {
            cookieParts.append("BAIDUID=\(baiduID)")
        }
        return [
            "Charset": "UTF-8",
            "Cookie": cookieParts.joined(separator: "; "),
            "Pragma": "no-cache",
            "User-Agent": "bdtb for Android \(clientVersion)",
            "client_logid": "\(timestamp)",
            "client_type": "2",
            "cuid": cuid,
            "cuid_galaxy2": cuid,
            "cuid_gid": ""
        ]
    }

    var miniCUID: String {
        "\(clientID.uppercased())|000000000000000"
    }

    func multipart<Message: SwiftProtobuf.Message>(
        protobuf: Message,
        account: Account?,
        includeSToken: Bool,
        fileContentType: String? = "application/octet-stream"
    ) throws -> (body: Data, contentType: String) {
        let form = MultipartFormData(boundary: Self.boundary)
        if includeSToken, let stoken = account?.stoken {
            form.addField(name: "stoken", value: stoken)
        }
        form.addFile(
            name: "data",
            filename: "file",
            contentType: fileContentType,
            data: try protobuf.serializedData()
        )
        return (form.finalize(), "multipart/form-data; boundary=\(Self.boundary)")
    }
}
