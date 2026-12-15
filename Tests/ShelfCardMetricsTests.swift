import CoreGraphics
import Testing
@testable import PasteMemo

/// 贴边条卡片尺寸与内容规则：统一 1:1 标准正方形（200×200pt），顶部彩色顶栏 + 中间内容区 + 底栏。
@Suite("Shelf card metrics")
struct ShelfCardMetricsTests {

    @Test("卡片统一为 1:1 标准正方形 200×200pt，三段高度之和严格等于总高")
    func squareMetricsAreExact() {
        #expect(ShelfCardMetrics.size == 200)
        #expect(ShelfCardMetrics.width == 200)
        #expect(ShelfCardMetrics.height == 200)
        #expect(ShelfCardMetrics.width == ShelfCardMetrics.height)
        #expect(ShelfCardMetrics.headerHeight >= 38 && ShelfCardMetrics.headerHeight <= 42)
        #expect(ShelfCardMetrics.bodyHeight > 0)
        #expect(ShelfCardMetrics.headerHeight + ShelfCardMetrics.bodyHeight + ShelfCardMetrics.metaHeight == ShelfCardMetrics.height)
    }

    @Test("所有内容类型（短文/长文/多行/链接/代码/颜色/文件/敏感）宽度统一为 200pt")
    @MainActor
    func allContentTypesUseUnifiedSquareWidth() {
        let sensitive = ClipItem(content: "sk-secret-value", contentType: .text)
        sensitive.isSensitive = true
        let items: [ClipItem] = [
            ClipItem(content: "13800138000", contentType: .text),
            ClipItem(content: String(repeating: "字", count: 80), contentType: .text),
            ClipItem(content: "一\n二\n三", contentType: .text),
            ClipItem(content: "https://example.com/path", contentType: .link),
            ClipItem(content: "let x = 1\nprint(x)", contentType: .code),
            ClipItem(content: "#3B82F6", contentType: .color),
            ClipItem(content: "/tmp/a.pdf", contentType: .file),
            ClipItem(content: "/tmp/a.pdf\n/tmp/b.png", contentType: .file),
            sensitive,
            ClipItem(content: "img", contentType: .image),
        ]
        for item in items {
            #expect(ShelfCardMetrics.width(for: item) == 200)
        }
    }

    @Test("一行 16 字以内仍识别为短文字（内容区大字号），带换行不算短文字")
    func shortTextDetectionPreserved() {
        #expect(ShelfCardText.isShort("ipcheck 1.2.3.4"))
        #expect(!ShelfCardText.isShort("a\nb"))
        #expect(!ShelfCardText.isShort(String(repeating: "字", count: 17)))
    }

    @Test("类型颜色按类型分：同一类型同一种颜色，几种常用类型互不相同")
    func kindTonesByType() {
        #expect(ShelfCardKind.tone(for: .text) == .amber)
        #expect(ShelfCardKind.tone(for: .image) == .pink)
        #expect(ShelfCardKind.tone(for: .link) == .blue)
        #expect(ShelfCardKind.tone(for: .code) == .violet)
        #expect(ShelfCardKind.tone(for: .color) == .teal)
        #expect(ShelfCardKind.tone(for: .document) == ShelfCardKind.tone(for: .file))
    }
}
