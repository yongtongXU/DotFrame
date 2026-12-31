import Foundation
import CoreGraphics
import CoreText

enum DFError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

enum GlyphStyle: String, CaseIterable, Identifiable, Sendable {
    case braille = "盲文点阵", ascii = "ASCII", blocks = "方块", custom = "自定义"
    var id: Self { self }
}
enum Treatment: String, CaseIterable, Identifiable, Sendable {
    case solid = "剪影", tone = "灰阶", edge = "轮廓"
    var id: Self { self }
}
enum Ink: Int, CaseIterable, Identifiable, Sendable {
    case pearl = 0xE7EAEE, mint = 0x6FEAC1, gold = 0xFFC476, violet = 0xBDA2FF
    var id: Self { self }
    var label: String {
        switch self {
        case .pearl: return "月白"
        case .mint: return "薄荷绿"
        case .gold: return "琥珀"
        case .violet: return "浅紫"
        }
    }
}

// Use the source ratio to avoid rounding drift between slider adjustments.
struct CharacterGrid: Equatable, Sendable {
    static let maxColumns = 160
    static let maxRows = 200
    private let aspect: Double
    private(set) var columns = 48
    private(set) var rows = 1
    private(set) var linked = true

    init(aspect: Double, columns: Int) {
        self.aspect = aspect
        setColumns(columns)
    }

    var columnRange: ClosedRange<Int> {
        let limit = max(1, Int((Double(Self.maxRows) + 0.5).nextDown / aspect))
        return min(8, limit)...(linked ? min(Self.maxColumns, limit) : Self.maxColumns)
    }
    var rowRange: ClosedRange<Int> {
        guard linked else { return 1...Self.maxRows }
        return height(for:columnRange.lowerBound)...height(for:columnRange.upperBound)
    }
    private func height(for width: Int) -> Int {
        min(Self.maxRows, max(1, Int((Double(width) * aspect).rounded())))
    }
    mutating func setColumns(_ value: Int) {
        columns = min(columnRange.upperBound, max(columnRange.lowerBound, value))
        if linked { rows = height(for:columns) }
    }
    mutating func setRows(_ value: Int) {
        rows = min(rowRange.upperBound, max(rowRange.lowerBound, value))
        if linked {
            let width = Int((Double(rows) / aspect).rounded())
            columns = min(columnRange.upperBound, max(columnRange.lowerBound, width))
        }
    }
    mutating func toggleLink() {
        linked.toggle()
        if linked { setColumns(columns) }
    }
    mutating func reuseSize(from previous: CharacterGrid) {
        linked = previous.linked
        setColumns(previous.columns)
        if !linked { setRows(previous.rows) }
    }
}

struct Settings: Equatable, Sendable {
    var style = GlyphStyle.braille
    var mode = Treatment.solid
    var grid = CharacterGrid(aspect:0.6,columns:48)
    var threshold = 128
    var contrast = 1.0
    var inverse = false
    var ink = Ink.pearl
    var ramp = " .+*#@"
    var characters: [Character] {
        switch style {
        case .ascii: return Array(" .:-=+*#%@")
        case .blocks: return Array(" ░▒▓█")
        case .custom:
            let clean = Array(ramp.filter { !$0.isNewline && $0 != "\t" }.prefix(32))
            return clean.count > 1 ? clean : [" ", clean.first ?? "●"]
        case .braille: return []
        }
    }
}
extension CGColor {
    static func rgb(_ v: Int) -> CGColor {
        CGColor(srgbRed: CGFloat((v >> 16) & 255)/255, green: CGFloat((v >> 8) & 255)/255,
                blue: CGFloat(v & 255)/255, alpha: 1)
    }
}

struct Luma: Sendable {
    var width: Int
    var height: Int
    var lightBackground: Bool
    var pixels: [UInt8]
    var originalGrid = false
    var defaultWidth: Int { originalGrid ? width / 2 : 48 }
    var aspect: Double { Double(height) / Double(width) * (originalGrid ? 0.5 : 0.6) }

