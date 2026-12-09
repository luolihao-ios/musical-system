import Foundation
import ImageIO
import SwiftUI
import UIKit

struct ArtworkRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    var color: Color { Color(red: red, green: green, blue: blue) }

    private var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return linear(red) * 0.2126 + linear(green) * 0.7152 + linear(blue) * 0.0722
    }

    func contrast(with other: Self) -> Double {
        (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
    }

    func mixed(with other: Self, amount: Double) -> Self {
        .init(
            red: red * (1 - amount) + other.red * amount,
            green: green * (1 - amount) + other.green * amount,
            blue: blue * (1 - amount) + other.blue * amount
        )
    }

    static let white = Self(red: 1, green: 1, blue: 1)
    static let black = Self(red: 0, green: 0, blue: 0)
}

/// 透明彩色黑胶唱片配色，由当前专辑封面主色动态推导。
struct VinylColorPalette: Equatable, Sendable {
    let core: ArtworkRGB
    let mid: ArtworkRGB
    let outer: ArtworkRGB
    let rim: ArtworkRGB
    let glow: ArtworkRGB
    let grooveDark: ArtworkRGB
    let tonearmPearl: ArtworkRGB
    let tonearmStub: ArtworkRGB
    let backdropTop: ArtworkRGB
    let backdropBottom: ArtworkRGB

    static func from(dominant: ArtworkRGB) -> Self {
        let maximum = max(dominant.red, dominant.green, dominant.blue)
        let minimum = min(dominant.red, dominant.green, dominant.blue)
        let vivid: ArtworkRGB
        if maximum - minimum < 0.03 {
            vivid = ArtworkRGB(red: 0.62, green: 0.68, blue: 0.77)
        } else {
            let scale = 0.93 / max(maximum, 0.001)
            vivid = ArtworkRGB(
                red: min(1, dominant.red * scale),
                green: min(1, dominant.green * scale),
                blue: min(1, dominant.blue * scale)
            )
        }
        return Self(
            core: vivid.mixed(with: .white, amount: 0.08),
            mid: vivid.mixed(with: .white, amount: 0.34),
            outer: vivid.mixed(with: .white, amount: 0.70),
            rim: vivid.mixed(with: .white, amount: 0.88),
            glow: vivid.mixed(with: .white, amount: 0.24),
            grooveDark: vivid.mixed(with: .black, amount: 0.28),
            tonearmPearl: vivid.mixed(with: .white, amount: 0.85),
            tonearmStub: vivid.mixed(with: .white, amount: 0.42),
            backdropTop: vivid.mixed(with: .white, amount: 0.93),
            backdropBottom: vivid.mixed(with: .white, amount: 0.97)
        )
    }
}

/// 从真实封面小缩略图取色；本地封面与网络缓存封面采用同一条取色路径。
struct NowPlayingArtworkTheme: Equatable, Sendable {
    let top: ArtworkRGB
    let bottom: ArtworkRGB
    let foreground: ArtworkRGB
    let dominant: ArtworkRGB

    var vinylPalette: VinylColorPalette {
        VinylColorPalette.from(dominant: dominant)
    }

    static let fallback = from(pixels: [.init(red: 0.3, green: 0.45, blue: 0.8)])

