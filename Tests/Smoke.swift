import Foundation
import AVFoundation
import ImageIO
import AppKit

@main
struct Smoke {
    static func checkGrid() {
        var grid = CharacterGrid(aspect:0.4,columns:48)
        precondition(grid.linked && grid.columns == 48 && grid.rows == 19)
        grid.setRows(32)
        precondition(grid.columns == 80 && grid.rows == 32)
        grid.setColumns(55)
        precondition(grid.rows == 22)
        grid.toggleLink()
        precondition(!grid.linked && grid.columns == 55 && grid.rows == 22)
        grid.setRows(110)
        precondition(grid.columns == 55 && grid.rows == 110)
        grid.setColumns(60)
        precondition(grid.columns == 60 && grid.rows == 110)
        grid.toggleLink()
        precondition(grid.linked && grid.columns == 60 && grid.rows == 24)
        grid.setRows(200)
        precondition(grid.columns == 160 && grid.rows == 64)
        var tall = CharacterGrid(aspect:2,columns:160)
        precondition(tall.columns == 100 && tall.rows == 200)
        tall.toggleLink()
        tall.setColumns(160)
        tall.setRows(1)
        precondition(tall.columns == 160 && tall.rows == 1)
        tall.toggleLink()
        precondition(tall.columns == 100 && tall.rows == 200)
        let wide = CharacterGrid(aspect:0.002,columns:48)
        precondition(wide.rowRange == 1...1)
        var narrow = CharacterGrid(aspect:80,columns:48)
        narrow.toggleLink()
        precondition(narrow.columnRange.contains(narrow.columns))
    }

    // Exercise the screenshot detector independently of the bundled illustration.
    static func checkScreenshot() throws {
        let ctx = CGContext(data:nil,width:280,height:576,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor.rgb(0))
        ctx.fill(CGRect(x:0,y:0,width:280,height:576))
        ctx.setFillColor(CGColor.rgb(0xFFFFFF))
        for row in 0..<96 {
            for col in 0..<56 where (row + col) % 2 == 0 {
                let x = 2 + (col / 2) * 10 + (col % 2) * 4
                let y = 4 + (row / 4) * 24 + (row % 4) * 4
                ctx.fill(CGRect(x:x,y:y,width:2,height:2))
            }
        }
        let gray = try Luma(ctx.makeImage()!,findGrid:true)
        precondition(gray.originalGrid)
        let art = gray.convert(Settings(grid:CharacterGrid(aspect:gray.aspect,columns:gray.defaultWidth)))
        precondition(art.cols == 28 && art.rows == 24 && art.bits.allSatisfy { $0.nonzeroBitCount == 4 })
    }

    static func checkText(_ dir: URL) async throws {
        do {
            _ = try await Media(text:" \n　\t")
            preconditionFailure("Blank text should not produce an image")
        } catch DFError.message { }
        let breaks = try TextSource.render("A\r\n\nB")
        let oneLine = try TextSource.render("A")
        let wrapped = try TextSource.render(String(repeating:"好",count:30))
        precondition(breaks.height > 2 * oneLine.height && wrapped.height > oneLine.height)
        let long = try TextSource.render(String(repeating:"DotFrame\n",count:40))
        precondition(long.height <= 3200)

        let value = "DotFrame 23\n点阵工坊"
        let input = try await Media(text:value)
        precondition(input.info.text == value && input.info.url == nil && !input.info.moving)
        let settings = try await input.defaults()
        let preview = try await input.preview(0,settings:settings)
        let art = preview.art
        let middle = art.bits.count / 2
        precondition(art.bits.prefix(middle).contains { $0 != 0 })
        precondition(art.bits.suffix(middle).contains { $0 != 0 })
        precondition(art.markdown == "```text\n" + art.text + "```\n")
        let custom = Artwork(cols:6,rows:2,lines:["   ```","  *|  "],bits:[],ink:.pearl)
        let fence = "````"
        precondition(custom.markdown == fence + "text\n" + custom.text + fence + "\n")

        var options = settings
        options.grid.toggleLink()
        options.grid.setRows(24)
        options.grid.setColumns(80)
        for style in GlyphStyle.allCases {
            options.style = style
            let result = try await input.artwork(0,settings:options)
            precondition(result.cols == 80 && result.rows == 24)
            precondition(result.lines.count == 24 && result.lines.allSatisfy { $0.count == 80 })
        }
        for kind in [ExportKind.txt,.png,.html] {
            let path = dir.appendingPathComponent("text." + kind.rawValue)
            try await Exporter.write(kind:kind,to:path,info:input.info,current:art,settings:settings) { _ in }
            if kind == .html {
                let html = try String(contentsOf:path,encoding:.utf8)
                precondition(html.contains(art.lines.joined(separator:"\\n")))
            } else if kind == .txt {
                let saved = try String(contentsOf:path,encoding:.utf8)
                precondition(saved == art.text)
            } else {
                let saved = try await Media(url:path)
                precondition(saved.info.width == Int(art.nativeSize.width) && saved.info.height == Int(art.nativeSize.height))
            }
        }
        print("Text, Markdown and independent dimensions passed")
    }