    init(_ image: CGImage, polarity: Bool? = nil, findGrid: Bool = false) throws {
        let w = image.width, h = image.height
        guard w > 0, h > 0, w*h <= 25_000_000 else { throw DFError.message("图像尺寸无效") }
        var raw = [UInt8](repeating: 0, count: w*h*4)
        try raw.withUnsafeMutableBytes { bytes in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw DFError.message("无法读取图像颜色")
            }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var yValues = [UInt8](repeating: 0, count: w*h)
        var bright = 0, border = 0, transparent = 0, sum = 0, weight = 0
        for y in 0..<h {
            for x in 0..<w {
                let k = y*w+x, i = k*4
                let value = (77*Int(raw[i]) + 150*Int(raw[i+1]) + 29*Int(raw[i+2]) + 128) >> 8
                yValues[k] = UInt8(value)
                if polarity == nil {
                    sum += value
                    weight += Int(raw[i+3])
                    if x <= w/14 || y <= h/14 || x >= w-w/14-1 || y >= h-h/14-1 {
                        border += 1
                        if value > 144 { bright += 1 }
                        if raw[i+3] < 100 { transparent += 1 }
                    }
                }
            }
        }
        // Lock background polarity to the first frame for an entire animation.
        let white = polarity ?? (transparent > border/2 ? 2*sum < weight : bright > border/2)
        if white {
            for i in yValues.indices { yValues[i] = raw[i*4+3] &- yValues[i] }
        }
        width = w; height = h; lightBackground = white; pixels = yValues
        if findGrid { recoverGrid() }
    }

    // Detect separated rows and columns of dots before resampling a screenshot.
    private mutating func recoverGrid() {
        func centers(_ hits: [Bool], group: Int) -> [Int] {
            var v = [Int](), i = 0
            while i < hits.count {
                if !hits[i] { i += 1; continue }
                let first = i
                while i < hits.count && hits[i] { i += 1 }
                v.append((first+i-1)/2)
            }
            let n = v.count
            guard n >= 6*group, n % group == 0 else { return [] }
            let step = Double(v[n-group]-v[0]) / Double(n/group-1)
            guard step >= Double(2*group),
                  Double(v[group]-v[group-1]) >= step*1.12/Double(group) else { return [] }
            for j in group..<n where abs(Double(v[j]-v[j-group])-step) > 1.6 { return [] }
            return v
        }
        var xs = [Bool](repeating: false, count: width)
        var ys = [Bool](repeating: false, count: height)
        var lit = 0
        for y in 0..<height {
            for x in 0..<width where pixels[y*width+x] > 128 {
                xs[x] = true; ys[y] = true; lit += 1
            }
        }
        guard lit > 30 && lit < width*height/4 else { return }
        let xx = centers(xs, group: 2), yy = centers(ys, group: 4)
        guard (12...320).contains(xx.count), (24...800).contains(yy.count) else { return }
        var data = [UInt8]()
        for y in yy { for x in xx { data.append(pixels[y*width+x] > 128 ? 255 : 0) } }
        pixels = data; width = xx.count; height = yy.count; originalGrid = true
    }

    private func sample(_ w: Int, _ h: Int) -> [Int] {
        var a = [Int](repeating: 0, count: w*h)
        for y in 0..<h {
            let y0 = y*height/h, y1 = max(y0+1,(y+1)*height/h)
            for x in 0..<w {
                let x0 = x*width/w, x1 = max(x0+1,(x+1)*width/w)
                var sum = 0
                for j in y0..<y1 {
                    let p = j*width
                    for i in x0..<x1 { sum += Int(pixels[p+i]) }
                }
                let n = (y1-y0)*(x1-x0)
                a[y*w+x] = (sum+n/2)/n
            }
        }
        return a
    }

