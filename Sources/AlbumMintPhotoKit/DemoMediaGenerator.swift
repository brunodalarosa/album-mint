import AlbumMintCore
import AppKit
import AVFoundation
import CoreVideo
import Foundation

public enum DemoMediaGenerator {
    public enum SceneTheme: String, Sendable {
        case oldPort
        case mountRoyal
        case mileEnd
        case kyoto
        case studio
    }

    private struct Palette {
        let top: NSColor
        let mid: NSColor
        let bottom: NSColor
        let accent: NSColor
        let highlight: NSColor
    }

    private actor VideoCache {
        private var inFlight: [String: Task<URL?, Never>] = [:]

        func videoURL(
            cacheKey: String,
            theme: SceneTheme,
            seed: Int,
            pixelWidth: Int,
            pixelHeight: Int,
            durationSeconds: TimeInterval,
            isNight: Bool
        ) async -> URL? {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("AlbumMintDemoVideos", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let finalURL = directory.appendingPathComponent("\(cacheKey).mp4")
            if FileManager.default.fileExists(atPath: finalURL.path) {
                return finalURL
            }

            if let existingTask = inFlight[cacheKey] {
                return await existingTask.value
            }

            let task = Task<URL?, Never> {
                await DemoMediaGenerator.renderMP4(
                    to: finalURL,
                    theme: theme,
                    seed: seed,
                    pixelWidth: pixelWidth,
                    pixelHeight: pixelHeight,
                    durationSeconds: durationSeconds,
                    isNight: isNight
                )
            }
            inFlight[cacheKey] = task
            let result = await task.value
            inFlight[cacheKey] = nil
            return result
        }
    }

    private static let videoCache = VideoCache()

    public static func renderImage(
        item: PhotoItem,
        theme: SceneTheme,
        targetSize: CGSize
    ) -> NSImage {
        let seed = stableSeed(for: item.id)
        let width = max(Int(targetSize.width.rounded()), 120)
        let height = max(Int(targetSize.height.rounded()), 120)
        let isNight = isOvernightDate(item.creationDate)

        guard let context = makeBitmapContext(width: width, height: height) else {
            return NSImage(size: NSSize(width: width, height: height))
        }

        drawScene(
            in: context,
            width: width,
            height: height,
            theme: theme,
            seed: seed,
            isNight: isNight,
            isScreenshot: item.isScreenshot,
            isVideo: item.mediaKind == .video,
            phase: 0.0
        )

        guard let cgImage = context.makeImage() else {
            return NSImage(size: NSSize(width: width, height: height))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
    }

    public static func loadVideoPlayerItem(
        item: PhotoItem,
        theme: SceneTheme
    ) async -> AVPlayerItem? {
        let seed = stableSeed(for: item.id)
        let isNight = isOvernightDate(item.creationDate)
        let clampedDuration = min(max(item.durationSeconds, 3.0), 18.0)
        let isPortrait = item.pixelHeight > item.pixelWidth
        let width = isPortrait ? 360 : 640
        let height = isPortrait ? 640 : 360
        let durationTag = Int(clampedDuration.rounded())
        let cacheKey = "demo_\(theme.rawValue)_\(seed % 997)_\(width)x\(height)_\(durationTag)s_\(isNight ? "night" : "day")"

        guard let url = await videoCache.videoURL(
            cacheKey: cacheKey,
            theme: theme,
            seed: seed,
            pixelWidth: width,
            pixelHeight: height,
            durationSeconds: clampedDuration,
            isNight: isNight
        ) else {
            return nil
        }

        return AVPlayerItem(url: url)
    }

    private static func renderMP4(
        to finalURL: URL,
        theme: SceneTheme,
        seed: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        durationSeconds: TimeInterval,
        isNight: Bool
    ) async -> URL? {
        if FileManager.default.fileExists(atPath: finalURL.path) {
            return finalURL
        }

        let tempURL = finalURL.deletingLastPathComponent()
            .appendingPathComponent("tmp-\(UUID().uuidString).mp4")

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let success = encodeMP4Synchronously(
                    to: tempURL,
                    theme: theme,
                    seed: seed,
                    width: pixelWidth,
                    height: pixelHeight,
                    durationSeconds: durationSeconds,
                    isNight: isNight
                )

                guard success else {
                    try? FileManager.default.removeItem(at: tempURL)
                    continuation.resume(returning: nil)
                    return
                }

                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try? FileManager.default.removeItem(at: tempURL)
                    continuation.resume(returning: finalURL)
                    return
                }

                do {
                    try FileManager.default.moveItem(at: tempURL, to: finalURL)
                    continuation.resume(returning: finalURL)
                } catch {
                    try? FileManager.default.removeItem(at: tempURL)
                    if FileManager.default.fileExists(atPath: finalURL.path) {
                        continuation.resume(returning: finalURL)
                    } else {
                        continuation.resume(returning: nil)
                    }
                }
            }
        }
    }

    private static func encodeMP4Synchronously(
        to url: URL,
        theme: SceneTheme,
        seed: Int,
        width: Int,
        height: Int,
        durationSeconds: TimeInterval,
        isNight: Bool
    ) -> Bool {
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            return false
        }

        let outputSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings)
        input.expectsMediaDataInRealTime = false

        let bufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttributes
        )

        guard writer.canAdd(input) else { return false }
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 12
        let frameCount = max(Int((durationSeconds * Double(fps)).rounded()), 12)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        for frameIndex in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed || writer.status == .cancelled {
                    return false
                }
                Thread.sleep(forTimeInterval: 0.002)
            }

            var pixelBuffer: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool {
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
            } else {
                CVPixelBufferCreate(
                    nil,
                    width,
                    height,
                    kCVPixelFormatType_32BGRA,
                    bufferAttributes as CFDictionary,
                    &pixelBuffer
                )
            }

            guard let buffer = pixelBuffer else {
                return false
            }

            CVPixelBufferLockBaseAddress(buffer, [])
            if let baseAddress = CVPixelBufferGetBaseAddress(buffer),
               let context = CGContext(
                   data: baseAddress,
                   width: width,
                   height: height,
                   bitsPerComponent: 8,
                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                   space: colorSpace,
                   bitmapInfo: bitmapInfo
               ) {
                let phase = Double(frameIndex) / Double(max(frameCount - 1, 1))
                drawScene(
                    in: context,
                    width: width,
                    height: height,
                    theme: theme,
                    seed: seed,
                    isNight: isNight,
                    isScreenshot: false,
                    isVideo: true,
                    phase: phase
                )
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])

            let presentationTime = CMTime(value: CMTimeValue(frameIndex), timescale: fps)
            if !adaptor.append(buffer, withPresentationTime: presentationTime) {
                return false
            }
        }

        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting {
            semaphore.signal()
        }
        semaphore.wait()
        return writer.status == .completed
    }

    private static func makeBitmapContext(width: Int, height: Int) -> CGContext? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )
    }

    private static func drawScene(
        in context: CGContext,
        width: Int,
        height: Int,
        theme: SceneTheme,
        seed: Int,
        isNight: Bool,
        isScreenshot: Bool,
        isVideo: Bool,
        phase: Double
    ) {
        let w = CGFloat(width)
        let h = CGFloat(height)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let palette = paletteFor(theme: theme, isNight: isNight, seed: seed)

        // Sky / background vertical gradient
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let colors = [palette.bottom.cgColor, palette.mid.cgColor, palette.top.cgColor] as CFArray
        let locations: [CGFloat] = [0.0, 0.52, 1.0]
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: w * 0.5, y: 0),
                end: CGPoint(x: w * 0.5, y: h),
                options: []
            )
        } else {
            context.setFillColor(palette.mid.cgColor)
            context.fill(rect)
        }

        // Sun / Moon orb with subtle drift during video phase
        let orbDrift = CGFloat(sin(phase * .pi * 2.0)) * w * 0.04
        let orbX = w * CGFloat(0.24 + Double(seed % 5) * 0.12) + orbDrift
        let orbY = h * CGFloat(isNight ? 0.76 : 0.72)
        let orbRadius = min(w, h) * (isNight ? 0.08 : 0.12)
        context.saveGState()
        context.setFillColor(palette.highlight.withAlphaComponent(isNight ? 0.90 : 0.85).cgColor)
        context.fillEllipse(in: CGRect(
            x: orbX - orbRadius,
            y: orbY - orbRadius,
            width: orbRadius * 2,
            height: orbRadius * 2
        ))
        context.restoreGState()

        if isScreenshot {
            drawScreenshotOverlay(in: context, width: w, height: h, palette: palette, seed: seed)
            return
        }

        // Horizon silhouette shapes by theme
        switch theme {
        case .oldPort:
            drawWaterfront(in: context, width: w, height: h, palette: palette, phase: phase)
        case .mountRoyal:
            drawMountainSkyline(in: context, width: w, height: h, palette: palette, seed: seed)
        case .mileEnd:
            drawRowhouses(in: context, width: w, height: h, palette: palette, seed: seed)
        case .kyoto:
            drawKyotoGate(in: context, width: w, height: h, palette: palette, isNight: isNight)
        case .studio:
            drawAbstractRibbons(in: context, width: w, height: h, palette: palette, phase: phase)
        }

        if isNight {
            drawStars(in: context, width: w, height: h, seed: seed, phase: phase)
        }

        if isVideo {
            // Subtle timecode / motion shimmer along bottom water/foreground
            let barWidth = w * CGFloat(0.18 + 0.64 * phase)
            context.setFillColor(palette.highlight.withAlphaComponent(0.22).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: barWidth, height: max(2, h * 0.012)))
        }
    }

    private static func drawWaterfront(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        phase: Double
    ) {
        // Distant bank
        let bankPath = CGMutablePath()
        bankPath.move(to: CGPoint(x: 0, y: height * 0.34))
        bankPath.addLine(to: CGPoint(x: width * 0.25, y: height * 0.41))
        bankPath.addLine(to: CGPoint(x: width * 0.62, y: height * 0.38))
        bankPath.addLine(to: CGPoint(x: width, y: height * 0.44))
        bankPath.addLine(to: CGPoint(x: width, y: 0))
        bankPath.addLine(to: CGPoint(x: 0, y: 0))
        bankPath.closeSubpath()
        context.setFillColor(palette.bottom.blended(withFraction: 0.45, of: .black)?.cgColor ?? palette.bottom.cgColor)
        context.addPath(bankPath)
        context.fillPath()

        // St. Lawrence river ripples
        context.setFillColor(palette.accent.withAlphaComponent(0.32).cgColor)
        for idx in 0..<5 {
            let y = height * CGFloat(0.06 + Double(idx) * 0.05)
            let offset = CGFloat(sin(phase * .pi * 2.0 + Double(idx))) * width * 0.05
            context.fill(CGRect(
                x: width * 0.14 + offset,
                y: y,
                width: width * 0.56,
                height: max(2, height * 0.014)
            ))
        }
    }

    private static func drawMountainSkyline(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        seed: Int
    ) {
        let shift = CGFloat(seed % 3) * width * 0.04
        let ridge = CGMutablePath()
        ridge.move(to: CGPoint(x: 0, y: 0))
        ridge.addLine(to: CGPoint(x: 0, y: height * 0.28))
        ridge.addLine(to: CGPoint(x: width * 0.32 + shift, y: height * 0.56))
        ridge.addLine(to: CGPoint(x: width * 0.58, y: height * 0.40))
        ridge.addLine(to: CGPoint(x: width * 0.82, y: height * 0.50))
        ridge.addLine(to: CGPoint(x: width, y: height * 0.34))
        ridge.addLine(to: CGPoint(x: width, y: 0))
        ridge.closeSubpath()
        context.setFillColor(palette.bottom.blended(withFraction: 0.38, of: .black)?.cgColor ?? palette.bottom.cgColor)
        context.addPath(ridge)
        context.fillPath()

        // Foreground canopy arc
        context.setFillColor(palette.accent.withAlphaComponent(0.45).cgColor)
        context.fillEllipse(in: CGRect(x: -width * 0.1, y: -height * 0.18, width: width * 0.72, height: height * 0.44))
        context.fillEllipse(in: CGRect(x: width * 0.45, y: -height * 0.20, width: width * 0.7, height: height * 0.42))
    }

    private static func drawRowhouses(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        seed: Int
    ) {
        let count = 5
        let blockW = width / CGFloat(count)
        for i in 0..<count {
            let hFrac = CGFloat(0.28 + Double((seed % 5 + i * 7) % 5) * 0.06)
            let buildingRect = CGRect(x: CGFloat(i) * blockW, y: 0, width: blockW + 1, height: height * hFrac)
            let shade = CGFloat(0.25 + Double(i % 3) * 0.12)
            let color = palette.bottom.blended(withFraction: shade, of: .black) ?? palette.bottom
            context.setFillColor(color.cgColor)
            context.fill(buildingRect)

            // Warm café windows
            context.setFillColor(palette.highlight.withAlphaComponent(0.65).cgColor)
            let winW = blockW * 0.24
            let winH = height * 0.045
            context.fill(CGRect(x: CGFloat(i) * blockW + blockW * 0.22, y: height * (hFrac - 0.11), width: winW, height: winH))
            context.fill(CGRect(x: CGFloat(i) * blockW + blockW * 0.56, y: height * (hFrac - 0.11), width: winW, height: winH))
        }
    }

    private static func drawKyotoGate(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        isNight: Bool
    ) {
        // Distant hills
        context.setFillColor((palette.bottom.blended(withFraction: 0.45, of: .black) ?? palette.bottom).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height * 0.26))

        // Stylized torii silhouette
        let gateColor = isNight ? palette.accent.withAlphaComponent(0.88) : NSColor(srgbRed: 0.78, green: 0.22, blue: 0.18, alpha: 0.90)
        context.setFillColor(gateColor.cgColor)
        let pillarW = max(width * 0.045, 4)
        let gateH = height * 0.44
        let leftX = width * 0.34
        let rightX = width * 0.66 - pillarW
        context.fill(CGRect(x: leftX, y: height * 0.12, width: pillarW, height: gateH))
        context.fill(CGRect(x: rightX, y: height * 0.12, width: pillarW, height: gateH))
        context.fill(CGRect(x: width * 0.26, y: height * 0.52, width: width * 0.48, height: max(height * 0.04, 4)))
        context.fill(CGRect(x: width * 0.30, y: height * 0.43, width: width * 0.40, height: max(height * 0.025, 3)))
    }

    private static func drawAbstractRibbons(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        phase: Double
    ) {
        let waveOffset = CGFloat(sin(phase * .pi * 2.0)) * height * 0.04
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: height * 0.28 + waveOffset))
        path.addCurve(
            to: CGPoint(x: width, y: height * 0.42 - waveOffset),
            control1: CGPoint(x: width * 0.35, y: height * 0.52),
            control2: CGPoint(x: width * 0.65, y: height * 0.16)
        )
        path.addLine(to: CGPoint(x: width, y: 0))
        path.addLine(to: CGPoint(x: 0, y: 0))
        path.closeSubpath()
        context.setFillColor(palette.accent.withAlphaComponent(0.35).cgColor)
        context.addPath(path)
        context.fillPath()
    }

    private static func drawScreenshotOverlay(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        palette: Palette,
        seed: Int
    ) {
        let cardInsetX = width * 0.12
        let cardInsetY = height * 0.14
        let cardRect = CGRect(
            x: cardInsetX,
            y: cardInsetY,
            width: width - cardInsetX * 2,
            height: height - cardInsetY * 2
        )
        let path = CGPath(roundedRect: cardRect, cornerWidth: width * 0.05, cornerHeight: width * 0.05, transform: nil)
        context.setFillColor(NSColor.white.withAlphaComponent(0.88).cgColor)
        context.addPath(path)
        context.fillPath()

        context.setFillColor(palette.accent.withAlphaComponent(0.85).cgColor)
        context.fill(CGRect(
            x: cardRect.minX + cardRect.width * 0.10,
            y: cardRect.maxY - cardRect.height * 0.24,
            width: cardRect.width * 0.52,
            height: max(4, cardRect.height * 0.08)
        ))

        context.setFillColor(NSColor.black.withAlphaComponent(0.18).cgColor)
        for row in 0..<4 {
            let lineWidth = cardRect.width * CGFloat(0.75 - Double((seed % 3 + row) % 3) * 0.14)
            let y = cardRect.maxY - cardRect.height * CGFloat(0.40 + Double(row) * 0.12)
            context.fill(CGRect(
                x: cardRect.minX + cardRect.width * 0.10,
                y: y,
                width: lineWidth,
                height: max(3, cardRect.height * 0.045)
            ))
        }
    }

    private static func drawStars(
        in context: CGContext,
        width: CGFloat,
        height: CGFloat,
        seed: Int,
        phase: Double
    ) {
        context.setFillColor(NSColor.white.withAlphaComponent(0.75).cgColor)
        for i in 0..<14 {
            let sx = width * CGFloat((((seed % 90) * 31 + i * 73) % 90 + 5)) / 100.0
            let sy = height * CGFloat((((seed % 35) * 17 + i * 41) % 35 + 60)) / 100.0
            let radius = max(1.0, min(width, height) * (0.004 + 0.002 * CGFloat(sin(phase * .pi * 2 + Double(i)))))
            context.fillEllipse(in: CGRect(x: sx, y: sy, width: radius * 2, height: radius * 2))
        }
    }

    private static func paletteFor(theme: SceneTheme, isNight: Bool, seed: Int) -> Palette {
        if isNight {
            switch theme {
            case .kyoto:
                return Palette(
                    top: NSColor(srgbRed: 0.06, green: 0.08, blue: 0.18, alpha: 1),
                    mid: NSColor(srgbRed: 0.14, green: 0.14, blue: 0.30, alpha: 1),
                    bottom: NSColor(srgbRed: 0.24, green: 0.16, blue: 0.26, alpha: 1),
                    accent: NSColor(srgbRed: 0.95, green: 0.45, blue: 0.32, alpha: 1),
                    highlight: NSColor(srgbRed: 0.98, green: 0.85, blue: 0.58, alpha: 1)
                )
            default:
                return Palette(
                    top: NSColor(srgbRed: 0.05, green: 0.12, blue: 0.16, alpha: 1),
                    mid: NSColor(srgbRed: 0.08, green: 0.24, blue: 0.27, alpha: 1),
                    bottom: NSColor(srgbRed: 0.12, green: 0.34, blue: 0.31, alpha: 1),
                    accent: NSColor(srgbRed: 0.38, green: 0.90, blue: 0.70, alpha: 1),
                    highlight: NSColor(srgbRed: 0.86, green: 0.96, blue: 0.92, alpha: 1)
                )
            }
        }

        let shift = CGFloat(seed % 3) * 0.04
        switch theme {
        case .oldPort:
            return Palette(
                top: NSColor(srgbRed: 0.16, green: 0.50 + shift, blue: 0.64, alpha: 1),
                mid: NSColor(srgbRed: 0.40, green: 0.75, blue: 0.72, alpha: 1),
                bottom: NSColor(srgbRed: 0.10, green: 0.34, blue: 0.29, alpha: 1),
                accent: NSColor(srgbRed: 0.39, green: 0.91, blue: 0.70, alpha: 1),
                highlight: NSColor(srgbRed: 0.99, green: 0.92, blue: 0.74, alpha: 1)
            )
        case .mountRoyal:
            return Palette(
                top: NSColor(srgbRed: 0.18, green: 0.44, blue: 0.58, alpha: 1),
                mid: NSColor(srgbRed: 0.44, green: 0.72 + shift, blue: 0.60, alpha: 1),
                bottom: NSColor(srgbRed: 0.12, green: 0.31, blue: 0.24, alpha: 1),
                accent: NSColor(srgbRed: 0.46, green: 0.86, blue: 0.64, alpha: 1),
                highlight: NSColor(srgbRed: 0.98, green: 0.88, blue: 0.68, alpha: 1)
            )
        case .mileEnd:
            return Palette(
                top: NSColor(srgbRed: 0.26, green: 0.46, blue: 0.60, alpha: 1),
                mid: NSColor(srgbRed: 0.74, green: 0.68, blue: 0.56 + shift, alpha: 1),
                bottom: NSColor(srgbRed: 0.28, green: 0.24, blue: 0.26, alpha: 1),
                accent: NSColor(srgbRed: 0.28, green: 0.78, blue: 0.62, alpha: 1),
                highlight: NSColor(srgbRed: 1.0, green: 0.92, blue: 0.74, alpha: 1)
            )
        case .kyoto:
            return Palette(
                top: NSColor(srgbRed: 0.24, green: 0.48, blue: 0.66, alpha: 1),
                mid: NSColor(srgbRed: 0.84, green: 0.66, blue: 0.64, alpha: 1),
                bottom: NSColor(srgbRed: 0.24, green: 0.26, blue: 0.28, alpha: 1),
                accent: NSColor(srgbRed: 0.85, green: 0.35, blue: 0.28, alpha: 1),
                highlight: NSColor(srgbRed: 0.99, green: 0.93, blue: 0.84, alpha: 1)
            )
        case .studio:
            return Palette(
                top: NSColor(srgbRed: 0.14, green: 0.36, blue: 0.34, alpha: 1),
                mid: NSColor(srgbRed: 0.26, green: 0.58, blue: 0.50, alpha: 1),
                bottom: NSColor(srgbRed: 0.10, green: 0.24, blue: 0.22, alpha: 1),
                accent: NSColor(srgbRed: 0.42, green: 0.90, blue: 0.71, alpha: 1),
                highlight: NSColor(srgbRed: 0.94, green: 0.98, blue: 0.96, alpha: 1)
            )
        }
    }

    private static func stableSeed(for text: String) -> Int {
        var hash = 5381
        for byte in text.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        return Int(clamping: hash.magnitude)
    }

    private static func isOvernightDate(_ date: Date?) -> Bool {
        guard let date else { return false }
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= 20 || hour < 5
    }
}
