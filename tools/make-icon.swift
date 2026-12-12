// Renders the 1024x1024 app icon at build time so no binary file lives in the repo.
// Design: vermilion disc over ink listening bars on paper background.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
let S = CGFloat(size)
// paper background
ctx.setFillColor(red: 0.980, green: 0.973, blue: 0.957, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
// listening bars (ink), heights like a month chart
ctx.setFillColor(red: 0.110, green: 0.102, blue: 0.090, alpha: 1)
let heights: [CGFloat] = [0.18, 0.30, 0.24, 0.42, 0.34, 0.52]
let barW = S * 0.075
let gap = S * 0.045
let totalW = barW * CGFloat(heights.count) + gap * CGFloat(heights.count - 1)
var x = (S - totalW) / 2
for h in heights {
    let bh = S * h
    let rect = CGRect(x: x, y: S * 0.16, width: barW, height: bh)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil))
    ctx.fillPath()
    x += barW + gap
}
// vermilion disc above the tallest bar
ctx.setFillColor(red: 0.780, green: 0.243, blue: 0.114, alpha: 1)
ctx.fillEllipse(in: CGRect(x: S * 0.70 - S * 0.09, y: S * 0.76 - S * 0.09,
                           width: S * 0.18, height: S * 0.18))

guard let img = ctx.makeImage() else { exit(1) }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let url = URL(fileURLWithPath: out)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, img, nil)
guard CGImageDestinationFinalize(dest) else { exit(1) }
print("wrote \(out)")
