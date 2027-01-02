import SwiftUI
import UIKit

/// 数据备份导出/导入与重置全部数据。
struct DataSettingsView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var sync = SyncService.shared
    let onClose: () -> Void

    @State private var exportDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingImportData: Data?
    @State private var confirmImport = false
    @State private var confirmReset = false
    @State private var importMessage: String?
    @State private var webdavScheme = "https"
    @State private var webdavURL = ""
    @State private var webdavUsername = ""
    @State private var webdavPassword = ""
    @State private var webdavEditing = false

    /// 把已保存的完整地址拆成协议与主机路径，回填到编辑控件。
    private func loadWebDAVFields() {
        let full = sync.webdavURL
        if let range = full.range(of: "://") {
            let scheme = String(full[..<range.lowerBound]).lowercased()
            webdavScheme = (scheme == "http" || scheme == "https") ? scheme : "https"
            webdavURL = String(full[range.upperBound...])
        } else {
            webdavScheme = "https"
            webdavURL = full
        }
        webdavUsername = sync.webdavUsername
        webdavPassword = ""
        webdavEditing = !sync.connected
    }

    var body: some View {
        Form {
            syncSection

            Section {
                Button {
                    if let data = store.exportBackup() {
                        exportDocument = BackupDocument(data: data)
                        showExporter = true
                    }
                } label: {
                    Label("导出数据备份", systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    Label("导入数据备份", systemImage: "square.and.arrow.down")
                }
                .confirmationDialog(
                    "导入备份并覆盖当前数据？",
                    isPresented: $confirmImport,
                    titleVisibility: .visible
                ) {
                    if sync.enabled {
                        Button("仅恢复本机（关闭 WebDAV）") {
                            if let data = pendingImportData {
                                performImport(data, syncToCloud: false)
                            }
                            pendingImportData = nil
                        }
                        Button("导入并覆盖云端", role: .destructive) {
                            if let data = pendingImportData {
                                performImport(data, syncToCloud: true)
                            }
                            pendingImportData = nil
                        }
                    } else {
                        Button("导入并覆盖", role: .destructive) {
                            if let data = pendingImportData {
                                performImport(data, syncToCloud: false)
                            }
                            pendingImportData = nil
                        }
                    }
                    Button("取消", role: .cancel) { pendingImportData = nil }
                } message: {
                    Text(importConfirmationMessage)
                }
            } header: {
                Text("数据备份")
            }

            Section {
                Toggle("自动备份到「文件」", isOn: Binding(
                    get: { store.settings.autoBackupEnabled },
                    set: { enabled in
                        store.updateSettings { $0.autoBackupEnabled = enabled }
                    }
                ))
            } header: {
                Text("自动备份")
            }

            Section {
                Button("重置全部数据", role: .destructive) {
                    confirmReset = true
                }
                .confirmationDialog(
                    "重置全部数据？",
                    isPresented: $confirmReset,
                    titleVisibility: .visible
                ) {
                    Button("重置全部数据", role: .destructive) {
                        store.resetAllData()
                        onClose()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text(resetConfirmationMessage)
                }
            } header: {
                Text("重置")
            }
        }
        .navigationTitle("备份与重置")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: backupFileName
        ) { result in
            switch result {
            case .success:
                importMessage = "备份已导出。"
            case .failure(let error):
                importMessage = "导出失败：\(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    pendingImportData = data
                    confirmImport = true
                } else {
                    importMessage = "无法读取所选文件。"
                }
            case .failure(let error):
                importMessage = "导入失败：\(error.localizedDescription)"
            }
        }
        .alert("数据备份", isPresented: Binding(
            get: { importMessage != nil },
            set: { if !$0 { importMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
        .onAppear {
            loadWebDAVFields()
        }
        .onChange(of: sync.mode) { _, newMode in
            if newMode == .webdav {
                loadWebDAVFields()
            }
        }
    }

    private var syncSection: some View {
        Section {
            Picker("同步方式", selection: Binding(
                get: { sync.mode },
                set: { sync.setMode($0) }
            )) {
                Text("关闭").tag(SyncMode.off)
                Text("WebDAV").tag(SyncMode.webdav)
            }
            if sync.mode == .webdav {
                webdavSyncRows
            }
            if sync.mode != .off, let error = sync.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
            }
        } header: {
            Text("多设备同步")
        } footer: {
            syncFooter
        }
    }

    @ViewBuilder private var webdavSyncRows: some View {
        if sync.connected && !webdavEditing {
            LabeledContent("同步位置") {
                Text(sync.webdavDisplayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            LabeledContent("用户名", value: sync.webdavUsername.isEmpty ? "匿名" : sync.webdavUsername)
            lastSyncedRow
            syncNowRow
            Button("修改配置") {
                loadWebDAVFields()
                webdavEditing = true
            }
            Button("清除 WebDAV 配置", role: .destructive) {
                sync.forgetWebDAV()
                webdavScheme = "https"
                webdavURL = ""
                webdavUsername = ""
                webdavPassword = ""
                webdavEditing = true
            }
        } else {
            Picker("协议", selection: $webdavScheme) {
                Text("HTTPS").tag("https")
                Text("HTTP").tag("http")
            }
            .pickerStyle(.segmented)
            TextField("服务器地址", text: $webdavURL, prompt: Text("如 dav.example.com:53317/NihonList"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("用户名", text: $webdavUsername)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(
                "应用密码",
                text: $webdavPassword,
                prompt: Text(webdavPasswordPrompt)
            )
            Button(sync.connected ? "重新连接" : "连接并同步") {
                if sync.connectWebDAV(url: currentWebDAVURL, username: webdavUsername, password: webdavPassword) {
                    webdavPassword = ""
                    webdavEditing = false
                }
            }
            if sync.connected {
                Button("取消") {
                    webdavPassword = ""
                    webdavEditing = false
                }
            }
        }
    }

    /// 兼容用户粘贴带协议的地址，避免拼出 https://http://...。
    private var currentWebDAVURL: String {
        let host = webdavURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if host.contains("://") {
            return host
        }
        return "\(webdavScheme)://\(host)"
    }

    private var webdavPasswordPrompt: String {
        guard sync.hasWebDAVPassword else { return "应用密码（非登录密码）" }
        guard !webdavURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "应用密码（非登录密码）"
        }
        return sync.canReuseSavedPassword(url: currentWebDAVURL, username: webdavUsername)
            ? "已保存，留空则沿用"
            : "地址或账号已变化，请重新输入密码"
    }

    @ViewBuilder private var lastSyncedRow: some View {
        if let last = sync.lastSyncedAt {
            LabeledContent("上次同步", value: syncStatusText(last))
        }
    }

    private var syncNowRow: some View {
        Button {
            sync.syncNow()
        } label: {
            HStack(spacing: 8) {
                Text("立即同步")
                    .foregroundStyle(sync.isSyncing ? .secondary : .primary)
                Spacer(minLength: 8)
                ZStack {
                    if sync.isSyncing {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .frame(width: 18, height: 18)
            }
        }
        .disabled(sync.isSyncing)
    }

    @ViewBuilder private var syncFooter: some View {
        switch sync.mode {
        case .off:
            Text("数据默认只保存在本机；选择 WebDAV 后可在自己的多台设备之间同步，不需要注册账号。")
        case .webdav:
            Text("推荐使用 asgi-webdav 搭建同步服务；选择 HTTPS 或 HTTP 协议，填写主机与路径（如 dav.example.com:53317/NihonList），每台设备填同一地址。")
        }
    }

    private func syncStatusText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = Calendar.current.isDateInToday(date) ? "今天 HH:mm" : "MM-dd HH:mm"
        let time = formatter.string(from: date)
        if let outcome = sync.lastOutcome, !outcome.isEmpty {
            return "\(time) · \(outcome)"
        }
        return time
    }

    private func performImport(_ data: Data, syncToCloud: Bool) {
        if !syncToCloud, sync.enabled {
            sync.setMode(.off)
        }
        let result = store.importBackup(from: data, notifySync: syncToCloud)
        switch result {
        case .success:
            importMessage = syncToCloud
                ? "导入成功，已恢复全部数据。"
                : "导入成功，已恢复本机数据，WebDAV 同步已关闭。"
        case .invalid:
            importMessage = "该文件不是有效的备份文件。"
        case .unsupportedVersion:
            importMessage = "备份文件版本较新，请先更新 App。"
        }
    }

    private var importConfirmationMessage: String {
        if sync.enabled {
            return "当前的全部学习数据、练习作答与设置将被备份文件中的内容替换。选择“导入并覆盖云端”会随 WebDAV 同步覆盖其他设备；选择“仅恢复本机”会关闭 WebDAV 同步。"
        }
        return "当前的全部学习数据、练习作答与设置将被备份文件中的内容替换。"
    }

    private var resetConfirmationMessage: String {
        if sync.enabled {
            return "所有词库的学习计划、打卡记录、考试记录、练习作答、学习统计、生词本、手动添加的单词与设置都会被清空，且无法恢复；清空结果还会随 WebDAV 同步到云端及其他设备。"
        }
        return "所有词库的学习计划、打卡记录、考试记录、练习作答、学习统计、生词本、手动添加的单词与设置都会被清空，且无法恢复。"
    }

    private var backupFileName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "NihonList-backup-\(formatter.string(from: Date()))"
    }
}
