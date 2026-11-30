import SwiftUI
import Combine
import WebKit
import PhotosUI
import CryptoKit
import ImageIO
import Vision
import UniformTypeIdentifiers

enum ToolModeAccess {
    static func canUseTool(_ id: String, developMode: Bool, invoiceMode: Bool = false) -> Bool {
        id != "mobile-invoice" || developMode || invoiceMode
    }
    static func canUseAdvancedPanorama(panoramaMode: Bool, developMode: Bool) -> Bool {
        panoramaMode || developMode
    }
}

struct DownloadTool: Codable, Identifiable {
    let id: String
    let title: String
    let summary: String
    let version: String
    let sha256: String

    var isGame:Bool { ["luma-sort","sudoku-game","color-lines"].contains(id) }

    var isEmbeddedMediaFeature: Bool { ["video-gif", "video-editor", "audio-editor", "3d-editor", "video-compressor", "audio-compressor", "photo-compressor", "pdf-editor", "panorama-video"].contains(id) }

    var moduleID: String { "downloaded:" + id }

    var usesInvoiceToolbar: Bool {
        id == "mobile-invoice" && version.compare("1.0.2", options: .numeric) != .orderedAscending
    }

    var icon: String {
        switch id {
        case "video-gif": return "film"
        case "mobile-invoice": return "doc.text"
        case "drawing-board": return "pencil.and.outline"
        case "mind-map": return "point.3.connected.trianglepath.dotted"
        case "panorama-video", "panorama-editor": return "pano"
        case "music-player": return "music.note.list"
        case "audio-editor": return "waveform.path"
        case "video-editor": return "slider.horizontal.3"
        case "3d-editor": return "move.3d"
        case "shadowrocket-config", "clash-yaml", "proxy-client": return "network"
        case "fingerprint-browser": return "person.crop.rectangle"
        case "authenticator": return "lock.rotation"
        case "luma-sort": return "drop.fill"
        case "color-lines": return "circle.grid.3x3.fill"
        case "sudoku-game": return "square.grid.3x3"
        case "excel-editor": return "tablecells"
        case "ppt-editor": return "rectangle.on.rectangle"
        case "pdf-editor": return "pencil.and.outline"
        case "video-compressor","audio-compressor","photo-compressor": return "arrow.down.right.and.arrow.up.left"
        default: return "puzzlepiece.extension"
        }
    }

    func allowsExport(extension fileExtension: String) -> Bool {
        switch id {
        case "shadowrocket-config": return fileExtension == "conf"
        case "clash-yaml": return ["yaml","yml"].contains(fileExtension)
        case "proxy-config-converter": return ["yaml","yml","conf"].contains(fileExtension)
        case "drawing-board": return ["png", "json"].contains(fileExtension)
        case "mind-map": return ["json", "svg", "md"].contains(fileExtension)
        case "panorama-editor": return ["png","jpg","jpeg"].contains(fileExtension)
        case "mobile-invoice","excel-editor": return fileExtension == "xlsx"
        case "ppt-editor": return fileExtension == "pptx"
        case "video-gif": return fileExtension == "gif"
        default: return false
        }
    }

    var isValid: Bool {
        id.range(of: #"^[a-z0-9][a-z0-9-]{0,63}$"#, options: .regularExpression) != nil &&
        sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil &&
        (1...80).contains(title.count) && summary.count <= 240 && (1...32).contains(version.count)
    }
}


enum ToolLocalState {
    static let keys = ["mobile-invoice":"invoice-export-filenames-v1", "mind-map":"mind-map-v1", "clash-yaml":"clash-yaml-editor-v1", "shadowrocket-config":"shadowrocket-config-studio-v4", "color-lines":"color-lines-v1", "luma-sort":"luma-sort-v1", "sudoku-game":"sudoku-game-v1", "proxy-client":"proxy-client-v1", "fingerprint-browser":"profile-browser-routing-v1", "authenticator":"authenticator-vault-v1"]
    static let limit = 512 * 1024
    private static func file(_ id:String) -> URL? {
        guard keys[id] != nil else { return nil }
        return FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("DownloadedToolState",isDirectory:true).appendingPathComponent(id+".json")
    }
    static func load(_ id:String) -> [String:String] {
        guard let url=file(id) else{return [:]}
        let migration="downloaded-game-migrated-"+id
        if let data=try? Data(contentsOf:url),data.count<=limit,
           let stored=try? JSONDecoder().decode([String:String].self,from:data){
            if ["luma-sort","sudoku-game","color-lines"].contains(id){UserDefaults.standard.set(true,forKey:migration)}
            return stored.filter{$0.key==keys[id]}
        }
        // One-time transfer only. LocalLANGame keeps its separate native progress thereafter.
        let legacy=["luma-sort":"nativeWaterSortProgress","sudoku-game":"nativeSudokuProgress"]
        guard let oldKey=legacy[id],!UserDefaults.standard.bool(forKey:migration) else{return [:]}
        UserDefaults.standard.set(true,forKey:migration)
        guard let data=UserDefaults.standard.data(forKey:oldKey),data.count<=limit,
              var value=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],let key=keys[id] else{return [:]}
        if id=="sudoku-game"{value["schemaVersion"]=1;value["seconds"]=0;value["history"]=[]}
        guard let converted=try? JSONSerialization.data(withJSONObject:value),converted.count<=limit,
              let text=String(data:converted,encoding:.utf8) else{return [:]}
        do{try save(id,key:key,value:text)}catch{return [:]}
        return [key:text]
    }
    static func save(_ id:String,key:String,value:String) throws {
        guard keys[id]==key,value.utf8.count<=limit,let url=file(id) else { throw DownloadToolError.invalidFile }
        let data=try JSONEncoder().encode([key:value])
        guard data.count<=limit else { throw DownloadToolError.invalidFile }
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        var values=URLResourceValues();values.isExcludedFromBackup=true
        var protectedURL=url;try protectedURL.setResourceValues(values)
    }
    static func remove(_ id:String) { if ["luma-sort","sudoku-game","color-lines"].contains(id){UserDefaults.standard.set(true,forKey:"downloaded-game-migrated-"+id)}; if let url=file(id) { try? FileManager.default.removeItem(at:url) } }
}

private struct ToolCatalog: Codable {
    let schemaVersion: Int
    let tools: [DownloadTool]
    let release: String?

    init(data: Data) throws {
        guard data.count <= 128 * 1024 else { throw DownloadToolError.invalidCatalog }
        self = try JSONDecoder().decode(Self.self, from: data)
        guard schemaVersion == 1, release == nil || release!.range(of: "^[a-f0-9]{40}$", options: .regularExpression) != nil, tools.count <= 100, tools.allSatisfy(\.isValid),
              Set(tools.map(\.id)).count == tools.count else { throw DownloadToolError.invalidCatalog }
    }
}

