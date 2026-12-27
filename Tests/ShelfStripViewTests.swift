import AppKit
import SwiftUI
import Testing
@testable import PasteMemo

@Suite("Shelf strip")
@MainActor
struct ShelfStripViewTests {
    private func strip(_ items: [ClipItem], groups: [GroupedItem<ClipItem>] = [], query: String = "") -> ShelfStripView {
        ShelfStripView(
            groups: groups, displayOrderItems: items, searchText: query,
            pointer: nil, focusFromHover: false,
            focusedID: nil, selectedIDs: [], pickOrder: [], showsShortcutNumbers: false,
            shortcutIndex: { _ in nil }, onTap: { _ in }, onLoadMore: {}, contextMenu: { _ in [] },
            dragEnabled: false, itemsForDrag: { _ in [] }, onDragDelivered: { _ in },
            onFocusedCardFrame: { _, _ in }
        )
    }

    @Test("自定义分组按显示顺序平铺，跨日期和置顶不重排")
    func customOrder() throws {
        let older = ClipItem(content: "older", lastUsedAt: .distantPast)
        let pinned = ClipItem(content: "newer", isPinned: true)
        let sections = strip([older, pinned]).sections
        #expect(sections.count == 1)
        let section = try #require(sections.first)
        #expect(section.group == nil)
        #expect(section.items.map(\.content) == ["older", "newer"])
        #expect(strip([]).sections.isEmpty)
    }

    @Test("全部和类型筛选保留时间标签和组内顺序")
    func timeGroups() {
        let items = [ClipItem(content: "first"), ClipItem(content: "second"), ClipItem(content: "third")]
        let sections = strip(items, groups: [
            GroupedItem(group: .today, items: Array(items.prefix(2))),
            GroupedItem(group: .older, items: [items[2]])
        ]).sections
        #expect(sections.map(\.group) == [.today, .older])
        #expect(sections.map { $0.items.map(\.content) } == [["first", "second"], ["third"]])
    }

    @Test("卡片高亮文本、链接和文件名，清空查询恢复原样")
    func searchHighlight() throws {
        let link = ClipItem(content: "https://example.org/path", contentType: .link)
        link.linkTitle = "Page title"
        let file = ClipItem(content: "/example/report.pdf", contentType: .file)
        let text = ClipItem(content: "Sample text")
        for (item, query) in [(text, "sample"), (link, "title"), (link, "example"), (link, "path"), (file, "report")] {
            func render(_ search: String) throws -> Data {
                let card = strip([item], query: search).cardView(item)
                #expect(card.searchText == search)
                let image = try #require(ImageRenderer(content: card).cgImage)
                try #require(image.bitsPerComponent == 8)
                let raw = try #require(image.dataProvider?.data) as Data
                let rowSize = image.width * image.bitsPerPixel / 8
                var pixels = Data(capacity: rowSize * image.height)
                for row in 0..<image.height {
                    let start = row * image.bytesPerRow
                    pixels.append(raw[start..<(start + rowSize)])
                }
                return pixels
            }
            let plain = try render("")
            func maxChannelDelta(_ search: String) throws -> Int {
                let pixels = try render(search)
                try #require(pixels.count == plain.count)
                return zip(plain, pixels).lazy.map { abs(Int($0) - Int($1)) }.max() ?? 0
            }
            #expect(try maxChannelDelta(query) > 32, "应高亮：\(query)")
            #expect(try maxChannelDelta("") <= 1, "清空后仅允许 8 位通道舍入差异：\(query)")
        }
    }

    @Test("滚轮只转给命中的卡片轨，排除建议浮层、轨道外和隐藏状态")
    func wheelHitTesting() throws {
        let window = NSWindow(contentRect: NSRect(x: -10000, y: 0, width: 400, height: 200),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = try #require(window.contentView)
        let rail = NSScrollView(frame: NSRect(x: 30, y: 20, width: 300, height: 150))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 150))
        rail.documentView = document
        content.addSubview(rail)
        let marker = WheelBridgeView(frame: document.bounds)
        document.addSubview(marker)
        defer { marker.removeMonitor() }
        let point = NSPoint(x: 80, y: 80)
        #expect(marker.hitTest(point) == nil)
        #expect(marker.targetScrollView(at: point) === rail)
        #expect(marker.targetScrollView(at: NSPoint(x: 10, y: 80)) == nil)
        let suggestions = NSScrollView(frame: NSRect(x: 40, y: 30, width: 120, height: 120))
        suggestions.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 500))
        content.addSubview(suggestions)
        #expect(marker.targetScrollView(at: point) == nil)
        #expect(marker.targetScrollView(at: NSPoint(x: 210, y: 80)) === rail)
        suggestions.removeFromSuperview()
        #expect(marker.targetScrollView(at: point) === rail)
        marker.isHidden = true
        #expect(marker.targetScrollView(at: point) == nil)
    }

    @Test("贴边条卡片渲染尺寸严格为 1:1 正方形 200×200pt（含挑选序号徽章状态）")
    func renderedCardIsSquare200x200() throws {
        let items = [
            ClipItem(content: "短文本", sourceApp: "Notes", sourceAppBundleID: "com.apple.Notes"),
            ClipItem(content: "https://example.org/docs", contentType: .link, sourceApp: "Safari"),
            ClipItem(content: "/tmp/demo.pdf", contentType: .file),
            ClipItem(content: "#FFAA00", contentType: .color),
        ]
        for (index, item) in items.enumerated() {
            let card = ShelfCardView(
                item: item,
                searchText: "",
                isFocused: index == 0,
                isPicked: index == 1,
                pickOrder: index == 1 ? 1 : nil,
                shortcutNumber: index == 2 ? 3 : nil
            )
            let renderer = ImageRenderer(content: card)
            renderer.scale = 1
            let cgImage = try #require(renderer.cgImage)
            #expect(cgImage.width == 200)
            #expect(cgImage.height == 200)
        }
    }
}
