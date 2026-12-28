#!/bin/zsh
# Generate AlbumMint.app's Concept A icon (Glass Photo Stack + Mint-Leaf Pin)
# with CoreGraphics, then pack it into an .icns bundle via iconutil.
#
# Usage: scripts/make_app_icon.zsh [output.icns]
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
ROOT_DIR="${SCRIPT_DIR:h}"
OUT="${1:-${ROOT_DIR}/dist/AppIcon.icns}"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/albummint-icon.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT
ICONSET="${TMP}/AppIcon.iconset"
mkdir -p "${ICONSET}"

cat > "${TMP}/render.swift" <<'EOF'
import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count >= 3,
      let pixels = Int(CommandLine.arguments[2]), pixels > 0 else {
    fputs("Usage: render <output.png> <pixels>\n", stderr)
    exit(2)
}

let outPath = CommandLine.arguments[1]
let size = CGFloat(pixels)
let scale = size / 1024.0
let rgb = CGColorSpaceCreateDeviceRGB()

guard let ctx = CGContext(
    data: nil,
    width: pixels,
    height: pixels,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: rgb,
    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

func hex(_ value: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((value >> 16) & 0xFF) / 255.0
    let g = CGFloat((value >> 8) & 0xFF) / 255.0
    let b = CGFloat(value & 0xFF) / 255.0
    return rgba(r, g, b, alpha)
}

func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// 824x824 macOS superellipse (n = 5) centered on 1024x1024 canvas.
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

ctx.scaleBy(x: scale, y: scale)

let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let tile = squirclePath(tileRect)

// Deep-to-fresh mint palette: #0D4F3B bottom -> #1FA474 mid -> #64E8B2 top.
let topMint = hex(0x64E8B2)
let midMint = hex(0x1FA474)
let deepMint = hex(0x0D4F3B)

// Tile drop shadow.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 38, color: rgba(0, 0, 0, 0.34))
ctx.addPath(tile)
ctx.setFillColor(deepMint)
ctx.fillPath()
ctx.restoreGState()

// Tile gradient + top radial glow + subtle bottom vignette.
ctx.saveGState()
ctx.addPath(tile)
ctx.clip()

let bgGrad = CGGradient(
    colorsSpace: rgb,
    colors: [topMint, midMint, deepMint] as CFArray,
    locations: [0.0, 0.50, 1.0]
)!
ctx.drawLinearGradient(
    bgGrad,
    start: CGPoint(x: 512, y: 924),
    end: CGPoint(x: 512, y: 100),
    options: []
)

let topGlow = CGGradient(
    colorsSpace: rgb,
    colors: [hex(0xB8FFE2, alpha: 0.52), rgba(1, 1, 1, 0.0)] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawRadialGradient(
    topGlow,
    startCenter: CGPoint(x: 420, y: 890),
    startRadius: 0,
    endCenter: CGPoint(x: 420, y: 890),
    endRadius: 620,
    options: []
)

let bottomVignette = CGGradient(
    colorsSpace: rgb,
    colors: [rgba(0.02, 0.14, 0.10, 0.0), rgba(0.02, 0.14, 0.10, 0.28)] as CFArray,
    locations: [0.45, 1.0]
)!
ctx.drawLinearGradient(
    bottomVignette,
    start: CGPoint(x: 512, y: 540),
    end: CGPoint(x: 512, y: 100),
    options: []
)
ctx.restoreGState()

// Translucent frosted rim around the squircle.
ctx.saveGState()
ctx.addPath(tile)
ctx.setStrokeColor(rgba(1, 1, 1, 0.42))
ctx.setLineWidth(4.5)
ctx.strokePath()
ctx.restoreGState()

// MARK: - Frosted-Glass Photo Cards

func drawFrostedPhotoCard(
    center: CGPoint,
    width: CGFloat,
    rotationDegrees: CGFloat,
    fillAlpha: CGFloat,
    warmHorizon: Bool
) {
    let height = width * 1.18
    let border = width * 0.085
    let bottomBorder = width * 0.22

    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: rotationDegrees * .pi / 180.0)

    let card = CGRect(x: -width / 2.0, y: -height / 2.0, width: width, height: height)
    let cardPath = roundedRect(card, radius: width * 0.095)

    // Soft card drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgba(0.03, 0.18, 0.13, 0.34))
    ctx.addPath(cardPath)
    ctx.setFillColor(rgba(0.95, 1.0, 0.98, fillAlpha))
    ctx.fillPath()
    ctx.restoreGState()

    // Frosted glass card body with subtle top-to-bottom sheen.
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    let glassGrad = CGGradient(
        colorsSpace: rgb,
        colors: [
            rgba(0.98, 1.0, 0.99, min(fillAlpha + 0.06, 0.96)),
            rgba(0.84, 0.97, 0.92, fillAlpha * 0.94)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        glassGrad,
        start: CGPoint(x: 0, y: card.maxY),
        end: CGPoint(x: 0, y: card.minY),
        options: []
    )
    ctx.restoreGState()

    // Inner photo artwork window (subtle mint-sky horizon landscape).
    let photoRect = CGRect(
        x: card.minX + border,
        y: card.minY + bottomBorder,
        width: card.width - 2.0 * border,
        height: card.height - border - bottomBorder
    )
    let photoPath = roundedRect(photoRect, radius: width * 0.045)
    ctx.saveGState()
    ctx.addPath(photoPath)
    ctx.clip()

    let skyColors: [CGColor] = warmHorizon
        ? [hex(0xB9F6DC), hex(0x63DBAF), hex(0x289B74)]
        : [hex(0xCEFBE8), hex(0x7DE5BF), hex(0x2FAE84)]
    let skyGrad = CGGradient(
        colorsSpace: rgb,
        colors: skyColors as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        skyGrad,
        start: CGPoint(x: photoRect.midX, y: photoRect.maxY),
        end: CGPoint(x: photoRect.midX, y: photoRect.minY),
        options: []
    )

    // Soft sun / moon orb.
    let orbR = photoRect.width * 0.12
    let orbC = CGPoint(
        x: photoRect.minX + photoRect.width * (warmHorizon ? 0.72 : 0.28),
        y: photoRect.minY + photoRect.height * 0.70
    )
    ctx.setFillColor(rgba(1.0, 1.0, 0.96, 0.88))
    ctx.fillEllipse(in: CGRect(x: orbC.x - orbR, y: orbC.y - orbR, width: orbR * 2, height: orbR * 2))

    // Distant ridge.
    let farRidge = CGMutablePath()
    farRidge.move(to: CGPoint(x: photoRect.minX, y: photoRect.minY))
    farRidge.addLine(to: CGPoint(x: photoRect.minX, y: photoRect.minY + photoRect.height * 0.36))
    farRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.30, y: photoRect.minY + photoRect.height * 0.54))
    farRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.56, y: photoRect.minY + photoRect.height * 0.39))
    farRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.80, y: photoRect.minY + photoRect.height * 0.58))
    farRidge.addLine(to: CGPoint(x: photoRect.maxX, y: photoRect.minY + photoRect.height * 0.44))
    farRidge.addLine(to: CGPoint(x: photoRect.maxX, y: photoRect.minY))
    farRidge.closeSubpath()
    ctx.addPath(farRidge)
    ctx.setFillColor(hex(0x166B51, alpha: 0.72))
    ctx.fillPath()

    // Foreground ridge.
    let nearRidge = CGMutablePath()
    nearRidge.move(to: CGPoint(x: photoRect.minX, y: photoRect.minY))
    nearRidge.addLine(to: CGPoint(x: photoRect.minX, y: photoRect.minY + photoRect.height * 0.24))
    nearRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.24, y: photoRect.minY + photoRect.height * 0.38))
    nearRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.48, y: photoRect.minY + photoRect.height * 0.22))
    nearRidge.addLine(to: CGPoint(x: photoRect.minX + photoRect.width * 0.74, y: photoRect.minY + photoRect.height * 0.41))
    nearRidge.addLine(to: CGPoint(x: photoRect.maxX, y: photoRect.minY + photoRect.height * 0.28))
    nearRidge.addLine(to: CGPoint(x: photoRect.maxX, y: photoRect.minY))
    nearRidge.closeSubpath()
    ctx.addPath(nearRidge)
    ctx.setFillColor(hex(0x0B4635, alpha: 0.86))
    ctx.fillPath()
    ctx.restoreGState()

    // Subtle frosted inner frame stroke & outer specular border.
    ctx.addPath(photoPath)
    ctx.setStrokeColor(rgba(1, 1, 1, 0.35))
    ctx.setLineWidth(2.0)
    ctx.strokePath()

    ctx.addPath(cardPath)
    ctx.setStrokeColor(rgba(1, 1, 1, 0.58))
    ctx.setLineWidth(3.5)
    ctx.strokePath()

    ctx.restoreGState()
}

