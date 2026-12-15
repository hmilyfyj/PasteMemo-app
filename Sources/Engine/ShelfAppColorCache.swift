import AppKit
import CoreGraphics
import SwiftUI

/// 轻量值类型 RGB 颜色（sRGB 0...1），可跨并发域安全传递并计算 WCAG 2.1 相对亮度。
struct ShelfRGBColor: Sendable, Equatable, Hashable {
    let r: Double
    let g: Double
    let b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = Self.clamp(r)
        self.g = Self.clamp(g)
        self.b = Self.clamp(b)
    }

    var color: Color {
        Color(red: r, green: g, blue: b)
    }

    /// WCAG 2.1 相对亮度（0 = 纯黑，1 = 纯白）
    var relativeLuminance: Double {
        0.2126 * Self.linearize(r) + 0.7152 * Self.linearize(g) + 0.0722 * Self.linearize(b)
    }

    /// 转换为 HSB 分量（0...1）
    var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC
        let brightness = maxC
        let saturation = maxC > 0 ? delta / maxC : 0
        var hue: Double = 0
        if delta > 0 {
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                hue = (b - r) / delta + 2
            } else {
                hue = (r - g) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, saturation, brightness)
    }

    static func fromHSB(hue: Double, saturation: Double, brightness: Double) -> ShelfRGBColor {
        let h = ((hue.truncatingRemainder(dividingBy: 1)) + 1).truncatingRemainder(dividingBy: 1) * 6
        let s = clamp(saturation)
        let v = clamp(brightness)
        let c = v * s
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let (r1, g1, b1): (Double, Double, Double) = switch Int(h) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return ShelfRGBColor(r: r1 + m, g: g1 + m, b: b1 + m)
    }

    static func hex(_ value: UInt32) -> ShelfRGBColor {
        ShelfRGBColor(
            r: Double((value >> 16) & 0xFF) / 255,
            g: Double((value >> 8) & 0xFF) / 255,
            b: Double(value & 0xFF) / 255
        )
    }

    /// WCAG 2.1 对比度（1...21）
    static func contrastRatio(between first: ShelfRGBColor, and second: ShelfRGBColor) -> Double {
        let l1 = first.relativeLuminance
        let l2 = second.relativeLuminance
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private static func linearize(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

/// 贴边条卡片顶部 Paste 风格彩色顶栏的预计算配色（渐变起止色 + 高对比度前景色）。
struct ShelfAppHeaderPalette: Sendable, Equatable {
    static let darkInk = ShelfRGBColor(r: 0.06, g: 0.07, b: 0.09)
    static let lightInk = ShelfRGBColor(r: 1, g: 1, b: 1)

    let start: ShelfRGBColor
    let end: ShelfRGBColor
    let usesDarkForeground: Bool

    var foregroundRGB: ShelfRGBColor {
        usesDarkForeground ? Self.darkInk : Self.lightInk
    }

    var gradientColors: [Color] {
        [start.color, end.color]
    }

    var foregroundColor: Color {
        foregroundRGB.color
    }

    var secondaryForegroundColor: Color {
        foregroundRGB.color.opacity(usesDarkForeground ? 0.74 : 0.84)
    }

    var badgeBackgroundColor: Color {
        usesDarkForeground ? Color.black.opacity(0.10) : Color.white.opacity(0.18)
    }

    /// 顶栏渐变两端与所选前景色的最差（最低）WCAG 对比度
    var minimumForegroundContrast: Double {
        min(
            ShelfRGBColor.contrastRatio(between: foregroundRGB, and: start),
            ShelfRGBColor.contrastRatio(between: foregroundRGB, and: end)
        )
    }

    /// 由采样主色调出协调的 Paste 风格顶栏渐变，并保证文字对比度满足 WCAG AA（≥ 4.5:1）。
    static func make(from base: ShelfRGBColor) -> ShelfAppHeaderPalette {
        let (h, s, v) = base.hsb
        var startHSB: (Double, Double, Double)
        var endHSB: (Double, Double, Double)

        if s < 0.14 {
            // 中性 / 黑白图标：深色落沉稳炭灰，浅色落柔和珍珠灰
            if v >= 0.72 {
                startHSB = (h, min(s, 0.06), 0.89)
                endHSB = (h, min(s, 0.08), 0.81)
            } else if v >= 0.45 {
                startHSB = (h, min(s, 0.08), 0.37)
                endHSB = (h, min(s, 0.10), 0.29)
            } else {
                let topV = min(max(v + 0.08, 0.22), 0.34)
                startHSB = (h, min(s, 0.08), topV)
                endHSB = (h, min(s, 0.10), max(topV - 0.07, 0.14))
            }
        } else {
            let tunedS = min(max(s * 0.82, 0.38), 0.78)
            if base.relativeLuminance >= 0.48 {
                // 亮黄、嫩绿等天生高明度品牌色保留明亮感，配合深色高对比度文字
                let topV = min(max(v, 0.84), 0.94)
                startHSB = (h, max(tunedS - 0.05, 0.32), topV)
                endHSB = (h, min(tunedS + 0.04, 0.82), max(topV - 0.08, 0.74))
            } else {
                let topV = min(max(v, 0.44), 0.66)
                startHSB = (h, max(tunedS - 0.04, 0.32), topV)
                endHSB = (h, min(tunedS + 0.05, 0.82), max(topV - 0.10, 0.30))
            }
        }

        // 若渐变落在明暗临界区导致黑白前景色都达不到 4.5:1，轻微收深或提亮以守住 WCAG AA
        let minAA = 4.5
        for _ in 0..<8 {
            let start = ShelfRGBColor.fromHSB(hue: startHSB.0, saturation: startHSB.1, brightness: startHSB.2)
            let end = ShelfRGBColor.fromHSB(hue: endHSB.0, saturation: endHSB.1, brightness: endHSB.2)
            let palette = resolvedContrastPalette(start: start, end: end)
            if palette.minimumForegroundContrast >= minAA {
                return palette
            }
            if palette.usesDarkForeground {
                startHSB.2 = min(startHSB.2 + 0.06, 0.96)
                endHSB.2 = min(endHSB.2 + 0.06, 0.90)
                startHSB.1 = max(startHSB.1 - 0.03, 0.18)
                endHSB.1 = max(endHSB.1 - 0.03, 0.18)
            } else {
                startHSB.2 = max(startHSB.2 - 0.06, 0.16)
                endHSB.2 = max(endHSB.2 - 0.06, 0.12)
            }
        }

        let start = ShelfRGBColor.fromHSB(hue: startHSB.0, saturation: startHSB.1, brightness: startHSB.2)
        let end = ShelfRGBColor.fromHSB(hue: endHSB.0, saturation: endHSB.1, brightness: endHSB.2)
        return resolvedContrastPalette(start: start, end: end)
    }

    static func resolvedContrastPalette(start: ShelfRGBColor, end: ShelfRGBColor) -> ShelfAppHeaderPalette {
        let darkContrast = min(
            ShelfRGBColor.contrastRatio(between: darkInk, and: start),
            ShelfRGBColor.contrastRatio(between: darkInk, and: end)
        )
        let lightContrast = min(
            ShelfRGBColor.contrastRatio(between: lightInk, and: start),
            ShelfRGBColor.contrastRatio(between: lightInk, and: end)
        )
        return ShelfAppHeaderPalette(
            start: start,
            end: end,
            usesDarkForeground: darkContrast > lightContrast
        )
    }

    /// 无 `sourceAppBundleID` 或采色未命中瞬间的低饱和中性/类型回退色（零阻塞静态查表）。
    static func fallback(tone: ShelfCardKind.Tone, isDark: Bool) -> ShelfAppHeaderPalette {
        let base: ShelfRGBColor = switch tone {
        case .amber: isDark ? .hex(0x4A3E2F) : .hex(0x5E4E3B)
        case .pink: isDark ? .hex(0x4B3442) : .hex(0x614254)
        case .blue: isDark ? .hex(0x313F52) : .hex(0x41536B)
        case .violet: isDark ? .hex(0x3E3652) : .hex(0x504669)
        case .teal: isDark ? .hex(0x2D4546) : .hex(0x3B595B)
        case .slate: isDark ? .hex(0x363D47) : .hex(0x49525E)
        case .orange: isDark ? .hex(0x4D392E) : .hex(0x63493A)
        case .red: isDark ? .hex(0x4C3336) : .hex(0x624246)
        case .emerald: isDark ? .hex(0x2E453D) : .hex(0x3C594F)
        case .gray: isDark ? .hex(0x393B40) : .hex(0x4D5057)
        }
        let (h, s, v) = base.hsb
        let start = ShelfRGBColor.fromHSB(hue: h, saturation: s, brightness: min(v + 0.04, 0.50))
        let end = ShelfRGBColor.fromHSB(hue: h, saturation: min(s + 0.03, 0.35), brightness: max(v - 0.05, 0.16))
        return resolvedContrastPalette(start: start, end: end)
    }
}

/// 贴边条来源 App 彩色顶栏缓存：
/// - 严格以 `sourceAppBundleID` 为唯一缓存键，同一 App 的任意多条剪贴板记录只采色 1 次；
/// - 图标主色提取全部在后台 `Task.detached` 用 CoreGraphics 位图完成，绝不在主线程绘制 `NSBitmapImageRep`；
/// - 同一个 `bundleID` 并发请求合并到同一个在途 `Task`，缓存未命中瞬间视图先用轻量静态回退色零阻塞渲染。
@MainActor
final class ShelfAppColorCache {
    static let shared = ShelfAppColorCache()

    typealias Sampler = @Sendable (String) async -> ShelfRGBColor?

    private enum CacheEntry {
        case resolved(ShelfAppHeaderPalette)
        case unavailable
    }

    private var entries: [String: CacheEntry] = [:]
    private var inFlight: [String: Task<ShelfAppHeaderPalette?, Never>] = [:]
    private let sampler: Sampler

    init(sampler: @escaping Sampler = ShelfAppColorCache.defaultSampleDominantColor) {
        self.sampler = sampler
    }

    /// 规范化 `sourceAppBundleID`；为空或全空白返回 `nil`（走低饱和回退色，不触发采色）。
    nonisolated static func normalizeBundleID(_ bundleID: String?) -> String? {
        guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    /// 同步 O(1) 内存读取，供 SwiftUI `body` 零阻塞调用；未命中返回 `nil`，绝不触发采样。
    func cachedPalette(forBundleID bundleID: String?) -> ShelfAppHeaderPalette? {
        guard let key = Self.normalizeBundleID(bundleID),
              case .resolved(let palette) = entries[key] else { return nil }
        return palette
    }

    /// 异步按 `bundleID` 解析配色并写回内存缓存；同 `bundleID` 的并发请求共享一次采色。
    func palette(forBundleID bundleID: String?) async -> ShelfAppHeaderPalette? {
        guard let key = Self.normalizeBundleID(bundleID) else { return nil }

        if let existing = entries[key] {
            switch existing {
            case .resolved(let palette): return palette
            case .unavailable: return nil
            }
        }

        if let task = inFlight[key] {
            return await task.value
        }

        let sampler = self.sampler
        let task = Task<ShelfAppHeaderPalette?, Never> {
            let sampled = await sampler(key)
            return sampled.map { ShelfAppHeaderPalette.make(from: $0) }
        }
        inFlight[key] = task

        let palette = await task.value
        inFlight.removeValue(forKey: key)
        if let palette {
            entries[key] = .resolved(palette)
        } else {
            entries[key] = .unavailable
        }
        return palette
    }

    func clearCache() {
        for task in inFlight.values {
            task.cancel()
        }
        inFlight.removeAll()
        entries.removeAll()
    }

    /// 后台默认采色器：脱离主线程查找 App 图标并提取主色。
    nonisolated static func defaultSampleDominantColor(forBundleID bundleID: String) async -> ShelfRGBColor? {
        await Task.detached(priority: .utility) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                return nil
            }
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            var rect = NSRect(x: 0, y: 0, width: 32, height: 32)
            guard let cgImage = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
                return nil
            }
            return extractDominantColor(from: cgImage)
        }.value
    }

    /// 纯 CoreGraphics 图标主色提取（线程安全，无需 `NSBitmapImageRep` / `NSGraphicsContext`）。
    ///
    /// 优先加权高饱和品牌色像素（避开图标中心白色/黑色图形符号干扰），
    /// 纯黑白/低饱和图标则平滑退回到整体非透明平均色。
    nonisolated static func extractDominantColor(from cgImage: CGImage) -> ShelfRGBColor? {
        let side = 32
        let bytesPerPixel = 4
        let bytesPerRow = side * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: side * bytesPerRow)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: side,
                      height: side,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else { return false }
            context.interpolationQuality = .medium
            context.clear(CGRect(x: 0, y: 0, width: side, height: side))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // 跳过外圈 2px（圆角阴影与抗锯齿边）
        var chromaticR = 0.0
        var chromaticG = 0.0
        var chromaticB = 0.0
        var chromaticWeight = 0.0

        var allR = 0.0
        var allG = 0.0
        var allB = 0.0
        var allWeight = 0.0

        for y in 2..<(side - 2) {
            for x in 2..<(side - 2) {
                let offset = (y * side + x) * bytesPerPixel
                let alpha = Double(pixels[offset + 3]) / 255.0
                guard alpha >= 0.5 else { continue }

                // 还原 premultiplied RGBA
                let r = min(Double(pixels[offset]) / 255.0 / alpha, 1.0)
                let g = min(Double(pixels[offset + 1]) / 255.0 / alpha, 1.0)
                let b = min(Double(pixels[offset + 2]) / 255.0 / alpha, 1.0)

                allR += r * alpha
                allG += g * alpha
                allB += b * alpha
                allWeight += alpha

                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
                if saturation >= 0.18, maxC >= 0.12 {
                    // 越有品牌色特征（高饱和、非近黑/纯白高光）权重越高
                    let midToneFactor = 1.0 - abs(maxC - 0.62) * 0.45
                    let weight = alpha * saturation * saturation * max(midToneFactor, 0.3)
                    chromaticR += r * weight
                    chromaticG += g * weight
                    chromaticB += b * weight
                    chromaticWeight += weight
                }
            }
        }

        // 至少有少量有效彩色像素才取彩色均值，避免黑白图标里极个别抗锯齿彩噪带偏
        if chromaticWeight >= 1.2 {
            return ShelfRGBColor(
                r: chromaticR / chromaticWeight,
                g: chromaticG / chromaticWeight,
                b: chromaticB / chromaticWeight
            )
        }
        guard allWeight > 0 else { return nil }
        return ShelfRGBColor(
            r: allR / allWeight,
            g: allG / allWeight,
            b: allB / allWeight
        )
    }
}
