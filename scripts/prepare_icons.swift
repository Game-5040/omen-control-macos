import AppKit
import CoreGraphics
import Foundation

// Reproducible macOS 26 App Icon Preprocessor
// Usage: swift prepare_icons.swift <icons_dir> <build_dir>
// - Inspects AppIcon-{Light,Dark,Clear}.png; removes opaque white exterior background if ever present
// - Outputs 1024x1024 padded (824x824 squircle, ~10% Apple margin) -> AppIcon.iconset (all 10 sizes for .icns)
// - Outputs 1024x1024 full-bleed squircle layers -> AppIcon.icon/Assets/{light,dark,clear}.png + icon.json for actool

struct PixelBuffer {
    let width: Int
    let height: Int
    var bytes: [UInt8] // RGBA non-premultiplied / premultipliedLast
}

func loadRGBA(path: String) -> PixelBuffer? {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let w = cg.width
    let h = cg.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &data,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: w * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return PixelBuffer(width: w, height: h, bytes: data)
}

func stripOpaqueWhiteBackgroundIfNeeded(_ buf: inout PixelBuffer) -> Bool {
    let w = buf.width
    let h = buf.height
    func alphaAt(_ x: Int, _ y: Int) -> UInt8 { buf.bytes[(y * w + x) * 4 + 3] }
    func isNearWhite(_ x: Int, _ y: Int) -> Bool {
        let i = (y * w + x) * 4
        let a = buf.bytes[i + 3]
        if a < 10 { return true }
        return buf.bytes[i] >= 244 && buf.bytes[i + 1] >= 244 && buf.bytes[i + 2] >= 244
    }

    // Only flood-fill if corners are actually opaque white
    let corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
    let hasOpaqueWhiteCorner = corners.contains { alphaAt($0.0, $0.1) > 200 && isNearWhite($0.0, $0.1) }
    guard hasOpaqueWhiteCorner else { return false }

    var visited = [Bool](repeating: false, count: w * h)
    var queue: [(Int, Int)] = []
    for (cx, cy) in corners where isNearWhite(cx, cy) {
        visited[cy * w + cx] = true
        queue.append((cx, cy))
    }
    var head = 0
    while head < queue.count {
        let (x, y) = queue[head]
        head += 1
        let idx = (y * w + x) * 4
        buf.bytes[idx] = 0
        buf.bytes[idx + 1] = 0
        buf.bytes[idx + 2] = 0
        buf.bytes[idx + 3] = 0
        for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] {
            if nx >= 0, nx < w, ny >= 0, ny < h, !visited[ny * w + nx], isNearWhite(nx, ny) {
                visited[ny * w + nx] = true
                queue.append((nx, ny))
            }
        }
    }
    return true
}

func alphaBoundingBox(_ buf: PixelBuffer, threshold: UInt8 = 8) -> CGRect {
    let w = buf.width
    let h = buf.height
    var minX = w, maxX = 0, minY = h, maxY = 0
    for y in 0..<h {
        for x in 0..<w {
            if buf.bytes[(y * w + x) * 4 + 3] > threshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    guard maxX >= minX, maxY >= minY else {
        return CGRect(x: 0, y: 0, width: w, height: h)
    }
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

func makeCGImage(from buf: PixelBuffer) -> CGImage? {
    var copy = buf.bytes
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &copy,
        width: buf.width,
        height: buf.height,
        bitsPerComponent: 8,
        bytesPerRow: buf.width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    return ctx.makeImage()
}

func renderPNG(from src: CGImage, cropRect: CGRect?, canvasSize: Int, contentSize: Int, outPath: String) -> Bool {
    let sourceImage: CGImage
    if let crop = cropRect, let cropped = src.cropping(to: crop) {
        sourceImage = cropped
    } else {
        sourceImage = src
    }
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: canvasSize * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return false }
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))
    let inset = CGFloat(canvasSize - contentSize) / 2.0
    ctx.draw(sourceImage, in: CGRect(x: inset, y: inset, width: CGFloat(contentSize), height: CGFloat(contentSize)))
    guard let outCG = ctx.makeImage() else { return false }
    let rep = NSBitmapImageRep(cgImage: outCG)
    guard let png = rep.representation(using: .png, properties: [:]) else { return false }
    do {
        try png.write(to: URL(fileURLWithPath: outPath))
        return true
    } catch {
        return false
    }
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift prepare_icons.swift <icons_dir> <build_dir>\n", stderr)
    exit(1)
}
let iconsDir = args[1]
let buildDir = args[2]
let fm = FileManager.default

