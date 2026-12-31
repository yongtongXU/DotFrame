import Foundation
import AVFoundation
import ImageIO

@main
struct Smoke {
    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let dir = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let sample = try await Media(url:root.appendingPathComponent("samples/reference.png"))
        let initial = try await sample.defaults()
        let grid = try await sample.artwork(0,settings:initial)
        precondition(grid.cols==28 && grid.rows==24)
        precondition(grid.bits.reduce(0) { $0+$1.nonzeroBitCount } == 2504)
        for kind in [ExportKind.png,.txt] {
            try await Exporter.write(kind:kind,to:dir.appendingPathComponent("grid."+kind.rawValue),
                info:sample.info,current:grid,settings:initial) { _ in }
        }
        let saved = try String(contentsOf:dir.appendingPathComponent("grid.txt"),encoding:.utf8)
        precondition(saved == grid.text)
        let png = try await Media(url:dir.appendingPathComponent("grid.png"))
        precondition(!png.info.moving && png.info.width > 0 && png.info.height > 0)
        print("Grid \(grid.cols)×\(grid.rows) · 2,504 dots")
        let cat = try await Media(url:root.appendingPathComponent("samples/招手猫.mp4"))
        let s = try await cat.defaults()
        let a = try await cat.artwork(0,settings:s)
        let b = try await cat.artwork(16,settings:s)
        precondition(a.text != b.text && cat.info.count == 48)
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
                precondition(reopened.info.count == 48 && abs(reopened.info.duration-4) < 0.05)
            }
        }
        print("Smoke tests passed")
    }
}