    @MainActor static func checkClipboard() async throws {
        let studio = Studio()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        studio.openText("Hello")
        while studio.loading { try await Task.sleep(for:.milliseconds(5)) }
        precondition(studio.isText && studio.failure == nil)
        studio.settings.grid.toggleLink()
        studio.settings.grid.setColumns(72)
        studio.settings.grid.setRows(21)
        studio.openText("你好\nDotFrame")
        while studio.loading { try await Task.sleep(for:.milliseconds(5)) }
        let art = studio.preview!.art
        precondition(!studio.settings.grid.linked && art.cols == 72 && art.rows == 21)
        studio.copy(markdown:true,to:board)
        precondition(board.string(forType:.string) == art.markdown)
        studio.copy(to:board)
        precondition(board.string(forType:.string) == art.text)
        studio.editingText = true
        studio.openText(String(repeating:"A\n",count:CharacterGrid.maxRows))
        while studio.loading { try await Task.sleep(for:.milliseconds(5)) }
        precondition(studio.editingText && studio.textError != nil && studio.preview?.art.text == art.text)
        studio.reset()
        precondition(studio.settings.grid.linked)
        print("Text editing, reset and both clipboard formats passed")
    }

    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        checkGrid()
        try checkScreenshot()
        try await checkText(dir)
        try await checkClipboard()
        let sample = try await Media(url:root.appendingPathComponent("samples/reference.png"))
        let initial = try await sample.defaults(columns:96)
        let grid = try await sample.artwork(0,settings:initial)
        precondition(grid.cols == 96 && grid.rows == 38)
        let dots = grid.bits.reduce(0) { $0+$1.nonzeroBitCount }
        precondition(dots > grid.bits.count && dots < grid.bits.count * 7)
        for kind in [ExportKind.png,.txt] {
            try await Exporter.write(kind:kind,to:dir.appendingPathComponent("grid."+kind.rawValue),
                info:sample.info,current:grid,settings:initial) { _ in }
        }
        let saved = try String(contentsOf:dir.appendingPathComponent("grid.txt"),encoding:.utf8)
        precondition(saved == grid.text)
        let png = try await Media(url:dir.appendingPathComponent("grid.png"))
        precondition(!png.info.moving && png.info.width > 0 && png.info.height > 0)
        print("2233 \(grid.cols)×\(grid.rows) · \(dots) dots")
        let cat = try await Media(url:root.appendingPathComponent("samples/招手猫.mp4"))
        var s = try await cat.defaults()
        precondition(s.grid.columns == 48 && s.grid.rows == 19)
        s.grid.toggleLink()
        s.grid.setRows(24)
        let a = try await cat.artwork(0,settings:s)
        let b = try await cat.artwork(16,settings:s)
        precondition(a.rows == 24 && a.cols == 48 && a.text != b.text && cat.info.count == 48)
        for style in GlyphStyle.allCases {
            var opt = s
            opt.style = style
            opt.mode = .tone
            let output = try await cat.artwork(0,settings:opt)
            precondition(!output.text.isEmpty && output.rows == a.rows)
        }
        for kind in [ExportKind.mp4,.gif,.html] {
            let out = dir.appendingPathComponent("cat."+kind.rawValue)
            try await Exporter.write(kind:kind,to:out,info:cat.info,current:a,settings:s) { _ in }
            if kind == .html {
                let html = try String(contentsOf:out,encoding:.utf8)
                precondition(html.contains(a.lines.joined(separator:"\\n")))
                precondition(html.contains(b.lines.joined(separator:"\\n")))
            } else {
                let reopened = try await Media(url:out)
                let last = try await reopened.preview(47,settings:s)
                print(kind, reopened.info.duration,reopened.info.count,last.original.width,last.original.height)
                precondition(last.original.width == 900 && last.original.height == 756)
                precondition(reopened.info.count == 48 && abs(reopened.info.duration-4) < 0.05)
            }
        }
        print("Smoke tests passed")
    }
}
