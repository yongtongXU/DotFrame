import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Studio: ObservableObject {
    @Published private(set) var info: MediaInfo?
    @Published private(set) var preview: Preview?
    @Published private(set) var loading = false
    @Published var playing = false
    @Published var loop = true
    @Published var speed = 1.0
    @Published var frame = 0
    @Published var expanded = false
    @Published var editingText = false
    @Published var textError: String?
    @Published var settings = Settings() {
        didSet { if settings != oldValue { render() } }
    }
    @Published var failure: String?
    @Published var toast = ""
    @Published private(set) var progress: Double?
    @Published private(set) var lastExport: URL?
    private var media: Media?
    private var defaults = Settings()
    private var opening: Task<Void,Never>?
    private var drawing: Task<Void,Never>?
    private var exporting: Task<Void,Never>?
    private var hiding: Task<Void,Never>?
    private var revision = 0
    var lastFrame: Int { max(0,(info?.count ?? 1)-1) }
    var isMovie: Bool { info?.moving == true }
    var frameNumber: String { "\(frame+1) / \(lastFrame+1)" }
    var isText: Bool { info?.text != nil }
    var title: String {
        if info?.url == Self.sample(false) { return "哔哩哔哩 2233" }
        return info?.name ?? "选择素材"
    }

    static func sample(_ video: Bool) -> URL {
        let filename = video ? "招手猫.mp4" : "reference.png"
        #if SWIFT_PACKAGE
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        #else
        let root = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        #endif
        return root.appendingPathComponent("samples").appendingPathComponent(filename)
    }

    func start() {
        guard !loading, info == nil else { return }
        open(Self.sample(true))
    }
    func choose() {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = false
        dialog.allowsMultipleSelection = false
        dialog.allowedContentTypes = [.image,.movie]
        dialog.title = "打开图片或视频"
        let wasPlaying = playing
        playing = false
        dialog.begin { [weak self] response in
            if response == .OK, let url = dialog.url { self?.open(url) }
            else { self?.playing = wasPlaying }
        }
    }
    func open(_ url: URL) {
        load(.file(url))
    }
    func openText(_ text: String) {
        textError = nil
        load(.text(text))
    }
    private func load(_ input: MediaInfo.Input) {
        opening?.cancel()
        drawing?.cancel()
        drawing = nil
        revision += 1
        let wasPlaying = playing
        playing = false
        loading = true
        failure = nil
        toast = ""
        opening = Task { [weak self] in
            do {
                let source: Media
                switch input {
                case .file(let url): source = try await Media(url:url)
                case .text(let text): source = try await Media(text:text)
                }
                let reference = source.info.url == Self.sample(false)
                let initial = try await source.defaults(columns:reference ? 96 : nil)
                guard let self, !Task.isCancelled else { return }
                var options = initial
                if isText, source.info.text != nil {
                    options = settings
                    options.grid = initial.grid
                    if settings.grid != defaults.grid { options.grid.reuseSize(from:settings.grid) }
                }
                let result = try await source.preview(0,settings:options)
                guard !Task.isCancelled else { return }
                media = nil
                defaults = initial
                settings = options
                media = source
                info = source.info
                preview = result
                lastExport = nil
                frame = 0
                expanded = false
                editingText = false
                loading = false
                playing = source.info.moving
            } catch {
                guard !Task.isCancelled else { return }
                self?.loading = false
                self?.playing = wasPlaying
                if case .text = input, self?.editingText == true {
                    self?.textError = error.localizedDescription
                } else {
                    self?.failure = error.localizedDescription
                }
            }
        }
    }
    func reset() { settings = defaults }
    func setStyle(_ style: GlyphStyle) {
        var s = settings
        if style == .braille { s.mode = .solid }
        else if s.style == .braille { s.mode = .tone }
        s.style = style
        settings = s
    }
    func render() {
        guard let source = media, !loading else { return }
        revision += 1
        let current = revision, idx = frame, opts = settings
        drawing?.cancel()
        drawing = Task { [weak self] in
            do {
                let result = try await source.preview(idx,settings:opts)
                guard let self, !Task.isCancelled, current == revision else { return }
                preview = result
                drawing = nil
            } catch {
                if !Task.isCancelled {
                    self?.playing = false
                    self?.drawing = nil
                    self?.failure = error.localizedDescription
                }
            }
        }
    }
    func seek(_ n: Int) {
        playing = false
        frame = max(0,min(lastFrame,n))
        render()
    }
    func togglePlayback() {
        guard isMovie else { return }
        if !playing && frame >= lastFrame { seek(0) }
        playing.toggle()
    }
    func playLoop() async {
        guard let info, playing, !editingText else { return }
        let start = ContinuousClock.now
        let first = frame
        let hz = Double(info.fps)*speed
        while !Task.isCancelled && playing {
            do { try await Task.sleep(nanoseconds:UInt64(1_000_000_000/hz)) }
            catch { return }
            guard playing, drawing == nil else { continue }
            let duration = start.duration(to:.now).components
            let elapsed = Double(duration.seconds)+Double(duration.attoseconds)/1e18
            let next = first+Int(elapsed*hz)
            if next >= info.count && !loop { seek(lastFrame); return }
            frame = next % info.count
            render()
        }
    }
    func copy(markdown: Bool = false, to pasteboard: NSPasteboard = .general) {
        guard let result = preview else { return }
        let content = markdown ? result.art.markdown : result.art.text
        pasteboard.clearContents()
        if pasteboard.setString(content,forType:.string) {
            let format = markdown ? "Markdown 代码块" : "字符画"
            notify("已复制 \(result.art.cols) × \(result.art.rows) 的\(format)")
        } else { failure = "无法写入剪贴板。" }
    }
    func notify(_ message: String) {
        hiding?.cancel()
        toast = message
        hiding = Task { [weak self] in
            try? await Task.sleep(nanoseconds:2_500_000_000)
            if !Task.isCancelled { self?.toast = "" }
        }
    }
    func save(_ kind: ExportKind) {
        guard let info, let art = preview?.art, progress == nil else { return }
        let resume = playing
        playing = false
        let cfg = settings
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [kind.type]
        dialog.canCreateDirectories = true
        let filename = info.url?.deletingPathExtension().lastPathComponent ?? "文本"
        dialog.nameFieldStringValue = filename + "-点阵." + kind.rawValue
        dialog.title = kind.name
        dialog.begin { [weak self] response in
            guard let self else { return }
            if self.info?.input == info.input { self.playing = resume }
            guard response == .OK, let url = dialog.url else { return }
            guard url.resolvingSymlinksInPath() != info.url?.resolvingSymlinksInPath() else {
                self.failure = "请选择与源文件不同的名称。"; return
            }
            self.export(info:info,art:art,settings:cfg,kind:kind,url:url)
        }
    }
    private func export(info: MediaInfo, art: Artwork, settings: Settings, kind: ExportKind, url: URL) {
        progress = 0
        lastExport = nil
        exporting = Task { [self] in
            do {
                try await Exporter.write(kind:kind,to:url,info:info,current:art,settings:settings) { [weak self] value in
                    Task { @MainActor [weak self] in
                        if self?.progress != nil { self?.progress = value }
                    }
                }
                lastExport = url
                notify("已导出 "+url.lastPathComponent)
            } catch is CancellationError { notify("已取消导出") }
            catch { failure = error.localizedDescription }
            progress = nil
            exporting = nil
        }
    }
    func cancelExport() { exporting?.cancel() }
}