private enum DownloadToolError: LocalizedError {
    case invalidCatalog, invalidURL, invalidDownload, checksum, invalidFile, unavailable
    var errorDescription: String? {
        switch self {
        case .invalidCatalog: return "The tool catalog is invalid."
        case .invalidURL: return "The official tool download URL is invalid."
        case .invalidDownload: return "The download failed or exceeded the size limit."
        case .checksum: return "The download does not match the catalog checksum."
        case .invalidFile: return "The tool sent an invalid or oversized file."
        case .unavailable: return "The tool package is unavailable."
        }
    }
}

@MainActor
final class DownloadToolStore: ObservableObject {
    @Published private(set) var installed: [DownloadTool] = []
    @Published private(set) var catalog: [DownloadTool] = []
    @Published private(set) var busy = false
    @Published var error: String?
    private var remoteBase: URL?
    private var fallbackBase: URL?
    private let fileManager = FileManager.default
    private let webCatalogURL = URL(string: "https://neongird.cc/api/releases/lidar-tools/manifest.json")!
    private let catalogURL = URL(string: "https://raw.githubusercontent.com/jiezhi-moon/lidar-tools/HEAD/manifest.json")!

    private var folder: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InstalledTools", isDirectory: true)
    }
    private var index: URL { folder.appendingPathComponent("installed.json") }

    func url(for tool: DownloadTool) -> URL {
        folder.appendingPathComponent(tool.id, isDirectory: true)
            .appendingPathComponent(tool.sha256, isDirectory: true)
            .appendingPathComponent("index.html")
    }

    init() {
        if let data = try? Data(contentsOf: index),
           let tools = try? JSONDecoder().decode([DownloadTool].self, from: data) {
            installed = tools.filter { $0.isValid && fileManager.fileExists(atPath: url(for: $0).path) }
        }
    }

    private func allowedURL(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased() else { return false }
        if host.range(of: "^[a-f0-9]{32}\\.us\\.r2\\.cloudflarestorage\\.com$", options: .regularExpression) != nil {
            return url.path.hasPrefix("/neongrid-releases/")
        }
        return host == "neongird.cc" || host == "raw.githubusercontent.com" || host.hasSuffix(".github.io")
    }

    private func fetch(_ url: URL, limit: Int) async throws -> Data {
        guard allowedURL(url) else { throw DownloadToolError.invalidURL }
        let websiteRelease = url.host == "neongird.cc" && url.path.hasPrefix("/api/releases/")
        let modes: [String?] = websiteRelease ? ["auto", "web"] : [nil]
        var lastError: Error = DownloadToolError.invalidDownload
        for mode in modes {
            do {
                var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
                var query = (components.queryItems ?? []).filter { $0.name != "tool-check" && $0.name != "transport" }
                query.append(URLQueryItem(name: "tool-check", value: UUID().uuidString))
                if let mode { query.append(URLQueryItem(name: "transport", value: mode)) }
                components.queryItems = query
                var request = URLRequest(url: components.url!)
                request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                request.timeoutInterval = 30
                request.cachePolicy = .reloadIgnoringLocalCacheData
                let (temporary, response) = try await URLSession.shared.download(for: request)
                defer { try? fileManager.removeItem(at: temporary) }
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                      let finalURL = response.url, allowedURL(finalURL),
                      finalURL.host == url.host || (websiteRelease && finalURL.host?.hasSuffix(".us.r2.cloudflarestorage.com") == true),
                      let bytes = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      (1...limit).contains(bytes) else { throw DownloadToolError.invalidDownload }
                return try Data(contentsOf: temporary)
            } catch { lastError = error }
        }
        throw lastError
    }

    func refresh() async {
        guard !busy else { return }
        error = nil
        catalog = []
        remoteBase = nil
        fallbackBase = nil
        busy = true
        defer { busy = false }
        do {
            do {
                let manifest = try ToolCatalog(data: await fetch(webCatalogURL, limit: 128 * 1024))
                catalog = manifest.tools
                let base = webCatalogURL.deletingLastPathComponent()
                remoteBase = manifest.release.map { base.appendingPathComponent($0) } ?? base
                fallbackBase = manifest.release.flatMap { URL(string: "https://raw.githubusercontent.com/jiezhi-moon/lidar-tools/" + $0 + "/") } ?? catalogURL.deletingLastPathComponent()
            } catch {
                catalog = try ToolCatalog(data: await fetch(catalogURL, limit: 128 * 1024)).tools
                remoteBase = catalogURL.deletingLastPathComponent()
                fallbackBase = remoteBase
            }
        } catch {
            self.error = "Unable to load the tool catalog. " + error.localizedDescription
        }
    }

    func availableRows(developMode: Bool, invoiceMode: Bool = false) -> [DownloadTool] {
        let catalogIDs = Set(catalog.map(\.id))
        return (catalog + installed.filter { !catalogIDs.contains($0.id) })
            .filter { $0.id != "proxy-client" && ToolModeAccess.canUseTool($0.id, developMode: developMode, invoiceMode: invoiceMode) }
    }

    func update(for current: DownloadTool) -> DownloadTool? {
        guard let candidate = catalog.first(where: { $0.id == current.id }),
              candidate.sha256 != current.sha256,
              candidate.version.compare(current.version, options: .numeric) != .orderedAscending else { return nil }
        return candidate
    }

    func install(_ tool: DownloadTool) async {
        guard !busy, tool.isValid else { return }
        busy = true
        defer { busy = false }
        error = nil
        do {
            guard ToolModeAccess.canUseTool(tool.id, developMode: UserDefaults.standard.bool(forKey: "isProModeUnlocked") || DeviceAuthorization.shared.developAccess, invoiceMode: DeviceAuthorization.shared.canUse(.invoice)),
                  let remoteBase,
                  catalog.contains(where: { $0.id == tool.id && $0.sha256 == tool.sha256 && $0.version == tool.version })
            else { throw DownloadToolError.unavailable }
            let data: Data
            do {
                data = try await fetch(remoteBase.appendingPathComponent(tool.id + ".html"), limit: 16 * 1024 * 1024)
            } catch {
                guard remoteBase.host == "neongird.cc" else { throw error }
                data = try await fetch((fallbackBase ?? catalogURL.deletingLastPathComponent()).appendingPathComponent(tool.id + ".html"), limit: 16 * 1024 * 1024)
            }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == tool.sha256 else { throw DownloadToolError.checksum }
            let target = url(for: tool)
            try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
            let previous = installed.first { $0.id == tool.id }
            let updated = installed.filter { $0.id != tool.id } + [tool]
            try JSONEncoder().encode(updated).write(to: index, options: .atomic)
            installed = updated
            if let previous, previous.sha256 != tool.sha256 {
                try? fileManager.removeItem(at: url(for: previous).deletingLastPathComponent())
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func remove(_ tool: DownloadTool) {
        guard !busy else { return }
        do {
            let remaining = installed.filter { $0.id != tool.id }
            try JSONEncoder().encode(remaining).write(to: index, options: .atomic)
            installed = remaining
            ToolLocalState.remove(tool.id)
            if tool.id == "music-player" { MusicPlayback.shared.stop() }
            try fileManager.removeItem(at: url(for: tool).deletingLastPathComponent().deletingLastPathComponent())
        } catch { self.error = error.localizedDescription }
    }
}

enum DownloadCatalogKind:CaseIterable {
    case tools,games
    var title:String {self == .games ? "Download Games":"Download Tools"}
    var sectionTitle:String {self == .games ? "Available Games":"Available Tools"}
    func includes(_ tool:DownloadTool)->Bool {tool.isGame == (self == .games)}
}

struct DownloadToolsView:View {
    @ObservedObject var store:DownloadToolStore
    var focusToolID:String? = nil
    var body:some View {DownloadCatalogView(store:store,category:.tools,focusToolID:focusToolID)}
}

struct DownloadGamesView:View {
    @ObservedObject var store:DownloadToolStore
    var body:some View {DownloadCatalogView(store:store,category:.games)}
}

private struct DownloadCatalogView: View {

    @ObservedObject var store: DownloadToolStore
    let category:DownloadCatalogKind
    var focusToolID: String? = nil
    @ObservedObject private var authorization = DeviceAuthorization.shared
    @AppStorage("isProModeUnlocked") private var permanentDevelopAccess = false
    private var isDevelopModeUnlocked: Bool { permanentDevelopAccess || authorization.developAccess }
    @State private var deleting: DownloadTool?

    var body: some View {
        ScrollViewReader { proxy in
        List {
            if let focusToolID {
                Section { Text(focusToolID == "3d-editor" ? "Download 3D Editor to open it from 3D Model." : focusToolID == "audio-editor" ? "Download Audio Editor to open it from Audio." : focusToolID == "video-editor" ? "Download Video Editor to open it from Video." : "Download Video to GIF to open it from Video.").font(.footnote) }
            }
            Section(category.sectionTitle) {
                ForEach(store.availableRows(developMode: isDevelopModeUnlocked, invoiceMode: authorization.canUse(.invoice)).filter(category.includes)) { tool in
                    let current = store.installed.first { $0.id == tool.id }
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(tool.title, systemImage: tool.icon).font(.headline)
                            Text(tool.summary).font(.footnote).foregroundStyle(.secondary)
                            if let current {
                                Text("Installed: \(current.version)").font(.caption2).foregroundStyle(.secondary)
                            }
                            if store.catalog.contains(where: { $0.id == tool.id }) {
                                Text("Latest: \(tool.version)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if let current {
                            if let update = store.update(for: current) {
                                Button("Update") { Task { await store.install(update) } }
                                    .buttonStyle(.bordered)
                                    .disabled(store.busy)
                            }
                            Button("Delete", role: .destructive) { deleting = current }
                                .buttonStyle(.bordered)
                                .disabled(store.busy)
                        } else {
                            Button("Download") { Task { await store.install(tool) } }
                                .buttonStyle(.bordered)
                                .disabled(store.busy)
                        }
                    }.id(tool.id)
                }
                if store.busy { ProgressView() }
            }
        }
        .navigationTitle(category.title)
        .task {
            await store.refresh()
            if let focusToolID { withAnimation { proxy.scrollTo(focusToolID, anchor: .center) } }
        }
        .confirmationDialog(category == .games ? "Delete downloaded game?":"Delete downloaded tool?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { tool in
            Button("Delete \(tool.title)", role: .destructive) {
                store.remove(tool)
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { tool in
            Text(tool.id == "music-player" ? "Remove Music Player and stop playback? Imported music is kept for your next download." : "Remove \(tool.title) from this device?")
        }
        .alert(category.title, isPresented: Binding(
            get: { store.error != nil }, set: { if !$0 { store.error = nil } }
        )) {
            Button("OK") { store.error = nil }
        } message: {
            Text(store.error ?? "")
        }
        }
    }
}

private struct DownloadToolCommand { let id=UUID();let action:String }

struct DownloadToolPage: View {
    @State private var toolCommand: DownloadToolCommand?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("mobileInvoiceLandscapeLayout") private var invoiceLandscapeLayout = "toolbar"
    let tool: DownloadTool
    let url: URL
    @State private var share: ToolExport?
    @State private var failure: String?
    @State private var choosingFile = false
    @State private var choosingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var selectedFile: InvoiceImportFile?

    private var documentTypes: [UTType] {
        switch tool.id {
        case "panorama-editor": return [.png, .jpeg]
        case "excel-editor", "ppt-editor":
            return [UTType(filenameExtension: tool.id == "excel-editor" ? "xlsx" : "pptx") ?? .data]
        case "clash-yaml": return [.plainText, .text] + ["yaml", "yml"].compactMap { UTType(filenameExtension: $0) }
        case "shadowrocket-config": return [.plainText, .text] + ["conf", "ini"].compactMap { UTType(filenameExtension: $0) }
        case "proxy-config-converter":
            return [.plainText, .text] + ["yaml", "yml", "conf", "ini"].map { UTType(filenameExtension: $0) ?? .data }
        default: return InvoiceImportFile.allowedTypes
        }
    }

    var body: some View {
        ToolWebView(tool: tool, url: url, input: selectedFile, command:toolCommand, landscapeLayout: invoiceLandscapeLayout,
                    requestImport: { album in
                        guard !importing else { return }
                        if album { choosingPhoto = true } else { choosingFile = true }
                    },
                    exit: { dismiss() },
                    finishImport: { id in if selectedFile?.id == id { selectedFile = nil } },
                    export: { share = ToolExport(url: $0) }, fail: { failure = $0 })
            .ignoresSafeArea(.container, edges: tool.id == "mobile-invoice" ? .horizontal : [])
            .background { if ["drawing-board","panorama-editor","mind-map","panorama-video"].contains(tool.id) { EditorNavigationGuard() } }
            .navigationTitle(tool.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(tool.usesInvoiceToolbar ? .hidden : .visible, for: .navigationBar)
            .overlay {
                if importing {
                    ProgressView("讀取檔案中…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.1))
                }
            }
            .toolbar {
                if ["shadowrocket-config","clash-yaml"].contains(tool.id) {
                    ToolbarItem(placement:.topBarTrailing) {
                        Menu {
                            Button("Import",systemImage:"square.and.arrow.down") { toolCommand=DownloadToolCommand(action:"import") }
                            Button("Reset",systemImage:"arrow.counterclockwise",role:.destructive) { toolCommand=DownloadToolCommand(action:"reset") }
                            Button("Export",systemImage:"square.and.arrow.up") { toolCommand=DownloadToolCommand(action:"export") }
                        } label: { Image(systemName:"ellipsis.circle") }.accessibilityLabel("Actions")
                    }
                }
                if tool.id == "mobile-invoice" && !tool.usesInvoiceToolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { choosingPhoto = true } label: {
                            Label("從照片選擇", systemImage: "photo.on.rectangle")
                        }
                        .disabled(importing)
                    }
                }
            }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: documentTypes,
                          allowsMultipleSelection: false, onCompletion: importDocument)
            .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                importPhoto(item)
            }
            .sheet(item: $share, onDismiss: { share = nil }) { result in
                ShareSheet(items: [result.url])
            }
            .alert(tool.title, isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK") { failure = nil }
            } message: {
                Text(failure ?? "")
            }
    }

    private func importDocument(_ result: Result<[URL], Error>) {
        do {
            guard let source = try result.get().first else { return }
            if tool.id == "proxy-config-converter",
               !["yaml", "yml", "conf", "ini", "txt"].contains(source.pathExtension.lowercased()) {
                failure = "Choose a YAML, CONF, INI or text file."
                return
            }
            importing = true
            Task {
                defer { importing = false }
                do {
                    let original = tool.id == "panorama-editor"
                    selectedFile = try await Task.detached { try original ? InvoiceImportFile.readUnmodified(source):InvoiceImportFile.read(source) }.value
                }
                catch { failure = error.localizedDescription }
            }
        } catch {
            if (error as NSError).code != NSUserCancelledError { failure = error.localizedDescription }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) {
        importing = true
        Task {
            defer { importing = false }
            do {
                guard let bytes = try await item.loadTransferable(type: Data.self) else {
                    throw InvoiceImportFile.ReadError.unreadable
                }
                selectedFile = try await Task.detached {
                    try InvoiceImportFile.prepare(bytes, name: "照片", type: .image)
                }.value
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct InvoiceImportFile: Sendable {
    static let maxBytes = 32 * 1024 * 1024
    static let allowedTypes: [UTType] = [.pdf, .image] + ["xls", "xlsx", "xlsm"].compactMap { UTType(filenameExtension: $0) }

    let id = UUID()
    let name: String
    let mime: String
    let encoded: String

    enum ReadError: LocalizedError {
        case unreadable, tooLarge
        var errorDescription: String? {
            switch self {
            case .unreadable: return "無法讀取這個檔案。"
            case .tooLarge: return "開票檔案上限為 32 MB，請縮小圖片或拆分文件。"
            }
        }
    }

    static func readUnmodified(_ url: URL) throws -> Self {
        let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}}
        guard let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size>0,size<=48*1024*1024 else{throw CocoaError(.fileReadTooLarge)}
        let data=try Data(contentsOf:url,options:.mappedIfSafe)
        guard data.count<=48*1024*1024 else{throw CocoaError(.fileReadTooLarge)}
        return Self(name:url.lastPathComponent,mime:UTType(filenameExtension:url.pathExtension)?.preferredMIMEType ?? "application/octet-stream",encoded:data.base64EncodedString())
    }
    static func read(_ url: URL) throws -> Self {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
            throw ReadError.tooLarge
        }
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        return try prepare(bytes, name: url.lastPathComponent, type: type)
    }

    static func prepare(_ bytes: Data, name: String, type: UTType) throws -> Self {
        guard bytes.count <= maxBytes else { throw ReadError.tooLarge }
        guard !bytes.isEmpty else { throw ReadError.unreadable }
        if !type.conforms(to: .image) {
            return Self(name: name, mime: type.preferredMIMEType ?? "application/octet-stream",
                        encoded: bytes.base64EncodedString())
        }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let identifier = CGImageSourceGetType(source),
              let actualType = UTType(identifier as String) else { throw ReadError.unreadable }
        if [.jpeg, .png, .webP, .bmp, .gif].contains(actualType) {
            let filename = URL(fileURLWithPath: name).pathExtension.isEmpty
                ? name + "." + (actualType.preferredFilenameExtension ?? "png") : name
            return Self(name: filename, mime: actualType.preferredMIMEType ?? "image/png",
                        encoded: bytes.base64EncodedString())
        }
        // Convert phone photo formats such as HEIC before passing them to the canvas importer.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 6000
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ReadError.unreadable
        }
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ReadError.unreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ReadError.unreadable }
        guard buffer.length <= maxBytes else { throw ReadError.tooLarge }
        let filename = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent + ".jpg"
        return Self(name: filename, mime: "image/jpeg", encoded: buffer.base64EncodedString())
    }
}

private struct ToolExport: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ToolWebView: UIViewRepresentable {
    let tool: DownloadTool
    let url: URL
    let input: InvoiceImportFile?
    let command: DownloadToolCommand?
    let landscapeLayout: String
    let requestImport: (Bool) -> Void
    let exit: () -> Void
    let finishImport: (UUID) -> Void
    let export: (URL) -> Void
    let fail: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(tool: tool, requestImport: requestImport, exit: exit, export: export, fail: fail) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "toolExport")
        if ToolLocalState.keys[tool.id] != nil {
            configuration.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"toolState")
            let encoded=(try? JSONEncoder().encode(ToolLocalState.load(tool.id)))?.base64EncodedString() ?? "e30="
            let storageScript = """
            (()=>{const save=async(key,value)=>{value=String(value);if(new TextEncoder().encode(value).length>524288)throw Error('Saved data is too large');await window.webkit.messageHandlers.toolState.postMessage({key,value});cache[key]=value};const cache=JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('\(encoded)'),c=>c.charCodeAt(0))));
            Object.defineProperty(window,'leisureStorage',{value:{getItem(key){return Object.prototype.hasOwnProperty.call(cache,key)?cache[key]:null},write:save,setItem(key,value){value=String(value);if(new TextEncoder().encode(value).length>524288)throw Error('Saved data is too large');cache[key]=value;save(key,value).catch(()=>{const label=document.getElementById('saveIndicator');if(label)label.textContent='Save failed. Export a backup file.'})}},writable:false});})();
            """
            configuration.userContentController.addUserScript(WKUserScript(source:storageScript,injectionTime:.atDocumentStart,forMainFrameOnly:true))
            if tool.id == "shadowrocket-config" {
                configuration.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"toolClipboard")
                configuration.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"toolImport")
                let pickerScript = """
                document.addEventListener('click',event=>{if(!(event.target instanceof Element)||!event.target.closest('#importTop,#chooseFile,#file'))return;event.preventDefault();event.stopImmediatePropagation();window.webkit.messageHandlers.toolImport.postMessage({source:'file'}).catch(error=>{const status=document.getElementById('status');if(status)status.textContent=String(error)})},true);
                """
                configuration.userContentController.addUserScript(WKUserScript(source:pickerScript,injectionTime:.atDocumentStart,forMainFrameOnly:true))
            }
        }
        if ["excel-editor","ppt-editor","clash-yaml","panorama-editor","proxy-config-converter"].contains(tool.id) {
            configuration.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"toolImport")
        }
        if tool.id == "panorama-editor" {
            let pickerScript = """
            document.addEventListener('click',event=>{if(!(event.target instanceof Element)||!event.target.closest('#import,#fileInput'))return;event.preventDefault();event.stopImmediatePropagation();window.webkit.messageHandlers.toolImport.postMessage({source:'file'}).catch(error=>{const status=document.getElementById('status');if(status)status.textContent=String(error)})},true);
            """
            configuration.userContentController.addUserScript(WKUserScript(source:pickerScript,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        }
        if tool.id == "mobile-invoice" {
            let layout = landscapeLayout == "rails" ? "rails" : "toolbar"
            let layoutScript = """
                window.mobileInvoiceLandscapeLayout = '\(layout)';
                document.addEventListener('DOMContentLoaded', () => {
                  window.setInvoiceLandscapeLayout?.(window.mobileInvoiceLandscapeLayout);
                });
                """
            configuration.userContentController.addUserScript(WKUserScript(
                source: layoutScript, injectionTime: .atDocumentStart, forMainFrameOnly: true
            ))
            configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "toolOCR")
            configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "toolImport")
            if tool.usesInvoiceToolbar {
                configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "toolExit")
            }
            let openPicker = """
                document.addEventListener('click', event => {
                  if (!(event.target instanceof Element) || !event.target.closest('#chooseFileBtn, #fileInput')) return;
                  event.preventDefault();
                  event.stopImmediatePropagation();
                  window.webkit.messageHandlers.toolImport.postMessage(null).catch(error => {
                    const status = document.getElementById('status');
                    if (status) status.textContent = String(error);
                  });
                }, true);
                """
            configuration.userContentController.addUserScript(WKUserScript(
                source: openPicker, injectionTime: .atDocumentStart, forMainFrameOnly: true
            ))
        }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        if tool.id == "shadowrocket-config" { webView.uiDelegate=context.coordinator }
        do {
            let html = try String(contentsOf: url, encoding: .utf8)
            // Place the restriction before any downloaded markup or scripts.
            let policy = "default-src 'none'; script-src 'unsafe-inline' blob:; style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; worker-src blob:; connect-src blob: data:; font-src data:; form-action 'none'; base-uri 'none'"
            webView.loadHTMLString("<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\">" + html, baseURL: nil)
        } catch {
            let message = error.localizedDescription
            DispatchQueue.main.async { fail(message) }
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let command,context.coordinator.appliedCommand != command.id,["shadowrocket-config","clash-yaml"].contains(tool.id),
           let target=["import":"importTop","reset":"resetTop","export":"exportTop"][command.action] {
            context.coordinator.appliedCommand=command.id
            uiView.evaluateJavaScript("(()=>{const run=()=>document.getElementById('\(target)')?.click();if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',run,{once:true});else run()})()")
        }
        let layout = landscapeLayout == "rails" ? "rails" : "toolbar"
        if tool.id == "mobile-invoice", context.coordinator.appliedLayout != layout {
            context.coordinator.appliedLayout = layout
            uiView.evaluateJavaScript("window.setInvoiceLandscapeLayout?.('\(layout)')")
        }
        guard let input, context.coordinator.deliveredFile != input.id else { return }
        context.coordinator.deliveredFile = input.id
        Task { @MainActor in
            defer { finishImport(input.id) }
            do {
                _ = try await uiView.callAsyncJavaScript("""
                    const input = document.getElementById(inputID);
                    if (!input) throw new Error('The tool could not receive the selected file.');
                    const bytes = Uint8Array.from(atob(encoded), character => character.charCodeAt(0));
                    const transfer = new DataTransfer();
                    transfer.items.add(new File([bytes], name, {type: mime}));
                    input.files = transfer.files;
                    input.dispatchEvent(new Event('change', {bubbles: true}));
                    return true;
                    """, arguments: ["encoded": input.encoded, "name": input.name, "mime": input.mime,"inputID":tool.id == "shadowrocket-config" ? "file" : "fileInput"],
                    in: nil, contentWorld: .page)
            } catch { fail(error.localizedDescription) }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName:"toolState",contentWorld:.page)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName:"toolClipboard",contentWorld:.page)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "toolExport", contentWorld: .page)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "toolOCR", contentWorld: .page)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "toolImport", contentWorld: .page)
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "toolExit", contentWorld: .page)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
        let tool: DownloadTool
        let requestImport: (Bool) -> Void
        let exit: () -> Void
        var deliveredFile: UUID?
        var appliedCommand: UUID?
        var appliedLayout: String?
        let export: (URL) -> Void
        let fail: (String) -> Void
        private var acceptingInitialPage = true
        private var busy = false
        private let outputFolder = FileManager.default.temporaryDirectory.appendingPathComponent("ToolExport-" + UUID().uuidString)

        init(tool: DownloadTool, requestImport: @escaping (Bool) -> Void,
             exit: @escaping () -> Void, export: @escaping (URL) -> Void, fail: @escaping (String) -> Void) {
            self.tool = tool
            self.requestImport = requestImport
            self.exit = exit
            self.export = export
            self.fail = fail
        }
        deinit { try? FileManager.default.removeItem(at: outputFolder) }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let allowed = acceptingInitialPage && navigationAction.request.url?.absoluteString == "about:blank"
            if allowed { acceptingInitialPage = false }
            decisionHandler(allowed ? .allow : .cancel)
        }

        private func presentDialog(_ alert:UIAlertController,from webView:WKWebView) -> Bool {
            guard var presenter=webView.window?.rootViewController else { return false }
            while let presented=presenter.presentedViewController { presenter=presented }
            guard presenter.viewIfLoaded?.window != nil,!presenter.isBeingDismissed,!(presenter is UIAlertController) else { return false }
            presenter.present(alert,animated:true);return true
        }
        func webView(_ webView:WKWebView,runJavaScriptConfirmPanelWithMessage message:String,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping(Bool)->Void) {
            let dialog=UIAlertController(title:tool.title,message:message,preferredStyle:.alert)
            dialog.addAction(UIAlertAction(title:"Cancel",style:.cancel){_ in completionHandler(false)})
            dialog.addAction(UIAlertAction(title:"Confirm",style:.default){_ in completionHandler(true)})
            if !presentDialog(dialog,from:webView) { completionHandler(false) }
        }
        func webView(_ webView:WKWebView,runJavaScriptAlertPanelWithMessage message:String,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping()->Void) {
            let dialog=UIAlertController(title:tool.title,message:message,preferredStyle:.alert)
            dialog.addAction(UIAlertAction(title:"OK",style:.default){_ in completionHandler()})
            if !presentDialog(dialog,from:webView) { completionHandler() }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            fail("The tool ran out of resources. Reopen it and try a smaller file.")
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            if message.frameInfo.isMainFrame, ToolLocalState.keys[tool.id] != nil, message.name == "toolState" {
                do {
                    guard let body=message.body as? [String:String],let key=body["key"],let value=body["value"] else { throw DownloadToolError.invalidFile }
                    try ToolLocalState.save(tool.id,key:key,value:value);replyHandler(true,nil)
                } catch { replyHandler(nil,error.localizedDescription) }
                return
            }
            if message.frameInfo.isMainFrame, tool.id == "shadowrocket-config", message.name == "toolClipboard" {
                guard let text=(message.body as? [String:String])?["text"],text.utf8.count<=2*1024*1024 else { replyHandler(nil,DownloadToolError.invalidFile.localizedDescription);return }
                UIPasteboard.general.string=text;replyHandler(true,nil);return
            }
            if ["mobile-invoice","shadowrocket-config","excel-editor","ppt-editor","clash-yaml","panorama-editor","proxy-config-converter"].contains(tool.id), message.frameInfo.isMainFrame {
                if message.name == "toolImport" {
                    let source = (message.body as? [String: String])?["source"]
                    requestImport(source == "album")
                    replyHandler(true, nil)
                    return
                }
                if message.name == "toolExit", tool.usesInvoiceToolbar {
                    replyHandler(true, nil)
                    exit()
                    return
                }
            }
            let exportLimit = tool.id == "panorama-editor" ? 96 * 1024 * 1024 : 32 * 1024 * 1024
            guard !busy, message.frameInfo.isMainFrame, let payload = message.body as? [String: Any],
                  let encoded = payload["data"] as? String, encoded.utf8.count <= exportLimit * 4 / 3 + 4,
                  let data = Data(base64Encoded: encoded), !data.isEmpty, data.count <= exportLimit else {
                replyHandler(nil, DownloadToolError.invalidFile.localizedDescription)
                return
            }
            if message.name == "toolExport" {
                do {
                    guard let name = payload["name"] as? String, (1...160).contains(name.count),
                          name == URL(fileURLWithPath: name).lastPathComponent,
                          !name.contains("\\"), name.rangeOfCharacter(from: .controlCharacters) == nil,
                          tool.allowsExport(extension: URL(fileURLWithPath: name).pathExtension.lowercased()) else {
                        throw DownloadToolError.invalidFile
                    }
                    let destination = outputFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    let file = destination.appendingPathComponent(name)
                    try data.write(to: file, options: .atomic)
                    export(file)
                    replyHandler(true, nil)
                } catch { replyHandler(nil, error.localizedDescription) }
            } else if message.name == "toolOCR", tool.id == "mobile-invoice" {
                guard let ranges = payload["regions"] as? [[Double]], (1...400).contains(ranges.count),
                      ranges.allSatisfy({ $0.count == 2 && $0[0] >= 0 && $0[1] <= 1 && $0[0] < $0[1] }) else {
                    replyHandler(nil, DownloadToolError.invalidFile.localizedDescription)
                    return
                }
                let numbersOnly = payload["mode"] as? String == "number"
                busy = true
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result { try InvoiceVision.recognize(data, ranges: ranges, numbersOnly: numbersOnly) }
                    DispatchQueue.main.async {
                        self.busy = false
                        switch result {
                        case .success(let value): replyHandler(value, nil)
                        case .failure(let error): replyHandler(nil, error.localizedDescription)
                        }
                    }
                }
            } else { replyHandler(nil, DownloadToolError.unavailable.localizedDescription) }
        }
    }
}