let iconBundleDir = "\(buildDir)/AppIcon.icon"
let iconAssetsDir = "\(iconBundleDir)/Assets"
let iconsetDir = "\(buildDir)/AppIcon.iconset"

try? fm.removeItem(atPath: iconBundleDir)
try? fm.removeItem(atPath: iconsetDir)
try fm.createDirectory(atPath: iconAssetsDir, withIntermediateDirectories: true)
try fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

let variants: [(srcName: String, outName: String)] = [
    ("AppIcon-Light.png", "light.png"),
    ("AppIcon-Dark.png", "dark.png"),
    ("AppIcon-Clear.png", "clear.png")
]

var lightCG: CGImage? = nil
var lightBBox: CGRect = .zero

for v in variants {
    let srcPath = "\(iconsDir)/\(v.srcName)"
    guard var buf = loadRGBA(path: srcPath) else {
        fputs("ERROR: Failed to load \(srcPath)\n", stderr)
        exit(1)
    }
    let stripped = stripOpaqueWhiteBackgroundIfNeeded(&buf)
    let bbox = alphaBoundingBox(buf)
    guard let cg = makeCGImage(from: buf) else {
        fputs("ERROR: Failed to create CGImage for \(v.srcName)\n", stderr)
        exit(1)
    }
    print("[icon-prep] \(v.srcName): \(buf.width)x\(buf.height) whiteStripped=\(stripped) bbox=\(Int(bbox.origin.x)),\(Int(bbox.origin.y)) \(Int(bbox.width))x\(Int(bbox.height))")

    // Full-bleed 1024x1024 for macOS 26 Icon Composer (.icon applies native 10% Dock padding & Squircle clip)
    let fullOut = "\(iconAssetsDir)/\(v.outName)"
    guard renderPNG(from: cg, cropRect: bbox, canvasSize: 1024, contentSize: 1024, outPath: fullOut) else {
        fputs("ERROR: Failed to write \(fullOut)\n", stderr)
        exit(1)
    }

    if v.outName == "light.png" {
        lightCG = cg
        lightBBox = bbox
    }
}

// Generate all 10 standard macOS .iconset sizes (824/1024 = 80.5% squircle centered with ~10% Apple safety margin)
guard let lcg = lightCG else { exit(1) }
let icnsSizes: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]
for item in icnsSizes {
    let contentPx = max(1, Int((Double(item.px) * 824.0 / 1024.0).rounded()))
    let outPath = "\(iconsetDir)/\(item.name)"
    guard renderPNG(from: lcg, cropRect: lightBBox, canvasSize: item.px, contentSize: contentPx, outPath: outPath) else {
        fputs("ERROR: Failed to render \(outPath)\n", stderr)
        exit(1)
    }
}

// Emit macOS 26 Icon Composer icon.json (Light / Dark / Clear adaptive appearances)
let iconJSON = """
{
  "fill-specializations": [
    { "value": { "solid": "extended-srgb:1.0,0.97,0.98,1.0" } },
    { "appearance": "dark", "value": { "solid": "extended-srgb:0.15,0.11,0.14,1.0" } },
    { "appearance": "tinted", "value": { "solid": "extended-srgb:1.0,1.0,1.0,0.0" } }
  ],
  "groups": [
    {
      "specular": false,
      "shadow": { "kind": "none", "opacity": 0.0 },
      "translucency": { "enabled": false, "value": 0.0 },
      "layers": [
        {
          "glass": false,
          "image-name": "light.png",
          "name": "Light",
          "hidden-specializations": [
            { "value": false },
            { "appearance": "dark", "value": true },
            { "appearance": "tinted", "value": true }
          ]
        },
        {
          "glass": false,
          "image-name": "dark.png",
          "name": "Dark",
          "hidden-specializations": [
            { "value": true },
            { "appearance": "dark", "value": false }
          ]
        },
        {
          "glass": true,
          "image-name": "clear.png",
          "name": "Clear",
          "hidden-specializations": [
            { "value": true },
            { "appearance": "tinted", "value": false }
          ]
        }
      ]
    }
  ],
  "supported-platforms": {
    "squares": ["macOS"]
  }
}
"""
try iconJSON.write(toFile: "\(iconBundleDir)/icon.json", atomically: true, encoding: .utf8)
print("[icon-prep] OK -> \(iconBundleDir) + \(iconsetDir)")