// Left tilted card (-13 deg) and right tilted card (+11 deg) inside the tile clip.
ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
drawFrostedPhotoCard(
    center: CGPoint(x: 398, y: 552),
    width: 344,
    rotationDegrees: 13.0,
    fillAlpha: 0.84,
    warmHorizon: false
)
drawFrostedPhotoCard(
    center: CGPoint(x: 618, y: 528),
    width: 356,
    rotationDegrees: -11.0,
    fillAlpha: 0.90,
    warmHorizon: true
)
ctx.restoreGState()

// MARK: - Embossed Mint-Leaf Map Pin (in front)

func drawMintLeafPin() {
    // Centered slightly forward/below-center over the card fan:
    // Classic map-pin silhouette with a sculpted mint-leaf upper crown and crisp bottom pin point.
    let tip = CGPoint(x: 512, y: 204)
    let apex = CGPoint(x: 512, y: 632)

    let pinPath = CGMutablePath()
    pinPath.move(to: tip)
    // Right lower map-pin taper curving smoothly out into the broad rounded pin/leaf shoulder.
    pinPath.addCurve(
        to: CGPoint(x: 668, y: 454),
        control1: CGPoint(x: 562, y: 274),
        control2: CGPoint(x: 668, y: 356)
    )
    // Right upper mint-leaf arch converging gently at the leaf tip.
    pinPath.addCurve(
        to: apex,
        control1: CGPoint(x: 668, y: 552),
        control2: CGPoint(x: 586, y: 612)
    )
    // Left upper mint-leaf arch curving down to the broad shoulder.
    pinPath.addCurve(
        to: CGPoint(x: 356, y: 454),
        control1: CGPoint(x: 438, y: 612),
        control2: CGPoint(x: 356, y: 552)
    )
    // Left lower map-pin taper returning to the pin point.
    pinPath.addCurve(
        to: tip,
        control1: CGPoint(x: 356, y: 356),
        control2: CGPoint(x: 462, y: 274)
    )
    pinPath.closeSubpath()

    // Soft contact ground shadow directly beneath the pin tip.
    ctx.saveGState()
    let groundShadow = CGGradient(
        colorsSpace: rgb,
        colors: [rgba(0.02, 0.14, 0.10, 0.36), rgba(0.02, 0.14, 0.10, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        groundShadow,
        startCenter: CGPoint(x: 512, y: 198),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 198),
        endRadius: 72,
        options: []
    )
    ctx.restoreGState()

    // Pin drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: rgba(0.02, 0.18, 0.13, 0.44))
    ctx.addPath(pinPath)
    ctx.setFillColor(hex(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    // Crisp white / ice-mint frosted body gradient.
    ctx.saveGState()
    ctx.addPath(pinPath)
    ctx.clip()
    let pinBodyGrad = CGGradient(
        colorsSpace: rgb,
        colors: [hex(0xFFFFFF), hex(0xF2FEF9), hex(0xD3F6E8)] as CFArray,
        locations: [0.0, 0.56, 1.0]
    )!
    ctx.drawLinearGradient(
        pinBodyGrad,
        start: CGPoint(x: 472, y: 632),
        end: CGPoint(x: 552, y: 204),
        options: []
    )

    // Subtle specular highlight crescent along top-left crown.
    let highlightGrad = CGGradient(
        colorsSpace: rgb,
        colors: [rgba(1, 1, 1, 0.78), rgba(1, 1, 1, 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        highlightGrad,
        startCenter: CGPoint(x: 452, y: 538),
        startRadius: 0,
        endCenter: CGPoint(x: 452, y: 538),
        endRadius: 195,
        options: []
    )
    ctx.restoreGState()

    // Crisp outer rim stroke.
    ctx.saveGState()
    ctx.addPath(pinPath)
    ctx.setStrokeColor(rgba(1, 1, 1, 0.94))
    ctx.setLineWidth(4.0)
    ctx.strokePath()
    ctx.restoreGState()

    // Sculpted inner mint-leaf silhouette embossed inside the upper pin crown.
    let leafBottom = CGPoint(x: 512, y: 318)
    let leafTop = CGPoint(x: 512, y: 566)
    let innerLeaf = CGMutablePath()
    innerLeaf.move(to: leafBottom)
    innerLeaf.addCurve(
        to: leafTop,
        control1: CGPoint(x: 616, y: 368),
        control2: CGPoint(x: 604, y: 500)
    )
    innerLeaf.addCurve(
        to: leafBottom,
        control1: CGPoint(x: 420, y: 500),
        control2: CGPoint(x: 408, y: 368)
    )
    innerLeaf.closeSubpath()

    // Subtle recessed relief highlight below inner leaf.
    ctx.saveGState()
    ctx.translateBy(x: 0, y: -3.0)
    ctx.addPath(innerLeaf)
    ctx.setFillColor(rgba(1, 1, 1, 0.9))
    ctx.fillPath()
    ctx.restoreGState()

    // Mint gradient fill for the embossed leaf emblem.
    ctx.saveGState()
    ctx.addPath(innerLeaf)
    ctx.clip()
    let leafGrad = CGGradient(
        colorsSpace: rgb,
        colors: [hex(0x36CC95), hex(0x168E64), hex(0x0D6949)] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        leafGrad,
        start: CGPoint(x: 480, y: 566),
        end: CGPoint(x: 540, y: 318),
        options: []
    )
    ctx.restoreGState()

    // Crisp translucent white central midrib & paired leaf veins inside the mint leaf.
    func drawLeafVein(_ path: CGPath, width: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(rgba(0.95, 1.0, 0.98, 0.90))
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    let midrib = CGMutablePath()
    midrib.move(to: CGPoint(x: 512, y: 310))
    midrib.addLine(to: CGPoint(x: 512, y: 522))
    drawLeafVein(midrib, width: 7.5)

    let leftVein1 = CGMutablePath()
    leftVein1.move(to: CGPoint(x: 512, y: 388))
    leftVein1.addQuadCurve(to: CGPoint(x: 454, y: 428), control: CGPoint(x: 482, y: 400))
    drawLeafVein(leftVein1, width: 5.5)

    let rightVein1 = CGMutablePath()
    rightVein1.move(to: CGPoint(x: 512, y: 416))
    rightVein1.addQuadCurve(to: CGPoint(x: 568, y: 454), control: CGPoint(x: 542, y: 428))
    drawLeafVein(rightVein1, width: 5.5)

    let leftVein2 = CGMutablePath()
    leftVein2.move(to: CGPoint(x: 512, y: 454))
    leftVein2.addQuadCurve(to: CGPoint(x: 468, y: 486), control: CGPoint(x: 488, y: 464))
    drawLeafVein(leftVein2, width: 4.5)
}

drawMintLeafPin()

guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(
          URL(fileURLWithPath: outPath) as CFURL,
          "public.png" as CFString,
          1,
          nil
      ) else {
    fputs("Failed to encode PNG output\n", stderr)
    exit(1)
}
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else {
    fputs("Failed to finalize PNG output\n", stderr)
    exit(1)
}
EOF

swiftc -O "${TMP}/render.swift" -o "${TMP}/render"

render() {
    local pixels="$1"
    local name="$2"
    "${TMP}/render" "${ICONSET}/${name}" "${pixels}"
}

render 16   icon_16x16.png
render 32   icon_16x16@2x.png
render 32   icon_32x32.png
render 64   icon_32x32@2x.png
render 128  icon_128x128.png
render 256  icon_128x128@2x.png
render 256  icon_256x256.png
render 512  icon_256x256@2x.png
render 512  icon_512x512.png
render 1024 icon_512x512@2x.png

mkdir -p "${OUT:h}"
iconutil -c icns "${ICONSET}" -o "${OUT}"
echo "Wrote ${OUT}"