private enum InvoiceVision {
    static func recognize(_ data: Data, ranges: [[Double]], numbersOnly: Bool) throws -> [String: Any] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 10000, height <= 16000,
              width * height <= 36_000_000,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw DownloadToolError.invalidFile
        }
        var words: [[String: Any]] = []
        var lines: [String] = []
        for range in ranges {
            let y = Int((range[0] * Double(height)).rounded())
            let end = Int((range[1] * Double(height)).rounded())
            guard end > y, let crop = image.cropping(to: CGRect(x: 0, y: y, width: width, height: end - y)) else { continue }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            let supported = try request.supportedRecognitionLanguages()
            request.recognitionLanguages = (numbersOnly ? ["en-US"] : ["zh-Hans", "zh-Hant", "en-US"])
                .filter { supported.contains($0) }
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.001
            try VNImageRequestHandler(cgImage: crop, options: [:]).perform([request])
            for observation in request.results ?? [] {
                guard let text = observation.topCandidates(1).first?.string else { continue }
                let box = observation.boundingBox
                lines.append(text)
                words.append(["text": text, "x0": box.minX, "x1": box.maxX, "cx": box.midX,
                              "cy": (Double(y) + (1 - box.midY) * Double(crop.height)) / Double(height),
                              "h": box.height * Double(crop.height) / Double(height)])
            }
        }
        return ["words": words, "text": lines.joined(separator: "\n")]
    }
}


