import Foundation
import CoreGraphics
import ImageIO

let dir = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory:true)
let space = CGColorSpace(name:CGColorSpace.sRGB)!
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let px = size * scale
        let ctx = CGContext(data:nil,width:px,height:px,bitsPerComponent:8,bytesPerRow:0,
                            space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x:CGFloat(px)/1024,y:CGFloat(px)/1024)
        let box = CGRect(x:100,y:100,width:824,height:824)
        let path = CGPath(roundedRect:box,cornerWidth:185,cornerHeight:185,transform:nil)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-14),blur:24,color:CGColor(gray:0,alpha:0.4))
        ctx.addPath(path);ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path);ctx.clip()
        let colors = [CGColor(srgbRed:0.18,green:0.24,blue:0.28,alpha:1),
                      CGColor(srgbRed:0.045,green:0.062,blue:0.10,alpha:1)]
        let grad = CGGradient(colorsSpace:space,colors:colors as CFArray,locations:[0,1])!
        ctx.drawLinearGradient(grad,start:CGPoint(x:260,y:928),end:CGPoint(x:650,y:82),options:[])
        ctx.setStrokeColor(CGColor(gray:1,alpha:0.24));ctx.setLineWidth(10)
        ctx.addPath(path);ctx.strokePath()
        let mark = ["1111100","1100110","1100011","1102011","1100011","1100110","1111100"]
        for (y,row) in mark.enumerated() {
            for (x,c) in row.enumerated() where c != "0" {
                let k = CGFloat(x+y)/12
                let tint = CGColor(srgbRed:0.64-0.3*k,green:0.98-0.08*k,blue:0.76+0.18*k,alpha:1)
                ctx.setFillColor(c=="2" ? CGColor(gray:1,alpha:1):tint)
                ctx.fillEllipse(in:CGRect(x:205+90*x,y:745-90*y,width:74,height:74))
            }
        }
        let file = dir.appendingPathComponent("icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png")
        let out = CGImageDestinationCreateWithURL(file as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(out,ctx.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(out))
    }
}
