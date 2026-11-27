import Foundation
import Testing
@testable import CupoCore

@Suite struct JSONValueTests {
    @Test func parsesEveryScalarKind() throws {
        let value = try JSONValue.parse(#"{"s":"text","n":42.5,"t":true,"f":false,"z":null}"#)
        #expect(value["s"] == .string("text"))
        #expect(value["n"] == .number(42.5))
        #expect(value["t"] == .bool(true))
        #expect(value["f"] == .bool(false))
        #expect(value["z"] == .null)
        #expect(value["z"].isNull)
        #expect(!value["s"].isNull)
    }

    @Test func parsesNestedObjectsAndArrays() throws {
        let value = try JSONValue.parse(
            #"{"usage":{"windows":[{"id":"five_hour","used":0.25},{"id":"weekly","used":0.5}]}}"#
        )
        #expect(value["usage"]["windows"][0]["id"].stringValue == "five_hour")
        #expect(value["usage"]["windows"][1]["used"].doubleValue == 0.5)
        #expect(value["usage"]["windows"].arrayValue?.count == 2)
        #expect(value["usage"].objectValue?.keys.sorted() == ["windows"])
    }

    @Test func missingKeysAndWrongContainersReturnNull() throws {
        let value = try JSONValue.parse(#"{"a":1,"list":[10]}"#)
        #expect(value["missing"] == .null)
        #expect(value["a"]["deeper"] == .null)
        #expect(value["a"][0] == .null)
        #expect(value["list"][5] == .null)
        #expect(value["list"][-1] == .null)
        #expect(value[0] == .null)
        #expect(JSONValue.string("text")["key"] == .null)
    }

    @Test func booleansAreNeverNumbersAndNumbersAreNeverBooleans() throws {
        let value = try JSONValue.parse(#"{"yes":true,"no":false,"one":1,"zero":0,"list":[true,1]}"#)
        #expect(value["yes"] == .bool(true))
        #expect(value["yes"] != .number(1))
        #expect(value["one"] == .number(1))
        #expect(value["one"] != .bool(true))
        #expect(value["yes"].boolValue == true)
        #expect(value["no"].boolValue == false)
        #expect(value["one"].boolValue == nil)
        #expect(value["zero"].boolValue == nil)
        #expect(value["yes"].doubleValue == nil)
        #expect(value["yes"].intValue == nil)
        #expect(value["list"][0] == .bool(true))
        #expect(value["list"][1] == .number(1))
    }

    @Test func topLevelScalarsParse() throws {
        let observed1 = try JSONValue.parse("true")
        #expect(observed1 == .bool(true))
        let observed2 = try JSONValue.parse("7")
        #expect(observed2 == .number(7))
        let observed3 = try JSONValue.parse(#""quoted""#)
        #expect(observed3 == .string("quoted"))
        let observed4 = try JSONValue.parse("null")
        #expect(observed4 == .null)
    }

    @Test func integersUpToTwoToTheFiftyThreeRoundTripExactly() throws {
        let value = try JSONValue.parse(
            #"{"reset":1791762238157,"max":9007199254740992,"justBelow":9007199254740991,"neg":-9007199254740991}"#
        )
        #expect(value["reset"].intValue == 1_791_762_238_157)
        #expect(value["reset"].doubleValue == 1_791_762_238_157)
        #expect(value["max"].intValue == 9_007_199_254_740_992)
        #expect(value["justBelow"].intValue == 9_007_199_254_740_991)
        #expect(value["neg"].intValue == -9_007_199_254_740_991)
    }

    @Test func intValueNeedsAWholeNumberThatFitsInInt() throws {
        let value = try JSONValue.parse(#"{"whole":3.0,"fraction":3.5,"huge":1e30,"text":"7","badText":"7x"}"#)
        #expect(value["whole"].intValue == 3)
        #expect(value["fraction"].intValue == nil)
        #expect(value["huge"].intValue == nil)
        #expect(value["text"].intValue == 7)
        #expect(value["badText"].intValue == nil)
    }

    @Test func doubleValueAcceptsFiniteNumericStringsOnly() {
        #expect(JSONValue.string("42.5").doubleValue == 42.5)
        #expect(JSONValue.string("abc").doubleValue == nil)
        #expect(JSONValue.string("nan").doubleValue == nil)
        #expect(JSONValue.string("inf").doubleValue == nil)
        #expect(JSONValue.string("").doubleValue == nil)
        #expect(JSONValue.number(.infinity).doubleValue == nil)
        #expect(JSONValue.number(.nan).doubleValue == nil)
        #expect(JSONValue.bool(true).doubleValue == nil)
    }

    @Test func numericStringsAreReadOnlyInDecimalNotation() {
        // Decimal notation: an optional sign, digits, an optional fraction and an optional exponent.
        let decimal: [(text: String, value: Double)] = [
            ("42", 42), ("-7", -7), ("+3", 3), ("0.5", 0.5), ("-0.25", -0.25), ("007", 7),
            ("1e3", 1000), ("1E+3", 1000), ("2.5e-1", 0.25), ("1791762238157", 1_791_762_238_157),
        ]
        for entry in decimal {
            #expect(JSONValue.string(entry.text).doubleValue == entry.value, "\(entry.text)")
        }
        // Text that `Double(String)` would parse, and text that is not a number at all, is nil.
        let rejected = [
            "0x10", "0X1F", "0x1p3", "inf", "+inf", "-Infinity", "nan", "NaN", "infinity",
            " 42", "42 ", "\t42\n", ".5", "5.", "1e", "1e+", "--1", "1,5", "1_000", "1e400",
            "\u{0661}\u{0662}", "42f", "",
        ]
        for text in rejected {
            #expect(JSONValue.string(text).doubleValue == nil, "\(text)")
        }
    }

    @Test func intValueFromStringsFollowsTheSameDecimalRule() {
        #expect(JSONValue.string("12").intValue == 12)
        #expect(JSONValue.string("12.0").intValue == 12)
        #expect(JSONValue.string("0x10").intValue == nil)
        #expect(JSONValue.string("nan").intValue == nil)
        #expect(JSONValue.string("1.5").intValue == nil)
    }

    @Test func stringValueIsOnlyForStrings() {
        #expect(JSONValue.string("x").stringValue == "x")
        #expect(JSONValue.number(1).stringValue == nil)
        #expect(JSONValue.null.stringValue == nil)
        #expect(JSONValue.array([]).arrayValue?.isEmpty == true)
        #expect(JSONValue.string("[]").arrayValue == nil)
        #expect(JSONValue.object([:]).objectValue?.isEmpty == true)
        #expect(JSONValue.array([]).objectValue == nil)
    }

    @Test func decodesEscapesAndUnicode() throws {
        let value = try JSONValue.parse(#"{"text":"line\nbreak é \"quoted\""}"#)
        #expect(value["text"].stringValue == "line\nbreak é \"quoted\"")
    }

    @Test func decodesUnicodeEscapesAndCombinesSurrogatePairs() throws {
        let observed5 = try JSONValue.parse(#""\u00e9""#)
        #expect(observed5 == .string("é"))
        let observed6 = try JSONValue.parse(#""\ud83d\ude00""#)
        #expect(observed6 == .string("😀"))
    }

    @Test func loneSurrogatesBecomeTheReplacementCharacter() throws {
        let observed7 = try JSONValue.parse(#""\ud83d""#)
        #expect(observed7 == .string("\u{FFFD}"))
        let observed8 = try JSONValue.parse(#""\ude00""#)
        #expect(observed8 == .string("\u{FFFD}"))
        let observed9 = try JSONValue.parse(#""\ud83d\u0041""#)
        #expect(observed9 == .string("\u{FFFD}A"))
    }

    @Test func insignificantWhitespaceIsAllowedAroundEveryToken() throws {
        let value = try JSONValue.parse(" \t\r\n{ \"a\" : [ 1 , true ,\n null ] }\r\n ")
        #expect(value["a"][0] == .number(1))
        #expect(value["a"][1] == .bool(true))
        #expect(value["a"][2] == .null)
    }

    @Test func outOfRangeNumbersDoNotRejectTheDocument() throws {
        let value = try JSONValue.parse(#"{"big":1e400,"tiny":1e-400,"ok":1}"#)
        #expect(value["big"].doubleValue == nil)
        #expect(value["tiny"].doubleValue == 0)
        #expect(value["ok"].intValue == 1)
    }

    @Test func parsingDataAndTextGivesTheSameValue() throws {
        let text = #"{"a":[1,2,{"b":false}]}"#
        let fromText = try JSONValue.parse(text)
        let fromData = try JSONValue.parse(Data(text.utf8))
        #expect(fromText == fromData)
    }

    @Test(arguments: [
        "", "{", "[1,", #"{"a" 1}"#, #"{"a":1,}"#, "tru", "nul", "NaN", "{'a':1}", "[1 2]", "\u{1}",
        "01", "1.", "-", "+1", ".5", "1e", "1e+", "--1", "1.2.3", "0x10", "Infinity", "-Infinity",
        #""\x""#, #""\u12""#, #""\u12G4""#, "\"a\u{0A}b\"", "\"a\u{09}b\"",
    ])
    func malformedInputThrowsInvalidResponse(text: String) {
        do {
            _ = try JSONValue.parse(text)
            Issue.record("Malformed input was accepted: \(text)")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("The response is not valid JSON."))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @Test func moderateNestingParses() throws {
        let depth = 100
        let text = String(repeating: "[", count: depth) + "1" + String(repeating: "]", count: depth)
        var value = try JSONValue.parse(text)
        for _ in 0..<depth {
            value = value[0]
        }
        #expect(value == .number(1))
    }

    @Test func absurdNestingThrowsInsteadOfRecursingForever() {
        let depth = 2_000
        let text = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        do {
            _ = try JSONValue.parse(text)
            Issue.record("Nesting of \(depth) levels was accepted")
        } catch let error as ProviderError {
            guard case .invalidResponse = error else {
                Issue.record("Expected invalidResponse, got \(error)")
                return
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }
}
