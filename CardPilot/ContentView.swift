import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var urlText = ""
    @State private var dropTargeted = false
    @State private var showPaths = false

    private let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    cardSection
                    localFileSection
                    urlSection
                    rulesSection
                    logSection
                }
                .padding(20)
            }
            footer
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { model.refreshCards() }
        .onReceive(timer) { _ in model.autoRefresh() }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.plus")
                .font(.system(size: 26))
                .foregroundColor(.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("CardPilot").font(.system(size: 18, weight: .bold))
                Text("存储卡素材自动归类工具").font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if let card = model.selectedCard {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("当前目标").font(.caption2).foregroundColor(.secondary)
                    HStack(spacing: 6) {
                        Text(card.name).font(.subheadline.weight(.semibold))
                        kindBadge(card.kind)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func kindBadge(_ kind: CardKind) -> some View {
        Text(kind.rawValue)
            .font(.caption2.bold())
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(kind == .cfa ? Color.orange.opacity(0.18) : Color.blue.opacity(0.16))
            .foregroundColor(kind == .cfa ? .orange : .blue)
            .cornerRadius(5)
    }

    // MARK: - 1 存储卡

    private var cardSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(number: "1", title: "选择目标存储卡",
                         subtitle: "自动扫描已连接磁盘，可手动切换 CFA / SD")

            if model.cards.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive")
                    Text("没有检测到磁盘，请插入存储卡后点击「重新扫描」")
                        .font(.subheadline).foregroundColor(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
            } else {
                VStack(spacing: 6) {
                    ForEach(model.cards) { card in
                        cardRow(card)
                    }
                }
                HStack {
                    Button {
                        model.refreshCards()
                    } label: {
                        Label("重新扫描", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(model.busy)
                    Spacer()
                    if model.selectedCard != nil {
                        Text("识别结果仅供参考，不符请手动切换")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private func cardRow(_ card: Card) -> some View {
        let selected = card.id == model.selectedID
        return HStack(spacing: 8) {
            Button { model.selectedID = card.id } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selected ? .accentColor : .secondary)
                        .imageScale(.large)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(card.name).font(.subheadline.weight(.semibold))
                            if card.removable {
                                Text("可弹出")
                                    .font(.caption2)
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(Color.green.opacity(0.14))
                                    .foregroundColor(.green)
                                    .cornerRadius(4)
                            }
                        }
                        Text(card.path.path)
                            .font(.caption).foregroundColor(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Picker("", selection: Binding(
                get: { card.kind },
                set: { model.setKind($0, for: card.id) }
            )) {
                ForEach(CardKind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 116)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(selected ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    // MARK: - 2 本地文件

    private var localFileSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(number: "2", title: "导入本地文件",
                         subtitle: "支持 .json / .wav / .cube，可多选文件或整个文件夹")

            VStack(spacing: 8) {
                Image(systemName: dropTargeted ? "arrow.down.circle.fill" : "folder.badge.plus")
                    .font(.system(size: 28))
                    .foregroundColor(dropTargeted ? .accentColor : .secondary)
                Text("把文件拖到这里").font(.subheadline.weight(.medium))
                HStack(spacing: 6) {
                    Text("或者").font(.caption).foregroundColor(.secondary)
                    Button("选择文件 / 文件夹…") { chooseFiles() }
                        .disabled(model.busy)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 112)
            .background(dropTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .foregroundColor(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.45))
            )
            .cornerRadius(10)
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                var urls: [URL] = []
                let group = DispatchGroup()
                for provider in providers {
                    group.enter()
                    _ = provider.loadObject(ofClass: URL.self) { object, _ in
                        if let url = object { urls.append(url) }
                        group.leave()
                    }
                }
                group.notify(queue: .main) { model.importFiles(urls) }
                return true
            }
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "选择要导入的文件"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.message = "支持 JSON / WAV / CUBE 文件或包含它们的文件夹"
        guard panel.runModal() == .OK else { return }
        model.importFiles(panel.urls)
    }

    // MARK: - 3 网址

    private var urlSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(number: "3", title: "从网址导入压缩包",
                         subtitle: "自动下载解压，再把各类文件放进对应目录")

            HStack(spacing: 8) {
                TextField("https://example.com/luts.zip", text: $urlText)
                    .textFieldStyle(.roundedBorder)
                    .disableAutocorrection(true)
                Button {
                    model.importURL(urlText)
                } label: {
                    Label("下载并导入", systemImage: "square.and.arrow.down")
                }
                .disabled(model.busy || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("支持 zip / rar / 7z / tar.gz / tgz / bz2 / xz，也支持直接下载单个 json / wav / cube 文件")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    // MARK: - 4 规则

    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(number: "4", title: "目标路径规则",
                         subtitle: "路径相对于存储卡根目录，不存在的文件夹会自动创建")

            VStack(alignment: .leading, spacing: 6) {
                ruleLine(icon: "doc.badge.gearshape", label: "JSON",
                         value: model.paths.json)
                ruleLine(icon: "waveform", label: "WAV",
                         value: model.paths.wav)
                ruleLine(icon: "cube.transparent", label: "CUBE · SD",
                         value: model.paths.cubeSD)
                ruleLine(icon: "cube.transparent", label: "CUBE · CFA",
                         value: model.paths.cubeCFA)
            }
            .font(.caption)

            DisclosureGroup("修改这些路径", isExpanded: $showPaths) {
                VStack(alignment: .leading, spacing: 8) {
                    pathRow("JSON", value: model.paths.json) { model.paths.json = $0 }
                    pathRow("WAV", value: model.paths.wav) { model.paths.wav = $0 }
                    pathRow("CUBE · SD", value: model.paths.cubeSD) { model.paths.cubeSD = $0 }
                    pathRow("CUBE · CFA", value: model.paths.cubeCFA) { model.paths.cubeCFA = $0 }
                    HStack {
                        Spacer()
                        Button("恢复默认") {
                            model.paths = DestinationPaths()
                        }
                        .font(.caption)
                    }
                }
                .padding(.top, 10)
            }
            .font(.subheadline)

            HStack(spacing: 8) {
                Text("同名文件").font(.caption).foregroundColor(.secondary)
                Picker("", selection: $model.policy) {
                    ForEach(ConflictPolicy.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(width: 160)
            }
        }
    }

    private func ruleLine(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18)
            Text(label).frame(width: 82, alignment: .leading).foregroundColor(.secondary)
            Text(value).font(.caption.monospaced())
            Spacer(minLength: 0)
        }
    }

    private func pathRow(_ title: String, value: String, set: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption).frame(width: 82, alignment: .leading)
            TextField("", text: Binding(get: { value }, set: set))
                .textFieldStyle(.roundedBorder)
                .font(.caption)
        }
    }

    // MARK: - 5 日志

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle(number: "5", title: "运行日志", subtitle: nil)
                Spacer()
                Button("清空") { model.clearLogs() }.font(.caption)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(model.logs) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(timeString(entry.time))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundColor(.secondary)
                                Text(entry.text)
                                    .font(.caption)
                                    .foregroundColor(color(for: entry.level))
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                            .id(entry.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 150)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor))
                .cornerRadius(8)
                .onChange(of: model.logs.count) { _, _ in
                    if let last = model.logs.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        case .info: return .primary
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    // MARK: - 底栏

    private var footer: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.busy ? Color.orange : Color.green)
                .frame(width: 8, height: 8)
            Text(model.status).font(.caption).foregroundColor(.secondary)
            if model.busy {
                ProgressView(value: model.progress).frame(width: 180)
            }
            Spacer()
            Text("CardPilot · 本地处理，文件不会上传到任何服务器")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sectionTitle(number: String, title: String, subtitle: String?) -> some View {
        HStack(spacing: 8) {
            Text(number)
                .font(.caption.bold())
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(Color.accentColor)
                .cornerRadius(6)
            Text(title).font(.headline)
            if let subtitle {
                Text(subtitle).font(.caption).foregroundColor(.secondary)
            }
        }
    }
}
