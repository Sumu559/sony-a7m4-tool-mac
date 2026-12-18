import Foundation

// MARK: - 数据模型

enum CardKind: String, CaseIterable, Identifiable {
    case cfa = "CFA"
    case sd = "SD"
    var id: String { rawValue }
}

enum ConflictPolicy: String, CaseIterable, Identifiable {
    case overwrite = "覆盖同名文件"
    case skip = "跳过同名文件"
    case rename = "自动改名保留"
    var id: String { rawValue }
}

struct DestinationPaths: Codable {
    var json: String = "PRIVATE/M4ROOT/GENERAL/LUT/"
    var wav: String = "PRIVATE/M4ROOT/GENERAL/SOUNDS/"
    var cubeSD: String = "PRIVATE/Sony/PRO/LUT/"
    var cubeCFA: String = "Sony/PRO/LUT/"
}

struct Card: Identifiable, Hashable {
    let id: String            // 挂载路径
    let name: String
    let path: URL
    let removable: Bool
    let uuid: String
    var kind: CardKind
}

struct LogEntry: Identifiable {
    let id = UUID()
    let time: Date
    let text: String
    let level: Level
    enum Level { case info, success, warning, error }
}

// MARK: - 主逻辑

final class AppModel: ObservableObject {

    @Published var cards: [Card] = []
    @Published var selectedID: String?
    @Published var logs: [LogEntry] = []
    @Published var busy = false
    @Published var status = "就绪"
    @Published var progress: Double = 0
    @Published var paths: DestinationPaths = AppModel.loadPaths() {
        didSet { AppModel.savePaths(paths) }
    }
    @Published var policy: ConflictPolicy = .overwrite

    private var kindOverrides: [String: String] = AppModel.loadOverrides()
    private var volumeSignature = ""

    var selectedCard: Card? {
        cards.first { $0.id == selectedID }
    }

    // MARK: 初始化

    init() {
        // 不在初始化时扫描磁盘：SwiftUI 正在构建视图树，
        // 此时同步调用 diskutil 会重入主线程导致崩溃。由视图 onAppear 触发。
    }

    // MARK: 日志

    func log(_ text: String, _ level: LogEntry.Level = .info) {
        DispatchQueue.main.async {
            self.logs.append(LogEntry(time: Date(), text: text, level: level))
            if self.logs.count > 400 { self.logs.removeFirst(self.logs.count - 400) }
        }
    }

    func clearLogs() {
        DispatchQueue.main.async { self.logs.removeAll() }
    }

    // MARK: 存储卡发现

