import CoreGraphics
import Foundation
import Testing
@testable import PasteMemo

private actor SampleCounter {
    private var counts: [String: Int] = [:]

    func record(_ bundleID: String) {
        counts[bundleID, default: 0] += 1
    }

    func count(for bundleID: String) -> Int {
        counts[bundleID, default: 0]
    }

    func total() -> Int {
        counts.values.reduce(0, +)
    }
}

@Suite("Shelf app color cache")
@MainActor
struct ShelfAppColorCacheTests {

    @Test("同一 bundleID 跨 50 条记录（含并发请求）仅采色 1 次，且未命中前同步查询零阻塞返回 nil")
    func deduplicatesSamplingByBundleIDAcrossFiftyItems() async {
        let counter = SampleCounter()
        let cache = ShelfAppColorCache { bundleID in
            await counter.record(bundleID)
            try? await Task.sleep(for: .milliseconds(20))
            return ShelfRGBColor(r: 0.12, g: 0.48, b: 0.94)
        }

        let bundleID = "com.apple.Safari"
        #expect(cache.cachedPalette(forBundleID: bundleID) == nil)

        // 模拟同一 App 的 50 条剪贴板记录同时渲染触发并发采色
        let tasks = (0..<50).map { _ in
            Task { @MainActor in
                await cache.palette(forBundleID: bundleID)
            }
        }
        var palettes: [ShelfAppHeaderPalette?] = []
        for task in tasks {
            palettes.append(await task.value)
        }

        let first = palettes.first ?? nil
        #expect(first != nil)
        #expect(palettes.allSatisfy { $0 == first })
        #expect(cache.cachedPalette(forBundleID: bundleID) == first)
        #expect(await counter.count(for: bundleID) == 1)

        // 命中缓存后再查询 20 次仍不重复采样
        for _ in 0..<20 {
            let hit = await cache.palette(forBundleID: bundleID)
            #expect(hit == first)
        }
        #expect(await counter.total() == 1)
    }

    @Test("不同 bundleID 分别缓存；无 bundleID 或空白不触发采色")
    func isolatesDistinctBundleIDsAndSkipsEmpty() async {
        let counter = SampleCounter()
        let cache = ShelfAppColorCache { bundleID in
            await counter.record(bundleID)
            switch bundleID {
            case "com.apple.Safari":
                return ShelfRGBColor(r: 0.10, g: 0.50, b: 0.95)
            case "com.tencent.xinWeChat":
                return ShelfRGBColor(r: 0.14, g: 0.72, b: 0.32)
            default:
                return nil
            }
        }

        #expect(await cache.palette(forBundleID: nil) == nil)
        #expect(await cache.palette(forBundleID: "") == nil)
        #expect(await cache.palette(forBundleID: "   \n") == nil)
        #expect(await counter.total() == 0)

        let safari = await cache.palette(forBundleID: "com.apple.Safari")
        let wechat = await cache.palette(forBundleID: "com.tencent.xinWeChat")
        #expect(safari != nil)
        #expect(wechat != nil)
        #expect(safari != wechat)
        #expect(await counter.count(for: "com.apple.Safari") == 1)
        #expect(await counter.count(for: "com.tencent.xinWeChat") == 1)

        // 不可用的 App 也记录未命中，避免重复触发采色
        #expect(await cache.palette(forBundleID: "com.example.missing") == nil)
        #expect(await cache.palette(forBundleID: "com.example.missing") == nil)
        #expect(await counter.count(for: "com.example.missing") == 1)
    }

    @Test("WCAG 自动高对比度文字色：亮色顶栏选深字、暗色顶栏选白字，全色域及回退色均满足 AA ≥ 4.5:1")
    func wcagForegroundContrastAcrossColorsAndFallbacks() {
        // 典型亮黄（备忘录风格）应使用深色文字
        let yellowPalette = ShelfAppHeaderPalette.make(from: ShelfRGBColor(r: 0.98, g: 0.84, b: 0.22))
        #expect(yellowPalette.usesDarkForeground)
        #expect(yellowPalette.minimumForegroundContrast >= 4.5)

        // 典型深蓝（Safari / VS Code 风格）应使用白色文字
        let bluePalette = ShelfAppHeaderPalette.make(from: ShelfRGBColor(r: 0.10, g: 0.36, b: 0.82))
        #expect(!bluePalette.usesDarkForeground)
        #expect(bluePalette.minimumForegroundContrast >= 4.5)

        // 纯黑 / 纯白 / 临界区全色相扫描均满足 WCAG AA
        let samples: [ShelfRGBColor] = [
            ShelfRGBColor(r: 0, g: 0, b: 0),
            ShelfRGBColor(r: 1, g: 1, b: 1),
            ShelfRGBColor(r: 0.5, g: 0.5, b: 0.5),
            ShelfRGBColor(r: 0.2, g: 0.85, b: 0.35),
            ShelfRGBColor(r: 0.95, g: 0.55, b: 0.12),
            ShelfRGBColor(r: 0.88, g: 0.22, b: 0.32),
            ShelfRGBColor(r: 0.15, g: 0.78, b: 0.78),
            ShelfRGBColor(r: 0.58, g: 0.32, b: 0.88),
        ]
        for sample in samples {
            let palette = ShelfAppHeaderPalette.make(from: sample)
            #expect(palette.minimumForegroundContrast >= 4.5, "样本 \(sample) 对比度不足：\(palette.minimumForegroundContrast)")
        }

        // 所有类型的浅色/深色回退色同样保持低饱和且满足 WCAG AA
        let allTones: [ShelfCardKind.Tone] = [.amber, .pink, .blue, .violet, .teal, .slate, .orange, .red, .emerald, .gray]
        for tone in allTones {
            for isDark in [false, true] {
                let fallback = ShelfAppHeaderPalette.fallback(tone: tone, isDark: isDark)
                #expect(fallback.start.hsb.saturation <= 0.45)
                #expect(fallback.minimumForegroundContrast >= 4.5)
            }
        }
    }

    @Test("图标主色提取优先捕捉品牌彩色背景，不被中心白色符号洗白")
    func dominantColorIgnoresCenterWhiteGlyph() throws {
        // 构造一个 64×64 蓝底 + 中心 16×16 白色符号的合成图标（模拟 Safari / VS Code）
        let side = 64
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(CGContext(
            data: nil,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ))
        context.setFillColor(red: 0.10, green: 0.46, blue: 0.92, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 24, y: 24, width: 16, height: 16))
        let image = try #require(context.makeImage())

        let sampled = try #require(ShelfAppColorCache.extractDominantColor(from: image))
        #expect(sampled.b > sampled.r + 0.4)
        #expect(sampled.b > sampled.g + 0.2)
    }
}
