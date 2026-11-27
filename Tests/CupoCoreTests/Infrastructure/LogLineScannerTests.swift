import Foundation
import Testing
@testable import CupoCore

@Suite struct LogLineScannerTests {
    /// Feeds `chunks` to `scanner` in order and returns the lines that completed, as text.
    private func collect(_ scanner: inout LogLineScanner, _ chunks: [String]) -> [String] {
        var lines: [String] = []
        for chunk in chunks {
            scanner.feed(Data(chunk.utf8)) { line in
                lines.append(String(decoding: line, as: UTF8.self))
            }
        }
        return lines
    }

    @Test func completeLinesArePassedWithoutTheirLineBreaks() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 1_024)
        let lines = collect(&scanner, ["one\ntwo\n"])
        #expect(lines == ["one", "two"])
        #expect(scanner.committedOffset == 8)
        #expect(scanner.nextOffset == 8)
        #expect(!scanner.skipping)
    }

    @Test func aLineSplitAcrossChunksIsPassedWhole() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 1_024)
        let lines = collect(&scanner, ["on", "e\ntw", "o\n"])
        #expect(lines == ["one", "two"])
        #expect(scanner.committedOffset == 8)
    }

    @Test func anUnfinishedLineIsNotCommittedSoTheNextReadStartsAtIt() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 1_024)
        let lines = collect(&scanner, ["done\npart"])
        #expect(lines == ["done"])
        #expect(scanner.committedOffset == 5)
        #expect(scanner.nextOffset == 9)
    }

    @Test func aScannerStartingPartWayThroughALogCountsOffsetsFromThere() {
        var scanner = LogLineScanner(offset: 100, skipping: false, maximumLineBytes: 1_024)
        let lines = collect(&scanner, ["ab\ncd"])
        #expect(lines == ["ab"])
        #expect(scanner.committedOffset == 103)
        #expect(scanner.nextOffset == 105)
    }

    @Test func aLineExactlyAtTheLimitIsPassedAndOneByteMoreIsSkipped() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 4)
        let lines = collect(&scanner, ["abcd\nabcde\nok\n"])
        #expect(lines == ["abcd", "ok"])
        #expect(scanner.committedOffset == 14)
    }

    @Test func aLineLongerThanTheLimitIsSkippedAcrossChunksWithoutBeingKept() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 4)
        let lines = collect(&scanner, ["abcdefgh", "ijkl\nok\n"])
        #expect(lines == ["ok"])
        #expect(scanner.committedOffset == 16)
        #expect(!scanner.skipping)
    }

    @Test func theSkippingOfAnOverLongLineIsRememberedWhenTheReadEndsInsideIt() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 4)
        let lines = collect(&scanner, ["abcdefgh"])
        #expect(lines.isEmpty)
        #expect(scanner.skipping)
        #expect(scanner.committedOffset == 8)
        #expect(scanner.nextOffset == 8)
    }

    @Test func aResumedScannerFinishesSkippingAnOverLongLineWhereItStopped() {
        var first = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 4)
        _ = collect(&first, ["abcdefgh"])
        var resumed = LogLineScanner(offset: first.committedOffset, skipping: first.skipping, maximumLineBytes: 4)
        let lines = collect(&resumed, ["ijkl\nok\n"])
        #expect(lines == ["ok"])
        #expect(resumed.committedOffset == 16)
    }

    @Test func aCarriageReturnBeforeTheLineBreakIsPartOfTheLine() {
        var scanner = LogLineScanner(offset: 0, skipping: false, maximumLineBytes: 1_024)
        let lines = collect(&scanner, ["one\r\ntwo\r\n"])
        #expect(lines == ["one\r", "two\r"])
    }
}
