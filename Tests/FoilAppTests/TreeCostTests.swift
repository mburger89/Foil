import Foundation
import Testing
import FoilVault
import MetalUI
import MetalUITesting
@testable import FoilApp

/// The spec's count-pin budget for the sidebar: an idle frame costs the same however many pages the vault holds, because
/// the tree is a lazy `List` that builds only the rows in view. CI pins counts, never times.
@MainActor struct TreeCostTests {
    /// A vault of `count` pages named `Page 00001`..., in a flat list, with a few nested ones so folders are in the tree.
    private func vault(pages count: Int) throws -> TempVault {
        let temp = try TempVault()
        for number in 1...count { try temp.file(String(format: "Page %05d.md", number), "body \(number)") }
        try temp.file("Topic.md", "")
        try temp.file("Topic/Child.md", "child")
        return temp
    }

    private struct Idle {
        var requests: [Int]
        var allocations: Int?
        var rows: Int
    }

    /// An idle frame of a window over `count` pages: the element requests of three forced redraws, and the allocations of one.
    private func idle(pages count: Int) throws -> Idle {
        let temp = try vault(pages: count)
        let m = try model(temp)
        let window = try shellWindow(m, recordsLayout: false)
        settle(window, frames: 6)
        window.resetFrameWork()
        for _ in 0..<3 {
            window.window.setNeedsRedraw()
            window.tick()
        }
        let requests = window.frameWork.map(\.elementRequests)
        window.window.setNeedsRedraw()
        #if canImport(Darwin)
        let allocations = countAllocations { window.tick() }
        #else
        window.tick()
        let allocations: Int? = nil
        #endif
        return Idle(requests: requests, allocations: allocations, rows: window.texts.filter { $0.hasPrefix("Page ") }.count)
    }

    @Test func theTreeCostsTheSameForTenThousandPages() throws {
        let small = try idle(pages: 100)
        let large = try idle(pages: 10_000)

        // Not vacuous: both windows show rows of their tree, and the large one shows a window of it, not all 10,000.
        #expect(small.rows > 5, "the small tree shows rows: \(small.rows)")
        #expect(large.rows > 5 && large.rows < 100, "the large tree shows only the rows in view: \(large.rows)")
        #expect(small.requests.count == 3 && large.requests.count == 3, "three frames were drawn each")
        #expect(small.requests.allSatisfy { $0 > 0 }, "a forced redraw asks for elements: \(small.requests)")
        #expect(small.requests == large.requests,
                "element requests per idle frame, 100 pages against 10,000: \(small.requests) \(large.requests)")

        #if canImport(Darwin)
        let a = try #require(small.allocations, "libmalloc's logger is missing: replace the instrument")
        let b = try #require(large.allocations)
        #expect(a > 0)
        #expect(Double(b) <= Double(a) * 1.10, "idle frame allocations, 100 pages \(a), 10,000 pages \(b): within 10 %")
        #endif
    }
}