// Metered grants are separate from existing permanent / purchased access.
import Security
import Darwin

nonisolated struct DeviceGrant: Codable {
    let code: String
    let project: String
    let hours: String
    var normalizedCode: String { code.uppercased().replacingOccurrences(of: "-", with: "") }
    var duration: Double? {
        if hours == "infinity" { return .infinity }
        guard hours.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let value = Double(hours), value.isFinite, (0...1_000_000).contains(value) else { return nil }
        return value
    }
    var isValid: Bool {
        code.range(of: #"^[A-Fa-f0-9-]+$"#, options: .regularExpression) != nil && normalizedCode.count == 16 &&
        ["panorama", "develop", "invoice"].contains(project) && duration != nil
    }
    var title: String {
        switch project { case "invoice": return "Invoice Mode"; case "develop": return "Develop Mode"; default: return "Panorama Mode" }
    }
}

nonisolated struct UsageBalance: Codable {
    var authorizedHours: Double = 0
    var usedSeconds: Double = 0
    var isUnlimited = false
    var remainingSeconds: Double { isUnlimited ? .infinity : max(0, authorizedHours * 3600 - usedSeconds) }
    var isValid: Bool { authorizedHours.isFinite && usedSeconds.isFinite && authorizedHours >= 0 && authorizedHours <= 1_000_000 && usedSeconds >= 0 && usedSeconds <= authorizedHours * 3600 + 0.001 }
    mutating func extend(to hours: Double) {
        if hours == .infinity { isUnlimited = true }
        else { authorizedHours = max(authorizedHours, hours) }
    }
    mutating func consume(_ seconds: Double) -> Double {
        if isUnlimited { return 0 }
        let consumed = min(remainingSeconds, max(0, seconds))
        usedSeconds += consumed
        return seconds - consumed
    }
}

nonisolated struct AuthorizationUsageState: Codable {
    var grants: [DeviceGrant] = []
    var balances: [String: UsageBalance] = [:]
    var lastChecked: Date?
    var isValid: Bool {
        grants.allSatisfy(\.isValid) && Set(grants.map(\.project)).count == grants.count &&
        balances.allSatisfy { ["panorama", "develop", "invoice"].contains($0.key) && $0.value.isValid }
    }
    mutating func apply(_ list: [DeviceGrant], code: String, date: Date) {
        grants = list.filter { $0.normalizedCode == code }
        for grant in grants {
            var balance = balances[grant.project] ?? UsageBalance()
            balance.extend(to: grant.duration!)
            balances[grant.project] = balance
        }
        lastChecked = date
    }
    func remaining(_ project: String) -> Double {
        guard grants.contains(where: { $0.project == project }) else { return 0 }
        return balances[project]?.remainingSeconds ?? 0
    }
    func unlimited(_ feature: MeteredFeature) -> Bool {
        [feature.rawValue, "develop"].contains { project in
            grants.contains { $0.project == project } && balances[project]?.isUnlimited == true
        }
    }
    mutating func consume(feature: MeteredFeature, seconds: Double) {
        guard !unlimited(feature) else { return }
        var remaining = seconds
        // A specific mode is used first; Develop is the fallback, never double-charged.
        for project in [feature.rawValue, "develop"] where remaining > 0 && self.remaining(project) > 0 {
            var balance = balances[project]!
            remaining = balance.consume(remaining)
            balances[project] = balance
        }
    }
}

nonisolated enum MeteredFeature: String { case invoice, panorama }

@MainActor
final class DeviceAuthorization: ObservableObject {
    static let shared = DeviceAuthorization()
    @Published private(set) var deviceCode = ""
    @Published private(set) var state = AuthorizationUsageState()
    @Published private(set) var checking = false
    @Published private(set) var status = "Tap Check Authorization to check GitHub."
    @Published private(set) var storageHealthy = true
    private var timer: Timer?
    private var sessions: [(UUID, MeteredFeature)] = []
    private var foreground = false
    private var tickAnchor: Double?
    private let endpoint = URL(string: "https://api.github.com/repos/jiezhi-moon/authorization/contents/licenses.json?ref=HEAD")!
    var lastChecked: Date? { state.lastChecked }
    var matchingGrants: [DeviceGrant] { state.grants }
    var developAccess: Bool { storageHealthy && state.remaining("develop") > 0 }
    var panoramaAccess: Bool { storageHealthy && (state.remaining("panorama") > 0 || developAccess) }
    var invoiceAccess: Bool { storageHealthy && (state.remaining("invoice") > 0 || developAccess) }
    var displayCode: String {
        let chars = Array(deviceCode)
        return stride(from: 0, to: chars.count, by: 4).map { String(chars[$0..<min($0 + 4, chars.count)]) }.joined(separator: "-")
    }
    private init() {
        do {
            deviceCode = try Self.loadDeviceCode()
            if let data = try Self.readKeychain(account: "usage-state.v2") {
                let saved = try JSONDecoder().decode(AuthorizationUsageState.self, from: data)
                guard saved.isValid, saved.grants.allSatisfy({ $0.normalizedCode == deviceCode }) else { throw AuthorizationFailure.invalidList }
                state = saved
            }
        } catch { storageHealthy = false; status = "Cannot read saved authorization. \(error.localizedDescription)" }
        let usageTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.settleUsage() }
        }
        RunLoop.main.add(usageTimer, forMode: .common)
        timer = usageTimer
    }
    private static func monotonicSeconds() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }
    func remainingHours(_ project: String) -> Double { state.remaining(project) / 3600 }
    func permanentAccess(_ feature: MeteredFeature) -> Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: "isProModeUnlocked") ||
            defaults.bool(forKey: feature == .invoice ? "isInvoiceModeUnlocked" : "isPanoramaModeUnlocked")
    }
    func canUse(_ feature: MeteredFeature) -> Bool {
        permanentAccess(feature) || (feature == .invoice ? invoiceAccess : panoramaAccess)
    }
    func beginUsage(id: UUID, feature: MeteredFeature) {
        settleUsage()
        sessions.removeAll { $0.0 == id }
        sessions.append((id, feature))
    }
    func endUsage(id: UUID) {
        settleUsage()
        sessions.removeAll { $0.0 == id }
    }
    func setForeground(_ active: Bool) {
        settleUsage()
        foreground = active
        tickAnchor = active ? Self.monotonicSeconds() : nil
    }
    private func settleUsage() {
        let time = Self.monotonicSeconds()
        let elapsed = tickAnchor.map { max(0, time - $0) } ?? 0
        tickAnchor = foreground ? time : nil
        guard foreground, storageHealthy, elapsed > 0, let feature = sessions.last?.1,
              !permanentAccess(feature), !state.unlimited(feature), canUse(feature) else { return }
        var updated = state
        updated.consume(feature: feature, seconds: elapsed)
        do {
            try Self.writeKeychain(JSONEncoder().encode(updated), account: "usage-state.v2")
            state = updated
        } catch {
            storageHealthy = false
            status = "Could not save usage. Metered access is paused. \(error.localizedDescription)"
        }
    }
    // This is the sole network entry point; no launch, foreground or page-open checks.
    func refresh() async {
        guard !checking, !deviceCode.isEmpty else { return }
        checking = true
        defer { checking = false }
        do {
            var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
            request.setValue("LiDARScanner-Authorization", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AuthorizationFailure.invalidResponse }
            guard http.statusCode == 200 else {
                if http.statusCode == 404 { throw AuthorizationFailure.missingList }
                throw AuthorizationFailure.http(http.statusCode)
            }
            guard data.count <= 1024 * 1024 else { throw AuthorizationFailure.invalidResponse }
            let updated = try JSONDecoder().decode([DeviceGrant].self, from: data)
            guard updated.count <= 10_000, updated.allSatisfy(\.isValid),
                  Set(updated.map { $0.normalizedCode + ":" + $0.project }).count == updated.count else { throw AuthorizationFailure.invalidList }
            settleUsage()
            // Reload the durable ledger, never reset a used balance when refreshing or reinstalling.
            var ledger = state
            if let saved = try Self.readKeychain(account: "usage-state.v2") {
                ledger = try JSONDecoder().decode(AuthorizationUsageState.self, from: saved)
                guard ledger.isValid else { throw AuthorizationFailure.invalidList }
            } else if !storageHealthy { throw AuthorizationFailure.keychain }
            ledger.apply(updated, code: deviceCode, date: Date())
            try Self.writeKeychain(JSONEncoder().encode(ledger), account: "usage-state.v2")
            state = ledger
            storageHealthy = true
            status = "Authorization updated. Remaining hours count down only while using the feature in the foreground."
        } catch { status = "Could not check authorization: \(error.localizedDescription) Saved authorization and usage are retained." }
    }
    private static func query(account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "LiDARScanner.DeviceAuthorization.v1", kSecAttrAccount as String: account]
    }
    private static func readKeychain(account: String) throws -> Data? {
        var q = query(account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let result = SecItemCopyMatching(q as CFDictionary, &value)
        if result == errSecItemNotFound { return nil }
        guard result == errSecSuccess, let data = value as? Data else { throw AuthorizationFailure.keychain }
        return data
    }
    private static func writeKeychain(_ data: Data, account: String) throws {
        let q = query(account: account)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let result = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw AuthorizationFailure.keychain }
        } else if result != errSecSuccess { throw AuthorizationFailure.keychain }
    }
    private static func loadDeviceCode() throws -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: "LiDARScanner.DeviceAuthorization.v1",
                                    kSecAttrAccount as String: "device-code"]
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let result = SecItemCopyMatching(read as CFDictionary, &value)
        if result == errSecSuccess, let data = value as? Data,
           let code = String(data: data, encoding: .utf8), code.count == 16,
           code.allSatisfy({ $0.isASCII && $0.isHexDigit }) { return code }
        guard result == errSecItemNotFound else { throw AuthorizationFailure.keychain }
        var bytes = [UInt8](repeating: 0, count: 8)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw AuthorizationFailure.keychain }
        let code = bytes.map { String(format: "%02X", $0) }.joined()
        var add = query
        add[kSecValueData as String] = Data(code.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw AuthorizationFailure.keychain }
        return code
    }
}

