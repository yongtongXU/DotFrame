import Foundation
import CoreGraphics
import CoreText

enum TextSource {
    static func render(_ text: String) throws -> CGImage {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            throw DFError.message("请输入要转换的文字。")
        }
        let fontSize: CGFloat = 112
        let maxWidth = fontSize * 14
        let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorFromContextAttributeName as String): true
        ]
        // Wrap long lines before reducing to a character grid. Keep manual blank lines.
        let lineHeight = ceil(CTFontGetAscent(font) + CTFontGetDescent(font) + 8)
        let padding: CGFloat = 16
        var lines = [CTLine]()
        var width: CGFloat = 1
        for paragraph in text.split(omittingEmptySubsequences:false, whereSeparator:\.isNewline) {
            let value = NSAttributedString(string:String(paragraph), attributes:attrs)
            let typesetter = CTTypesetterCreateWithAttributedString(value)
            var start = 0
            repeat {
                try Task.checkCancellation()
                guard lines.count < CharacterGrid.maxRows else {
                    throw DFError.message("文字排版后超过 \(CharacterGrid.maxRows) 行，请分段转换。")
                }
                let count = CTTypesetterSuggestLineBreak(typesetter, start, maxWidth)
                guard count > 0 || value.length == 0 else {
                    throw DFError.message("无法排版这段文字，请尝试缩短内容。")
                }
                let line = CTTypesetterCreateLine(typesetter, CFRange(location:start,length:count))
                // Trailing whitespace can extend past the typesetter's break width.
                let advance = ceil(CTLineGetTypographicBounds(line, nil, nil, nil))
                width = max(width, min(maxWidth,advance))
                lines.append(line)
                start += count
            } while start < value.length
        }
        let size = CGSize(width:width + 2 * padding, height:CGFloat(lines.count) * lineHeight + 2 * padding)
        let scale = min(1, 3200 / size.height)
        guard let ctx = CGContext(data:nil, width:Int(ceil(size.width * scale)), height:Int(ceil(size.height * scale)),
                                  bitsPerComponent:8, bytesPerRow:0, space:CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw DFError.message("无法创建文字画布。")
        }
        ctx.scaleBy(x:scale,y:scale)
        ctx.setFillColor(CGColor.rgb(0x000000))
        ctx.fill(CGRect(origin:.zero, size:size))
        ctx.setFillColor(CGColor.rgb(0xFFFFFF))
        var baseline = size.height - padding - CTFontGetAscent(font) - 4
        for line in lines {
            ctx.textPosition = CGPoint(x:padding, y:baseline)
            CTLineDraw(line,ctx)
            baseline -= lineHeight
        }
        guard let image = ctx.makeImage() else { throw DFError.message("无法生成文字图像。") }
        return image
    }
}