    /// 供定时器调用：仅在 /Volumes 发生变化时重新扫描
    func autoRefresh() {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: "/Volumes") else { return }
        let sig = names.sorted().joined(separator: "|")
        if sig != volumeSignature { refreshCards() }
    }

    func refreshCards() {
        // diskutil 是同步子进程，必须放在后台线程，避免阻塞 / 重入主线程
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.scanCards()
        }
    }

    private func scanCards() {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/Volumes")
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else {
            log("无法读取 /Volumes 目录", .error)
            return
        }
        volumeSignature = names.sorted().joined(separator: "|")

        var found: [Card] = []
        for name in names {
            let url = root.appendingPathComponent(name)
            let info = diskInfo(url)
            let detected = detectKind(root: url, volumeName: name)
            let override = kindOverrides[info.uuid] ?? kindOverrides[name]
            let kind = CardKind(rawValue: override ?? "") ?? detected
            found.append(Card(id: url.path, name: name, path: url,
                              removable: info.removable || info.ejectable,
                              uuid: info.uuid, kind: kind))
        }
        found.sort {
            if $0.removable != $1.removable { return $0.removable }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        DispatchQueue.main.async {
            let previousID = self.selectedID
            self.cards = found
            if previousID == nil || !found.contains(where: { $0.id == previousID }) {
                self.selectedID = found.first(where: { $0.removable })?.id ?? found.first?.id
            }
        }
    }

    func setKind(_ kind: CardKind, for cardID: String) {
        guard let index = cards.firstIndex(where: { $0.id == cardID }) else { return }
        cards[index].kind = kind
        let card = cards[index]
        if !card.uuid.isEmpty { kindOverrides[card.uuid] = kind.rawValue }
        kindOverrides[card.name] = kind.rawValue
        AppModel.saveOverrides(kindOverrides)
        log("\(card.name) 已标记为 \(kind.rawValue) 卡", .info)
    }

    private struct DiskInfo {
        var removable = false
        var ejectable = false
        var uuid = ""
    }

    private func diskInfo(_ url: URL) -> DiskInfo {
        var result = DiskInfo()
        let out = run("/usr/sbin/diskutil", ["info", "-plist", url.path])
        guard let data = out.stdout.data(using: .utf8),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
        else { return result }
        result.removable = plist["Removable"] as? Bool ?? false
        result.ejectable = plist["Ejectable"] as? Bool ?? false
        result.uuid = plist["VolumeUUID"] as? String ?? ""
        return result
    }

    /// 自动推断卡类型：存在 CFA 特征目录/卷标则判为 CFA，否则默认 SD（可手动改）
    private func detectKind(root: URL, volumeName: String) -> CardKind {
        let fm = FileManager.default
        func has(_ relative: String) -> Bool {
            fm.fileExists(atPath: root.appendingPathComponent(relative).path)
        }
        let lower = volumeName.lowercased()
        if has("Sony/PRO/LUT") || has("导入") || lower.contains("cfa")
            || lower.contains("cfexpress") || lower.contains("cfe") {
            return .cfa
        }
        return .sd
    }

    // MARK: 本地文件导入

    func importFiles(_ inputs: [URL]) {
        guard let card = selectedCard else {
            log("请先在上方选择一张存储卡", .error)
            return
        }
        let files = collectMediaFiles(inputs)
        guard !files.isEmpty else {
            log("未找到 .json / .wav / .cube 文件", .warning)
            return
        }
        runInBackground { [weak self] in
            self?.performImport(files, to: card)
        }
    }

    // MARK: 网址下载 + 解压 + 导入

    func importURL(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            log("请输入有效的 http / https 网址", .error)
            return
        }
        guard let card = selectedCard else {
            log("请先在上方选择一张存储卡", .error)
            return
        }

        log("开始下载：\(trimmed)")
        runInBackground { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            let workDir = fm.temporaryDirectory.appendingPathComponent("CardPilot-" + UUID().uuidString, isDirectory: true)
            do {
                try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: workDir) }

                let semaphore = DispatchSemaphore(value: 0)
                var downloaded: URL?
                var downloadError: Error?
                let task = URLSession.shared.downloadTask(with: url) { temp, _, error in
                    downloaded = temp
                    downloadError = error
                    semaphore.signal()
                }
                task.resume()
                semaphore.wait()

                if let error = downloadError { throw error }
                guard let temp = downloaded else {
                    throw NSError(domain: "CardPilot", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "下载未返回文件"])
                }

                var filename = url.lastPathComponent
                if filename.isEmpty || filename == "/" { filename = "download" }
                let saved = workDir.appendingPathComponent(filename)
                if fm.fileExists(atPath: saved.path) { try? fm.removeItem(at: saved) }
                try fm.moveItem(at: temp, to: saved)
                self.log("下载完成：\(filename)")

                let lowerName = filename.lowercased()
                let isArchive = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "tbz", "txz"].contains((filename as NSString).pathExtension.lowercased())
                    || lowerName.hasSuffix(".tar.gz") || lowerName.hasSuffix(".tar.bz2")

                let scanDir: URL
                if isArchive {
                    scanDir = workDir.appendingPathComponent("extracted", isDirectory: true)
                    try fm.createDirectory(at: scanDir, withIntermediateDirectories: true)
                    self.log("解压中：\(filename)")
                    try self.extract(saved, to: scanDir)
                } else if self.isMedia(saved) {
                    scanDir = workDir
                } else {
                    throw NSError(domain: "CardPilot", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "不支持的文件类型：\(filename)"])
                }

                let files = self.collectMediaFiles([scanDir])
                guard !files.isEmpty else {
                    throw NSError(domain: "CardPilot", code: 3,
                                  userInfo: [NSLocalizedDescriptionKey: "压缩包内没有找到 .json / .wav / .cube 文件"])
                }
                self.log("压缩包内找到 \(files.count) 个可导入文件")
                self.performImport(files, to: card)
            } catch {
                self.log("网址导入失败：\(error.localizedDescription)", .error)
            }
        }
    }

    /// 使用 macOS 自带 bsdtar 解压（支持 zip / rar / 7z / tar.gz 等）
    private func extract(_ archive: URL, to dir: URL) throws {
        let result = run("/usr/bin/tar", ["-xf", archive.path, "-C", dir.path])
        if result.status != 0 {
            if collectMediaFiles([dir]).isEmpty {
                let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                throw NSError(domain: "CardPilot", code: 4,
                              userInfo: [NSLocalizedDescriptionKey: "解压失败：\(detail.isEmpty ? "未知错误（加密压缩包可能不受支持）" : detail)"])
            }
            log("解压过程有警告，但已找到可导入文件", .warning)
        }
    }

    // MARK: 文件收集与复制

    private func isMedia(_ url: URL) -> Bool {
        ["json", "wav", "cube"].contains(url.pathExtension.lowercased())
    }

    private func collectMediaFiles(_ inputs: [URL]) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for input in inputs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: input.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                guard let enumerator = fm.enumerator(at: input,
                        includingPropertiesForKeys: [.isRegularFileKey],
                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                for case let url as URL in enumerator {
                    guard isMedia(url),
                          let value = try? url.resourceValues(forKeys: [.isRegularFileKey]),
                          value.isRegularFile == true else { continue }
                    result.append(url)
                }
            } else if isMedia(input) {
                result.append(input)
            }
        }
        return result
    }

    private func performImport(_ files: [URL], to card: Card) {
        let fm = FileManager.default
        var ok = 0, skipped = 0, failed = 0

        for (index, file) in files.enumerated() {
            let ext = file.pathExtension.lowercased()
            let relative: String
            switch ext {
            case "json": relative = paths.json
            case "wav":  relative = paths.wav
            case "cube": relative = card.kind == .cfa ? paths.cubeCFA : paths.cubeSD
            default: continue
            }

            let directory = card.path.appendingPathComponent(clean(relative))
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                var destination = directory.appendingPathComponent(file.lastPathComponent)
                if fm.fileExists(atPath: destination.path) {
                    switch policy {
                    case .skip:
                        skipped += 1
                        log("跳过（已存在）：\(file.lastPathComponent)", .warning)
                        DispatchQueue.main.async { self.progress = Double(index + 1) / Double(files.count) }
                        continue
                    case .rename:
                        destination = uniqueURL(destination)
                    case .overwrite:
                        try fm.removeItem(at: destination)
                    }
                }
                try fm.copyItem(at: file, to: destination)
                ok += 1
                log("✓ \(ext.uppercased())  \(file.lastPathComponent)  →  \(clean(relative))", .success)
            } catch {
                failed += 1
                log("✗ \(file.lastPathComponent) 导入失败：\(error.localizedDescription)", .error)
            }
            let value = Double(index + 1) / Double(files.count)
            DispatchQueue.main.async { self.progress = value }
        }

        log("导入完成：成功 \(ok)，跳过 \(skipped)，失败 \(failed)", failed == 0 ? .success : .warning)
    }

    private func clean(_ relative: String) -> String {
        relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        let base = (url.deletingPathExtension().lastPathComponent)
        let ext = url.pathExtension
        var candidate = url
        var i = 2
        while fm.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base)_\(i)" : "\(base)_\(i).\(ext)"
            candidate = url.deletingLastPathComponent().appendingPathComponent(name)
            i += 1
        }
        return candidate
    }

    // MARK: 工具

    private func runInBackground(_ work: @escaping () -> Void) {
        DispatchQueue.main.async {
            self.busy = true
            self.progress = 0
            self.status = "处理中…"
        }
        DispatchQueue.global(qos: .userInitiated).async {
            work()
            DispatchQueue.main.async {
                self.busy = false
                self.status = "就绪"
            }
        }
    }

    private func run(_ executable: String, _ arguments: [String]) -> (stdout: String, stderr: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            return ("", error.localizedDescription, -1)
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? "",
                process.terminationStatus)
    }

    // MARK: 持久化

    private static let pathsKey = "CardPilot.paths.v1"
    private static let overridesKey = "CardPilot.kindOverrides.v1"

    private static func loadPaths() -> DestinationPaths {
        guard let data = UserDefaults.standard.data(forKey: pathsKey),
              let decoded = try? JSONDecoder().decode(DestinationPaths.self, from: data) else {
            return DestinationPaths()
        }
        return decoded
    }

    private static func savePaths(_ paths: DestinationPaths) {
        guard let data = try? JSONEncoder().encode(paths) else { return }
        UserDefaults.standard.set(data, forKey: pathsKey)
    }

    private static func loadOverrides() -> [String: String] {
        UserDefaults.standard.dictionary(forKey: overridesKey) as? [String: String] ?? [:]
    }

    private static func saveOverrides(_ overrides: [String: String]) {
        UserDefaults.standard.set(overrides, forKey: overridesKey)
    }
}
