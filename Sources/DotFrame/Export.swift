import Foundation
import ImageIO
import AVFoundation
import UniformTypeIdentifiers

enum ExportKind: String, CaseIterable, Identifiable, Sendable {
    case txt, png, gif, mp4, html
    var id: Self { self }
    var name: String {
        switch self {
        case .txt: return "当前帧文字 · TXT"
        case .png: return "当前帧图片 · PNG"
        case .gif: return "循环动图 · GIF"
        case .mp4: return "无声视频 · MP4"
        case .html: return "离线文字网页 · HTML"
        }
    }
    var icon: String {
        switch self {
        case .txt: return "doc.plaintext"
        case .png: return "photo"
        case .gif: return "repeat"
        case .mp4: return "film"
        case .html: return "safari"
        }
    }
    var type: UTType {
        switch self {
        case .txt: return .plainText
        case .png: return .png
        case .gif: return .gif
        case .mp4: return .mpeg4Movie
        case .html: return .html
        }
    }
    var needsMotion: Bool { self == .gif || self == .mp4 }
}

private final class MovieWriter {
    let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let fps: Int
    init(url: URL, width: Int, height: Int, fps: Int) throws {
        self.fps = fps
        writer = try AVAssetWriter(outputURL:url,fileType:.mp4)
        let compression: [String:Any] = [
            AVVideoAverageBitRateKey:min(18_000_000,max(2_500_000,width*height*5)),
            AVVideoExpectedSourceFrameRateKey:fps,
            AVVideoMaxKeyFrameIntervalKey:fps*2]
        let settings: [String:Any] = [
            AVVideoCodecKey:AVVideoCodecType.h264,
            AVVideoWidthKey:width, AVVideoHeightKey:height,
            AVVideoCompressionPropertiesKey:compression]
        input = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        input.expectsMediaDataInRealTime = false
        let attrs: [String:Any] = [
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,
            kCVPixelBufferCGImageCompatibilityKey as String:true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String:true]
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:attrs)
        guard writer.canAdd(input) else { throw DFError.message("无法使用 H.264 编码器。") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? DFError.message("无法创建 MP4。") }
        writer.startSession(atSourceTime:.zero)
    }
    func append(_ image: CGImage, index: Int) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? DFError.message("编码中断。") }
            try await Task.sleep(nanoseconds:3_000_000)
        }
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer) == kCVReturnSuccess, let pixel = buffer
        else { throw DFError.message("无法分配视频帧。") }
        try autoreleasepool {
            CVPixelBufferLockBaseAddress(pixel,[])
            defer { CVPixelBufferUnlockBaseAddress(pixel,[]) }
            guard let ctx = CGContext(data:CVPixelBufferGetBaseAddress(pixel),width:image.width,height:image.height,
                bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixel),
                space:CGColorSpace(name:CGColorSpace.sRGB)!,
                bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            else { throw DFError.message("视频帧绘制失败。") }
            ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        }
        guard adaptor.append(pixel,withPresentationTime:CMTime(value:Int64(index),timescale:Int32(fps)))
        else { throw writer.error ?? DFError.message("写入视频失败。") }
    }
    func finish(seconds: Double) async throws {
        writer.endSession(atSourceTime:CMTime(seconds:seconds,preferredTimescale:60000))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? DFError.message("视频未能完成。") }
    }
    deinit { if writer.status == .writing { writer.cancelWriting() } }
}