private enum AuthorizationFailure: LocalizedError {
    case invalidResponse, invalidList, missingList, keychain, http(Int)
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid server response."
        case .invalidList: return "Invalid or duplicate code / project / hours in licenses.json. Hours must be digits with an optional decimal point, or infinity."
        case .missingList: return "Upload licenses.json to jiezhi-moon/authorization first."
        case .keychain: return "Device authorization storage is unavailable."
        case .http(let code): return "GitHub returned HTTP \(code)."
        }
    }
}

private struct MeteredAccessModifier: ViewModifier {
    @ObservedObject private var authorization = DeviceAuthorization.shared
    @Environment(\.dismiss) private var dismiss
    @State private var session = UUID()
    let feature: MeteredFeature
    func body(content: Content) -> some View {
        Group {
            if authorization.canUse(feature) { content }
            else {
                ContentUnavailableView {
                    Label("Authorization Required", systemImage: "lock")
                } description: {
                    Text("No authorized usage time remains. Increase the authorized hours, then tap Check Authorization in Settings.")
                } actions: { Button("Exit") { dismiss() } }
                .toolbar(.visible, for: .navigationBar)
            }
        }
        .onAppear { authorization.beginUsage(id: session, feature: feature) }
        .onDisappear { authorization.endUsage(id: session) }
    }
}
extension View {
    func meteredAccess(_ feature: MeteredFeature) -> some View { modifier(MeteredAccessModifier(feature: feature)) }
}

