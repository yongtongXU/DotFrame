import Foundation
import ImageIO
import AVFoundation
import UniformTypeIdentifiers

struct MediaInfo: Sendable {
    enum Input: Sendable, Equatable {
        case file(URL)
        case text(String)
    }
    let input: Input
    let width, height: Int
    let duration: Double
    let fps: Int
    var url: URL? {
        if case .file(let url) = input { return url }
        return nil
    }
    var text: String? {
        if case .text(let value) = input { return value }
        return nil
    }
    var moving: Bool { duration > 0 }
    var count: Int { max(1, Int((duration * Double(fps)).rounded(.up))) }
    var size: String { "\(width) × \(height)" }
    var name: String { url?.lastPathComponent ?? "文本素材" }
}

struct Preview: Sendable {
    let original: CGImage
    let output: CGImage
    let art: Artwork
    let index: Int
}

// Keep the source, its orientation and its caches off the SwiftUI thread.
// At most a small window of decoded images is retained, even for long films.
actor Media {
    let info: MediaInfo
    private enum Decoder {
        case raster(CGImage)
        case image(CGImageSource, ends: [Double])
        case video(AVAssetImageGenerator)
    }
    private let decoder: Decoder
    private let cache = NSCache<NSNumber, CGImage>()
    private var firstPolarity: Bool?
    private var last: (Int,CGImage,Luma)?

    init(text: String) async throws {
        let image = try TextSource.render(text)
        info = MediaInfo(input:.text(text),width:image.width,height:image.height,duration:0,fps:12)
        decoder = .raster(image)
        firstPolarity = false
    }

    init(url: URL) async throws {
        guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path) else {
            throw DFError.message("无法打开本地文件，请检查文件是否仍在原处。")
        }
        if let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache:false] as CFDictionary),
           CGImageSourceGetCount(src) > 0,
           let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
           var w = props[kCGImagePropertyPixelWidth] as? Int,
           var h = props[kCGImagePropertyPixelHeight] as? Int {
            if (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 { swap(&w,&h) }
            let n = CGImageSourceGetCount(src)
            var stops = [Double]()
            if n > 1, let kind = CGImageSourceGetType(src) as String?,
               [UTType.gif.identifier, UTType.png.identifier].contains(kind) {
                var time = 0.0
                for i in 0..<n {
                    let meta = CGImageSourceCopyPropertiesAtIndex(src,i,nil) as? [CFString:Any]
                    let gif = meta?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
                    let png = meta?[kCGImagePropertyPNGDictionary] as? [CFString:Any]
                    let gifTime = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double
                    let pngTime = png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double ?? png?[kCGImagePropertyAPNGDelayTime] as? Double
                    time += max(0.02,gifTime ?? pngTime ?? 0.1)
                    stops.append(time)
                }
            }
            info = MediaInfo(input:.file(url),width:w,height:h,duration:stops.last ?? 0,fps:12)
            decoder = .image(src, ends:stops)
        } else {
            let asset = AVURLAsset(url:url)
            guard let track = try await asset.loadTracks(withMediaType:.video).first else {
                throw DFError.message("没有可读画面。请选取本机支持的图片或视频。")
            }
            let duration = try await asset.load(.duration).seconds
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let display = size.applying(transform)
            guard duration.isFinite, duration > 0, duration < 1e8 else {
                throw DFError.message("无法读取视频时长。")
            }
            info = MediaInfo(input:.file(url),width:Int(abs(display.width)),height:Int(abs(display.height)),duration:duration,fps:12)
            let gen = AVAssetImageGenerator(asset:asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width:1280,height:1280)
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = .zero
            decoder = .video(gen)
        }
        cache.totalCostLimit = 96*1024*1024
        cache.countLimit = 100
    }

    private func decode(_ index: Int) async throws -> CGImage {
        let key = NSNumber(value:index)
        if let image = cache.object(forKey:key) { return image }
        let image: CGImage
        switch decoder {
        case .raster(let image):
            return image
        case .image(let src, let ends):
            let target = Double(index)/Double(info.fps)
            let page = ends.isEmpty ? 0 : ends.firstIndex { $0 > target } ?? (ends.count-1)
            let opts: [CFString:Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:info.moving ? 1280 : 2400,
                kCGImageSourceShouldCacheImmediately:true]
            guard let result = CGImageSourceCreateThumbnailAtIndex(src,page,opts as CFDictionary) else {
                throw DFError.message("无法解码这张图片。")
            }
            image = result
        case .video(let gen):
            let time = CMTime(value:Int64(index),timescale:Int32(info.fps))
            let frame = try await gen.image(at:time)
            image = frame.image
        }
        cache.setObject(image,forKey:key,cost:image.bytesPerRow*image.height)
        return image
    }

    private func frame(_ index: Int) async throws -> (CGImage,Luma) {
        if let (id,img,y) = last, id == index { return (img,y) }
        let img = try await decode(index)
        let gray = try Luma(img,polarity:firstPolarity,findGrid:!info.moving && info.text == nil)
        if firstPolarity == nil { firstPolarity = gray.lightBackground }
        last = (index,img,gray)
        return (img,gray)
    }
    func defaults(columns: Int? = nil) async throws -> Settings {
        let (_,y) = try await frame(0)
        var s = Settings()
        let width = info.text == nil ? y.defaultWidth : max(32, y.width / 8)
        s.grid = CharacterGrid(aspect:y.aspect, columns:columns ?? width)
        return s
    }
    func preview(_ index: Int, settings: Settings) async throws -> Preview {
        let (image,gray) = try await frame(index)
        try Task.checkCancellation()
        let art = gray.convert(settings)
        return Preview(original:image,output:try art.image(limit:1600),art:art,index:index)
    }
    func artwork(_ index: Int, settings: Settings) async throws -> Artwork {
        let (_,gray) = try await frame(index)
        return gray.convert(settings)
    }
}