    static func from(pixels: [ArtworkRGB]) -> Self {
        guard !pixels.isEmpty else { return fallback }
        // 程序生成封面的黑胶唱片占较大面积；取其彩色背景而不是黑色圆盘。
        let chromaticPixels = pixels.filter {
            max($0.red, $0.green, $0.blue) - min($0.red, $0.green, $0.blue) > 0.025
        }
        let candidates = chromaticPixels.count * 10 >= pixels.count ? chromaticPixels : pixels
        // 量化颜色而非整体求平均，避免互补色被混成灰色。
        var bins: [Int: (sum: ArtworkRGB, count: Int)] = [:]
        for pixel in candidates {
            let key = Int(pixel.red * 7) * 64 + Int(pixel.green * 7) * 8 + Int(pixel.blue * 7)
            let previous = bins[key] ?? (.black, 0)
            bins[key] = (
                ArtworkRGB(red: previous.sum.red + pixel.red,
                           green: previous.sum.green + pixel.green,
                           blue: previous.sum.blue + pixel.blue),
                previous.count + 1
            )
        }
        // 相同频次按量化值排序，保证同一张封面的结果稳定。
        guard let winner = bins.max(by: {
            $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count < $1.value.count
        })?.value else { return fallback }
        let count = Double(winner.count)
        let dominant = ArtworkRGB(red: winner.sum.red / count, green: winner.sum.green / count, blue: winner.sum.blue / count)
        let maximum = max(dominant.red, dominant.green, dominant.blue)
        let minimum = min(dominant.red, dominant.green, dominant.blue)
        var top: ArtworkRGB
        if maximum - minimum < 0.025 {
            // 黑白封面保留中性倾向，以柔和蓝灰避免纯黑背景。
            top = .init(red: 0.58, green: 0.64, blue: 0.72)
        } else {
            // 保持主色相，将过暗封面抬至可见色域而不是渐变到黑色。
            let scale = 0.76 / max(maximum, 0.001)
            top = ArtworkRGB(red: dominant.red * scale, green: dominant.green * scale, blue: dominant.blue * scale)
                .mixed(with: .white, amount: 0.08)
        }
        var bottom = top.mixed(with: .white, amount: 0.12)
        let whiteContrast = min(ArtworkRGB.white.contrast(with: top), ArtworkRGB.white.contrast(with: bottom))
        let blackContrast = min(ArtworkRGB.black.contrast(with: top), ArtworkRGB.black.contrast(with: bottom))
        let foreground: ArtworkRGB = whiteContrast > blackContrast ? .white : .black
        if max(whiteContrast, blackContrast) < 4.5 {
            // 少数中间亮度落在两种文字颜色的临界区，统一提亮两端。
            while ArtworkRGB.black.contrast(with: top) < 4.5 || ArtworkRGB.black.contrast(with: bottom) < 4.5 {
                top = top.mixed(with: .white, amount: 0.1)
                bottom = bottom.mixed(with: .white, amount: 0.1)
            }
            return Self(top: top, bottom: bottom, foreground: .black, dominant: dominant)
        }
        return Self(top: top, bottom: bottom, foreground: foreground, dominant: dominant)
    }

    /// 从任意 CGImage 缩小到 48px 采样主色。
    static func from(cgImage: CGImage) -> Self {
        let maxDimension = max(cgImage.width, cgImage.height)
        let scale = maxDimension > 48 ? 48.0 / Double(maxDimension) : 1.0
        let width = max(1, Int((Double(cgImage.width) * scale).rounded()))
        let height = max(1, Int((Double(cgImage.height) * scale).rounded()))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let didDraw = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else { return fallback }
        let pixels: [ArtworkRGB] = stride(from: 0, to: bytes.count, by: 4).compactMap { index in
            let alpha = Double(bytes[index + 3]) / 255
            guard alpha > 0.5 else { return nil }
            return ArtworkRGB(
                red: min(1, Double(bytes[index]) / 255 / alpha),
                green: min(1, Double(bytes[index + 1]) / 255 / alpha),
                blue: min(1, Double(bytes[index + 2]) / 255 / alpha)
            )
        }
        return from(pixels: pixels)
    }

    /// 同步解码本地图片，只允许由后台任务调用；最多解码 48 像素缩略图。
    static func load(atPath path: String?) -> Self {
        guard let path,
              let source = CGImageSourceCreateWithURL(
                URL(fileURLWithPath: path) as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary
              ),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 48
              ] as CFDictionary) else { return fallback }
        return from(cgImage: image)
    }

    /// 异步加载本地或远程封面并提取主色（在线歌曲复用 RemoteImageCache，不重复下载）。
    static func loadAsync(atPath path: String?) async -> Self {
        guard let path, !path.isEmpty else { return fallback }
        if (path.hasPrefix("https://") || path.hasPrefix("http://")),
           let url = URL(string: path) {
            let image: UIImage?
            if let cached = RemoteImageCache.shared.cachedImage(for: url) {
                image = cached
            } else {
                image = await RemoteImageCache.shared.load(url: url, maxPixelSize: 600)
            }
            guard !Task.isCancelled, let cgImage = image?.cgImage else { return fallback }
            let task = Task.detached(priority: .utility) {
                guard !Task.isCancelled else { return NowPlayingArtworkTheme.fallback }
                return NowPlayingArtworkTheme.from(cgImage: cgImage)
            }
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
        }
        let task = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return NowPlayingArtworkTheme.fallback }
            return NowPlayingArtworkTheme.load(atPath: path)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