struct DeviceAuthorizationView: View {
    @ObservedObject private var authorization = DeviceAuthorization.shared
    @State private var copied = false
    var body: some View {
        Form {
            Section("Device Code") {
                Text(authorization.displayCode.isEmpty ? "Unavailable" : authorization.displayCode)
                    .font(.system(.title3, design: .monospaced)).textSelection(.enabled)
                Button(copied ? "Copied" : "Copy Code", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = authorization.displayCode
                    copied = true
                }.disabled(authorization.deviceCode.isEmpty)
            }
            Section("Authorized Modes") {
                LabeledContent("Panorama Mode", value: authorization.canUse(.panorama) ? "Active" : "Inactive")
                LabeledContent("Invoice Mode", value: authorization.canUse(.invoice) ? "Active" : "Inactive")
                LabeledContent("Develop Mode", value: (UserDefaults.standard.bool(forKey: "isProModeUnlocked") || authorization.developAccess) ? "Active" : "Inactive")
                ForEach(authorization.matchingGrants, id: \.project) { grant in
                    let balance = authorization.state.balances[grant.project] ?? UsageBalance()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(grant.title).font(.headline)
                        if balance.isUnlimited {
                            Text("Unlimited · No time limit")
                        } else {
                            Text("Authorized: \(balance.authorizedHours.formatted()) h · Used: \((balance.usedSeconds / 3600).formatted(.number.precision(.fractionLength(0...4)))) h")
                            Text("Remaining: \((balance.remainingSeconds / 60).formatted(.number.precision(.fractionLength(0...2)))) min")
                            if balance.remainingSeconds <= 0 { Text("Time Used Up").foregroundStyle(.red) }
                        }
                    }.font(.footnote)
                }
                Text("Time is deducted only while the authorized feature is open in the foreground. Leaving it or putting the app in the background pauses usage. Increasing hours adds only the difference.").font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button { Task { await authorization.refresh() } } label: {
                    HStack { Text("Check Authorization"); if authorization.checking { Spacer(); ProgressView() } }
                }.disabled(authorization.checking || authorization.deviceCode.isEmpty)
                Text(authorization.status).font(.footnote).foregroundStyle(.secondary)
                if let checked = authorization.lastChecked { Text("Last checked: \(checked.formatted())").font(.caption).foregroundStyle(.secondary) }
            }
        }.navigationTitle("Authorization")
    }
}
