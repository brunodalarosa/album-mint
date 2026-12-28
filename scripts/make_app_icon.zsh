#!/bin/zsh
# Generate AlbumMint.app's macOS 26 Liquid Glass icon from Assets/AppIconSource.png,
# masking it to the exact Apple macOS superellipse squircle with glass rim sheen
# and Dock drop shadow, then packing all 10 resolutions into an .icns via iconutil.
#
# Usage: scripts/make_app_icon.zsh [output.icns]
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
ROOT_DIR="${SCRIPT_DIR:h}"
SOURCE_PNG="${ROOT_DIR}/Assets/AppIconSource.png"
OUT="${1:-${ROOT_DIR}/dist/AppIcon.icns}"

[[ -f "${SOURCE_PNG}" ]] || { echo "error: Missing icon source artwork: ${SOURCE_PNG}" >&2; exit 1; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/albummint-icon.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT
ICONSET="${TMP}/AppIcon.iconset"
mkdir -p "${ICONSET}"

cat > "${TMP}/render.swift" <<'EOF'
import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: render <source.png> <iconset_dir>\n", stderr)
    exit(2)
}

let sourcePath = CommandLine.arguments[1]
let iconsetDir = CommandLine.arguments[2]

guard let imgSrc = CGImageSourceCreateWithURL(URL(fileURLWithPath: sourcePath) as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(imgSrc, 0, nil) else {
    fputs("Failed to load source artwork at \(sourcePath)\n", stderr)
    exit(1)
}

// 824x824 macOS superellipse (n = 5) centered on a 1024x1024 canvas.
func squirclePath(_ rect: CGRect, n: CGFloat = 5.0, samples: Int = 720) -> CGPath {
    let cx = rect.midX
    let cy = rect.midY
    let a = rect.width / 2.0
    let b = rect.height / 2.0
    let path = CGMutablePath()
    for i in 0...samples {
        let t = CGFloat(i) / CGFloat(samples) * 2.0 * .pi
        let ct = cos(t)
        let st = sin(t)
        let x = cx + a * (ct < 0 ? -1 : 1) * pow(abs(ct), 2.0 / n)
        let y = cy + b * (st < 0 ? -1 : 1) * pow(abs(st), 2.0 / n)
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

let rgb = CGColorSpaceCreateDeviceRGB()
let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let tile = squirclePath(tileRect)

func renderIcon(pixels: Int, to outPath: String) {
    let scale = CGFloat(pixels) / 1024.0
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: rgb,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    ) else {
        fputs("Failed to create CGContext for \(pixels)px\n", stderr)
        exit(1)
    }

    ctx.interpolationQuality = .high
    ctx.scaleBy(x: scale, y: scale)

    // Authentic macOS Dock drop shadow beneath the squircle tile.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 34,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.30)
    )
    ctx.addPath(tile)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.25, blue: 0.20, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Full-bleed Liquid Glass artwork masked cleanly to the Apple squircle.
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    ctx.draw(artwork, in: tileRect)
    ctx.restoreGState()

    // Hairline Liquid Glass specular rim.
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.36))
    ctx.setLineWidth(3.5)
    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(
              URL(fileURLWithPath: outPath) as CFURL,
              "public.png" as CFString,
              1,
              nil
          ) else {
        fputs("Failed to write PNG to \(outPath)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) {
        fputs("Failed to finalize PNG at \(outPath)\n", stderr)
        exit(1)
    }
}

let sizes: [(Int, String)] = [
    (16,   "icon_16x16.png"),
    (32,   "icon_16x16@2x.png"),
    (32,   "icon_32x32.png"),
    (64,   "icon_32x32@2x.png"),
    (128,  "icon_128x128.png"),
    (256,  "icon_128x128@2x.png"),
    (256,  "icon_256x256.png"),
    (512,  "icon_256x256@2x.png"),
    (512,  "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (pixels, filename) in sizes {
    renderIcon(pixels: pixels, to: "\(iconsetDir)/\(filename)")
}
EOF

swift "${TMP}/render.swift" "${SOURCE_PNG}" "${ICONSET}"

mkdir -p "$(dirname "${OUT}")"
iconutil -c icns "${ICONSET}" -o "${OUT}"
echo "Wrote ${OUT}"