struct Exporter {
    static func write(kind: ExportKind, to target: URL, info: MediaInfo, current: Artwork,
                      settings: Settings, update: @escaping @Sendable (Double) -> Void) async throws {
        // Work beside the destination so a cancellation cannot truncate an existing file.
        let tmp = target.deletingLastPathComponent().appendingPathComponent(".dotframe-\(UUID().uuidString).\(kind.rawValue)")
        defer { try? FileManager.default.removeItem(at:tmp) }
        switch kind {
        case .txt:
            try current.text.write(to:tmp,atomically:false,encoding:.utf8)
        case .png:
            guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL,UTType.png.identifier as CFString,1,nil)
            else { throw DFError.message("无法创建图片。") }
            CGImageDestinationAddImage(dest,try current.image(),nil)
            guard CGImageDestinationFinalize(dest) else { throw DFError.message("PNG 写入失败。") }
        case .gif, .mp4, .html:
            // A static HTML document embeds the exact preview, including in-memory text.
            var media: Media?
            if info.moving, let url = info.url { media = try await Media(url:url) }
            var movie: MovieWriter?
            var gif: CGImageDestination?
            var web: FileHandle?
            if kind == .gif {
                guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL,UTType.gif.identifier as CFString,info.count,nil)
                else { throw DFError.message("无法创建 GIF。") }
                gif = dest
                CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
            }
            if kind == .html {
                try Data(webHeader(ink:settings.ink,fps:info.fps).utf8).write(to:tmp)
                web = try FileHandle(forWritingTo:tmp)
                try web?.seekToEnd()
            }
            for n in 0..<info.count {
                try Task.checkCancellation()
                let art = try await media?.artwork(n,settings:settings) ?? current
                if let web {
                    let json = String(decoding:try JSONEncoder().encode(art.lines.joined(separator:"\n")),as:UTF8.self)
                    let escaped = json.replacingOccurrences(of:"<",with:"\\u003c")
                    try web.write(contentsOf:Data((escaped+",\n").utf8))
                } else if let gif {
                    let mark = { (i:Int) in (100*Double(i)/Double(info.fps)).rounded() }
                    let delay = (mark(n+1)-mark(n))/100
                    let opts = [kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:delay]]
                    CGImageDestinationAddImage(gif,try art.image(limit:1080),opts as CFDictionary)
                } else {
                    let image = try art.image(limit:1920)
                    if movie == nil {
                        movie = try MovieWriter(url:tmp,width:image.width,height:image.height,fps:info.fps)
                    }
                    try await movie?.append(image,index:n)
                }
                if n % 3 == 0 { update(0.96*Double(n+1)/Double(info.count)) }
            }
            try Task.checkCancellation()
            if let web { try web.write(contentsOf:Data(webEnd.utf8)); try web.close() }
            if let gif, !CGImageDestinationFinalize(gif) { throw DFError.message("GIF 编码失败。") }
            if let movie { try await movie.finish(seconds:info.duration) }
        }
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath:target.path) {
            _ = try FileManager.default.replaceItemAt(target,withItemAt:tmp)
        } else {
            try FileManager.default.moveItem(at:tmp,to:target)
        }
        update(1)
    }
    static func webHeader(ink: Ink, fps: Int) -> String {
        """
        <!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>DotFrame · 字符画</title>
        <style>
        *{box-sizing:border-box}body{margin:0;background:#222529;color:#ccd2d8;font:14px system-ui;display:grid;grid-template-rows:52px 1fr 64px;height:100dvh;overflow:hidden}
        header,footer{display:flex;align-items:center;gap:14px;padding:0 4vw}header{color:#83ebc4;letter-spacing:.15em;font-weight:bold}
        main{min-height:0}pre{position:absolute;left:50%;top:49%;color:#\(String(format:"%06x",ink.rawValue));font:28px/30px Menlo,monospace;margin:0;user-select:all}
        button{background:#40454b;border:0;border-radius:8px;color:white;padding:8px 12px;cursor:pointer}input{accent-color:#83ebc4;flex:1;min-width:20px}output{font-variant-numeric:tabular-nums}
        </style><header>⣿ DOTFRAME</header><main><pre></pre></main>
        <footer><button id="toggle">暂停</button><input type="range" aria-label="帧" min="0"><output></output><button id="copy">复制文字</button></footer>
        <script>const fps=\(fps),pictures=[
        """
    }
    static let webEnd = """
    ];const $=s=>document.querySelector(s),pre=$('pre'),bar=$('input'),btn=$('#toggle');
    let playing=pictures.length>1,idx=0,start=performance.now();
    function draw(i){idx=i;bar.value=i;pre.textContent=pictures[i];$('output').textContent=(i+1)+' / '+pictures.length}
    function fit(){const s=Math.min(innerWidth*.94/pre.offsetWidth,(innerHeight-124)/pre.offsetHeight);pre.style.transform='translate(-50%,-50%) scale('+Math.max(s,.01)+')'}
    function frame(now){if(playing){let n=Math.floor((now-start)*fps/1000)%pictures.length;if(n>=0&&n!=idx)draw(n)}requestAnimationFrame(frame)}
    function pause(){playing=false;btn.textContent='播放'}
    btn.onclick=()=>{if(playing){pause()}else{playing=true;start=performance.now()-idx*1000/fps;btn.textContent='暂停'}};
    bar.oninput=()=>{pause();draw(+bar.value)};
    $('#copy').onclick=async function(){try{await navigator.clipboard.writeText(pre.textContent);this.textContent='已复制'}catch{pause();getSelection().selectAllChildren(pre);this.textContent=document.execCommand('copy')?'已复制':'请手动复制'}setTimeout(()=>this.textContent='复制文字',1400)};
    bar.max=pictures.length-1;draw(0);fit();onresize=fit;document.fonts.ready.then(fit);
    if(playing){requestAnimationFrame(frame)}else{bar.hidden=btn.hidden=$('output').hidden=true}
    </script></html>
    """
}
