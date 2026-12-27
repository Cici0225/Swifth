import Foundation

// batch40（反馈2）：隐私页导出所有数据到压缩包 /
// 从压缩包导入恢复。包内：defaults.plist（全部
// UserDefaults 持久域）+ Application Support 与
// Documents 下全部文件（笔记/离线缓存/账号缓存/
// 开屏图/快照等；图片缓存属 Caches 不入包）。
// ZIP 用 stored（不压缩）格式自写自读，不引第三方
// 库；系统文件 App 可正常打开。导入覆盖同名数据，
// 完成后提示重启应用生效。

enum UnifiedDataArchive {
    struct Entry {
        var path: String
        var data: Data
    }

    /// 生成导出包到临时目录，返回文件 URL。
    static func makeExportFile() throws -> URL {
        var entries: [Entry] = []
        // 全部 UserDefaults 持久域（设置/本地关注/
        // 屏蔽/收藏/历史/快照等都在这里）。
        if let bundleID = Bundle.main.bundleIdentifier,
           let domain = UserDefaults.standard
               .persistentDomain(forName: bundleID) {
            let plist = try PropertyListSerialization.data(
                fromPropertyList: domain, format: .binary,
                options: 0)
            entries.append(Entry(path: "defaults.plist", data: plist))
        }
        let fm = FileManager.default
        let roots: [(String, FileManager.SearchPathDirectory)] = [
            ("ApplicationSupport", .applicationSupportDirectory),
            ("Documents", .documentDirectory),
        ]
        for (prefix, directory) in roots {
            guard let base = fm.urls(for: directory,
                                     in: .userDomainMask).first,
                  let enumerator = fm.enumerator(
                      at: base,
                      includingPropertiesForKeys: [.isRegularFileKey])
            else { continue }
            for case let file as URL in enumerator {
                let values = try? file.resourceValues(
                    forKeys: [.isRegularFileKey])
                guard values?.isRegularFile == true,
                      let data = try? Data(contentsOf: file)
                else { continue }
                let relative = file.path
                    .replacingOccurrences(of: base.path + "/",
                                          with: "")
                entries.append(Entry(
                    path: "\(prefix)/\(relative)", data: data))
            }
        }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmm"
        let url = fm.temporaryDirectory.appendingPathComponent(
            "Swifth-数据导出-\(stamp.string(from: Date())).zip")
        try zipData(entries: entries).write(to: url, options: .atomic)
        return url
    }

    /// 从压缩包导入：恢复 defaults + 文件，覆盖同名。
    /// 返回恢复条目数；包不合法抛错如实提示。
    @discardableResult
    static func importArchive(from url: URL) throws -> Int {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let entries = try unzipEntries(data: Data(contentsOf: url))
        guard !entries.isEmpty else {
            throw ArchiveError.invalid
        }
        let fm = FileManager.default
        var restored = 0
        for entry in entries {
            if entry.path == "defaults.plist" {
                let object = try PropertyListSerialization
                    .propertyList(from: entry.data, format: nil)
                guard let domain = object as? [String: Any] else {
                    throw ArchiveError.invalid
                }
                for (key, value) in domain {
                    UserDefaults.standard.set(value, forKey: key)
                }
                restored += 1
                continue
            }
            let roots: [(String, FileManager.SearchPathDirectory)] = [
                ("ApplicationSupport/", .applicationSupportDirectory),
                ("Documents/", .documentDirectory),
            ]
            for (prefix, directory) in roots
            where entry.path.hasPrefix(prefix) {
                let relative = String(entry.path.dropFirst(prefix.count))
                // 防路径穿越：拒绝 .. 与绝对路径。
                guard !relative.contains(".."),
                      !relative.hasPrefix("/")
                else { continue }
                guard let base = fm.urls(for: directory,
                                         in: .userDomainMask).first
                else { continue }
                let target = base.appendingPathComponent(relative)
                try fm.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try entry.data.write(to: target, options: .atomic)
                restored += 1
            }
        }
        guard restored > 0 else { throw ArchiveError.invalid }
        return restored
    }

    enum ArchiveError: LocalizedError {
        case invalid
        var errorDescription: String? {
            "不是 Swifth 导出的压缩包，或包已损坏"
        }
    }

    // MARK: - ZIP stored 写

    private static func zipData(entries: [Entry]) -> Data {
        var out = Data()
        var central = Data()
        for entry in entries {
            let name = Data(entry.path.utf8)
            let crc = crc32(entry.data)
            let offset = UInt32(out.count)
            out.appendLE(UInt32(0x0403_4b50)) // local header
            out.appendLE(UInt16(20))          // version
            out.appendLE(UInt16(0x0800))      // UTF-8 flag
            out.appendLE(UInt16(0))           // stored
            out.appendLE(UInt16(0))           // time
            out.appendLE(UInt16(0x21))        // date 1980-01-01
            out.appendLE(crc)
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt16(name.count))
            out.appendLE(UInt16(0))           // extra len
            out.append(name)
            out.append(entry.data)

            central.appendLE(UInt32(0x0201_4b50))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(0x0800))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0x21))
            central.appendLE(crc)
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0)) // extra
            central.appendLE(UInt16(0)) // comment
            central.appendLE(UInt16(0)) // disk
            central.appendLE(UInt16(0)) // internal attrs
            central.appendLE(UInt32(0)) // external attrs
            central.appendLE(offset)
            central.append(name)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        out.appendLE(UInt32(0x0605_4b50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt16(entries.count))
        out.appendLE(UInt32(central.count))
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))
        return out
    }

    // MARK: - ZIP stored 读（顺序扫 local header）

    private static func unzipEntries(data: Data) throws -> [Entry] {
        var entries: [Entry] = []
        var cursor = 0
        func u16(_ at: Int) -> Int {
            Int(data[at]) | Int(data[at + 1]) << 8
        }
        func u32(_ at: Int) -> Int {
            Int(data[at]) | Int(data[at + 1]) << 8
                | Int(data[at + 2]) << 16 | Int(data[at + 3]) << 24
        }
        while cursor + 30 <= data.count,
              u32(cursor) == 0x0403_4b50 {
            let method = u16(cursor + 8)
            let size = u32(cursor + 18)
            let nameLen = u16(cursor + 26)
            let extraLen = u16(cursor + 28)
            let nameStart = cursor + 30
            let dataStart = nameStart + nameLen + extraLen
            guard method == 0, dataStart + size <= data.count,
                  let path = String(
                      data: data[nameStart..<nameStart + nameLen],
                      encoding: .utf8)
            else { throw ArchiveError.invalid }
            entries.append(Entry(
                path: path,
                data: data[dataStart..<dataStart + size]))
            cursor = dataStart + size
        }
        return entries
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc >> 1)
                    ^ (0xEDB8_8320 & (0 &- (crc & 1)))
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }
    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