    func convert(_ s: Settings) -> Artwork {
        let cols = s.grid.columns, rows = s.grid.rows
        let braille = s.style == .braille
        let w = cols*(braille ? 2 : 1), h = rows*(braille ? 4 : 1)
        var a = sample(w, h)
        if s.mode == .edge && w > 2 && h > 2 {
            let old = a
            a = Array(repeating: 0, count: w*h)
            for y in 1..<(h-1) {
                for x in 1..<(w-1) {
                    let i = y*w+x
                    let dx = old[i-w+1]-old[i-w-1] + 2*(old[i+1]-old[i-1]) + old[i+w+1]-old[i+w-1]
                    let dy = old[i+w-1]-old[i-w-1] + 2*(old[i+w]-old[i-w]) + old[i+w+1]-old[i-w+1]
                    a[i] = min(255,(abs(dx)+abs(dy))/2)
                }
            }
        }
        let order = [0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5]
        var bits = [UInt8](repeating: 0, count: rows*cols)
        var lines = [String]()
        let ramp = s.characters
        for y in 0..<h {
            var line = ""
            for x in 0..<w {
                let v = min(255,max(0,Int((Double(a[y*w+x]-128)*s.contrast+128).rounded())))
                if braille {
                    var t = s.threshold
                    if s.mode == .tone { t += order[(y%4)*4+x%4]*16-120 }
                    if (v >= min(255,max(1,t))) != s.inverse {
                        bits[(y/4)*cols+x/2] |= Artwork.dot[(y%4)*2+x%2]
                    }
                } else {
                    let value = s.mode == .tone ? min(255,max(0,v+128-s.threshold)) : (v >= s.threshold ? 255 : 0)
                    line.append(ramp[((s.inverse ? 255-value : value)*(ramp.count-1)+127)/255])
                }
            }
            if !braille { lines.append(line) }
        }
        if braille {
            for y in 0..<rows {
                var line = ""
                for x in 0..<cols {
                    line.unicodeScalars.append(UnicodeScalar(0x2800 + Int(bits[y*cols+x]))!)
                }
                lines.append(line)
            }
        }
        return Artwork(cols: cols, rows: rows, lines: lines, bits: braille ? bits : [], ink: s.ink)
    }
}

struct Artwork: Sendable {
    static let dot: [UInt8] = [1,8,2,16,4,32,64,128]
    static let paper = 0x222529
    let cols: Int, rows: Int
    let lines: [String]
    let bits: [UInt8]
    let ink: Ink
    var text: String { lines.joined(separator: "\n") + "\n" }
    var markdown: String {
        let body = text
        // Custom ramps can produce a row of backticks inside the code block.
        var length = 3, run = 0
        for byte in body.utf8 {
            run = byte == 0x60 ? run + 1 : 0
            length = max(length, run + 1)
        }
        let fence = String(repeating:"`", count:length)
        return "\(fence)text\n\(body)\(fence)\n"
    }
    var nativeSize: CGSize { CGSize(width: cols*18+36, height: rows*30+36) }

    func image(limit: Int = 3200) throws -> CGImage {
        let size = nativeSize
        let scale = min(1,CGFloat(limit)/max(size.width,size.height))
        let w = 2*max(1,Int((size.width*scale/2).rounded()))
        let h = 2*max(1,Int((size.height*scale/2).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw DFError.message("无法创建绘图缓冲区")
        }
        ctx.scaleBy(x: CGFloat(w)/size.width, y: CGFloat(h)/size.height)
        ctx.setFillColor(.rgb(Self.paper))
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(.rgb(ink.rawValue))
        if !bits.isEmpty {
            for row in 0..<rows {
                for col in 0..<cols {
                    let mask = bits[row*cols+col]
                    if mask == 0 { continue }
                    let left = CGFloat(18*col)+23.7, top = size.height-CGFloat(30*row)-23.55
                    for bit in 0..<8 where mask & Self.dot[bit] != 0 {
                        let x = left+CGFloat(bit%2)*6.6, y = top-CGFloat(bit/2)*6.3
                        ctx.fillEllipse(in: CGRect(x: x-1.65,y: y-1.65,width: 3.3,height: 3.3))
                    }
                }
            }
        } else {
            let font = CTFontCreateWithName("Menlo-Bold" as CFString, 26, nil)
            let attrs: [NSAttributedString.Key: Any] = [
                .init(kCTFontAttributeName as String):font,
                .init(kCTForegroundColorFromContextAttributeName as String): true]
            var cache = [Character:(CTLine,CGFloat)]()
            for (y,line) in lines.enumerated() {
                for (x,c) in line.enumerated() where c != " " {
                    if cache[c] == nil {
                        let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(c), attributes: attrs))
                        cache[c] = (l, CGFloat(CTLineGetTypographicBounds(l,nil,nil,nil)))
                    }
                    if let (glyph,width) = cache[c] {
                        ctx.saveGState()
                        ctx.translateBy(x: CGFloat(x*18+27), y: size.height-CGFloat(y*30+42))
                        let k = min(1,18/max(1,width))
                        ctx.scaleBy(x: k,y: k)
                        ctx.textPosition = CGPoint(x: -width/2,y: 0)
                        CTLineDraw(glyph,ctx)
                        ctx.restoreGState()
                    }
                }
            }
        }
        guard let result = ctx.makeImage() else { throw DFError.message("绘制失败") }
        return result
    }
}
