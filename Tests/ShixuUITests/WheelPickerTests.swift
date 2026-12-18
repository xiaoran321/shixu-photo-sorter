import AppKit
import Testing
@testable import ShixuUI

@Suite struct WheelPickerTests {
    @Test func preciseScrollAccumulatesIntoDiscreteSteps() {
        var accumulator = WheelScrollAccumulator()

        #expect(accumulator.steps(for: 10, precise: true) == 0)
        #expect(accumulator.steps(for: 10, precise: true) == -1)
        #expect(accumulator.steps(for: -20, precise: true) == 1)
        #expect(accumulator.steps(for: 0, precise: true) == 0)
    }

    @Test func scrollingUpSelectsSmallerValueAndScrollingDownSelectsLargerValue() {
        var accumulator = WheelScrollAccumulator()

        #expect(accumulator.steps(for: 1, precise: false) == -1)
        #expect(accumulator.steps(for: -1, precise: false) == 1)
        #expect(accumulator.steps(for: 2.2, precise: false) == -3)
        #expect(accumulator.steps(for: -2.2, precise: false) == 3)
    }

    @Test func resetDropsUnusedPreciseScrollRemainder() {
        var accumulator = WheelScrollAccumulator()

        #expect(accumulator.steps(for: 10, precise: true) == 0)
        accumulator.reset()
        #expect(accumulator.steps(for: 10, precise: true) == 0)
    }

    @Test @MainActor func wheelPickerViewDrawsAndMovesWithinBounds() {
        _ = NSApplication.shared
        let view = WheelPickerNSView(values: Array(0...23), selected: 5)
        view.frame = NSRect(x: 0, y: 0, width: 112, height: 150)
        var picked: [Int] = []
        view.onSelect = { picked.append($0) }

        if let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: representation)
            #expect(representation.pixelsWide > 0)
            #expect(representation.pixelsHigh > 0)
        } else {
            Issue.record("Could not create a bitmap representation for the wheel picker")
        }

        view.move(by: -1)
        #expect(picked == [4])
        view.move(by: -10)
        #expect(picked.last == 0)
        view.move(by: 100)
        #expect(picked.last == 23)
        view.move(by: 1)
        #expect(picked.last == 23)
    }
}
