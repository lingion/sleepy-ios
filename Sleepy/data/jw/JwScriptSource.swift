// JwScriptSource.swift — ← JwScriptSource.kt
import Foundation
import SwiftSoup

enum JwScriptConstants {
    static let JS_IDENTIFIER_START = #"[\p{L}\p{Nl}_$]"#
    static let JS_IDENTIFIER_PART = #"[\p{L}\p{Nl}\p{Mn}\p{Mc}\p{Nd}\p{Pc}$\u200C\u200D]"#
    static let JS_IDENTIFIER = "\(JS_IDENTIFIER_START)\(JS_IDENTIFIER_PART)*"
    static let JS_IDENTIFIER_PATH = #"\#(JS_IDENTIFIER)(?:\s*\.\s*\#(JS_IDENTIFIER))*"#
}

/// Static script text and a same-length UTF-16 lexical mask. No JavaScript is executed.
final class JwScriptSource {
    struct Assignment {
        let target: String
        let op: String
        let expression: String
        let start: Int // UTF-16 offset
    }

    struct Match {
        let range: NSRange // UTF-16 range in text/code
        private let nsText: NSString
        private let result: NSTextCheckingResult

        init(nsText: NSString, result: NSTextCheckingResult) {
            self.nsText = nsText
            self.result = result
            self.range = result.range
        }

        var value: String { nsText.substring(with: range) }

        func group(_ idx: Int) -> String {
            guard idx < result.numberOfRanges else { return "" }
            let r = result.range(at: idx)
            guard r.location != NSNotFound else { return "" }
            return nsText.substring(with: r)
        }
    }

    let text: String
    let code: String
    private let textUnits: [UInt16]
    private let codeUnits: [UInt16]
    private let nsText: NSString

    private static let reIdPath = try! NSRegularExpression(pattern: JwScriptConstants.JS_IDENTIFIER_PATH)
    private static let reAssignment = try! NSRegularExpression(
        pattern: "(?<!\(JwScriptConstants.JS_IDENTIFIER_PART))\(JwScriptConstants.JS_IDENTIFIER_PATH)\\s*(\\+=|=(?!=|>))\\s*"
    )
    private static let reActivitiesReceiver = try! NSRegularExpression(
        pattern: "(\(JwScriptConstants.JS_IDENTIFIER_PATH))\\s*\\.\\s*activities\\s*\\["
    )
    private static let reMarshalCall = try! NSRegularExpression(
        pattern: "(\(JwScriptConstants.JS_IDENTIFIER_PATH))\\s*\\.\\s*marshalTable\\s*\\("
    )

    init(_ source: String) {
        let trimmed = source.drop(while: { $0.isWhitespace })
        let raw: String
        if trimmed.first == "<", let doc = try? SwiftSoup.parse(source),
           let scripts = try? doc.select("script") {
            raw = scripts.array().map { $0.data() }.joined(separator: "\n")
        } else {
            raw = source
        }
        let masked = JwScriptMask.read(raw)
        self.text = masked.plain
        self.code = masked.code
        self.textUnits = Array(masked.plain.utf16)
        self.codeUnits = Array(masked.code.utf16)
        self.nsText = masked.plain as NSString
    }

    private static func isWhitespace(_ u: UInt16) -> Bool {
        guard let s = UnicodeScalar(u) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(s)
    }

    func matches(_ regex: NSRegularExpression) -> [Match] {
        let full = NSRange(location: 0, length: textUnits.count)
        return regex.matches(in: text, range: full).compactMap { res in
            let loc = res.range.location
            guard loc != NSNotFound, loc < codeUnits.count, loc < textUnits.count else { return nil }
            guard codeUnits[loc] == textUnits[loc], !Self.isWhitespace(codeUnits[loc]) else { return nil }
            return Match(nsText: nsText, result: res)
        }
    }

    func matches(pattern: String, options: NSRegularExpression.Options = []) -> [Match] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        return matches(re)
    }

    func substring(from: Int, to: Int) -> String {
        let safeFrom = max(0, min(from, nsText.length))
        let safeTo = max(safeFrom, min(to, nsText.length))
        return nsText.substring(with: NSRange(location: safeFrom, length: safeTo - safeFrom))
    }

    /// Balanced argument/array contents, including nested arrays, objects and calls.
    /// `open` is the UTF-16 offset of the opening `(`, `[`, or `{`.
    func arguments(open: Int) -> (values: [String], closing: Int)? {
        guard open >= 0, open < codeUnits.count else { return nil }
        var stack: [UInt16] = []
        var values: [String] = []
        var start = open + 1
        for i in open..<codeUnits.count {
            let c = codeUnits[i]
            switch c {
            case 0x28, 0x5B, 0x7B: // ( [ {
                stack.append(c)
                if stack.count > 64 { return nil }
            case 0x29, 0x5D, 0x7D: // ) ] }
                let expected: UInt16 = c == 0x29 ? 0x28 : (c == 0x5D ? 0x5B : 0x7B)
                guard stack.popLast() == expected else { return nil }
                if stack.isEmpty {
                    if i > start || !values.isEmpty {
                        values.append(substring(from: start, to: i).trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    return (values, i)
                }
            case 0x2C: // ,
                if stack.count == 1 {
                    values.append(substring(from: start, to: i).trimmingCharacters(in: .whitespacesAndNewlines))
                    start = i + 1
                }
            default:
                break
            }
        }
        return nil
    }

    lazy var assignments: [Assignment] = {
        let opChars: Set<UInt16> = Set("+-*/%=?:&|^!~<>".utf16)
        let contChars: Set<UInt16> = Set(".([+-*/%?:&|^<>".utf16)
        return matches(Self.reAssignment).map { match in
            let op = match.group(1)
            let beforeOp = match.value.components(separatedBy: op).first ?? match.value
            let target = beforeOp.replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
            let start = match.range.location + match.range.length
            var end = start
            var depth = 0
            while end < codeUnits.count {
                let c = codeUnits[end]
                if depth == 0 && (c == 0x3B || c == 0x2C) { break } // ; ,
                if depth == 0 && (c == 0x0A || c == 0x0D) { // \n \r
                    var left = end - 1
                    while left >= start && Self.isWhitespace(codeUnits[left]) { left -= 1 }
                    var right = end + 1
                    while right < codeUnits.count && Self.isWhitespace(codeUnits[right]) { right += 1 }
                    let prev: UInt16? = left >= start ? codeUnits[left] : nil
                    let next: UInt16? = right < codeUnits.count ? codeUnits[right] : nil
                    let continued = (prev != nil && opChars.contains(prev!)) || (next != nil && contChars.contains(next!))
                    if !continued { break }
                }
                if c == 0x28 || c == 0x5B || c == 0x7B {
                    depth += 1
                } else if c == 0x29 || c == 0x5D || c == 0x7D {
                    if depth == 0 { break }
                    depth -= 1
                }
                end += 1
            }
            let expr = substring(from: start, to: end).trimmingCharacters(in: .whitespacesAndNewlines)
            return Assignment(target: target, op: op, expression: expr, start: match.range.location)
        }
    }()

    /// Bind marshal parameters to the table that actually receives activities.
    func marshalArguments() -> [Int]? {
        func compact(_ value: String) -> String {
            value.replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
        }
        let receivers = Set(matches(Self.reActivitiesReceiver).map { compact($0.group(1)) })
        var distinct: [[Int]] = []
        var seen = Set<[Int]>()
        for match in matches(Self.reMarshalCall) {
            if !receivers.isEmpty && !receivers.contains(compact(match.group(1))) { continue }
            let openIdx = match.range.location + match.range.length - 1
            guard let (args, _) = arguments(open: openIdx), args.count == 3 else { continue }
            let ints = args.compactMap { Int($0) }
            guard ints.count == 3 else { continue }
            if seen.insert(ints).inserted {
                distinct.append(ints)
            }
        }
        return distinct.count == 1 ? distinct[0] : nil
    }

    func string(_ expression: String) -> String? {
        staticString(expression, bindings: [:])
    }

    private func key(_ value: String) -> String {
        let compact = value.replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
        return compact.hasPrefix("this.") ? String(compact.dropFirst(5)) : compact
    }

    private func staticString(_ expression: String, bindings: [String: String]) -> String? {
        let units = Array(expression.utf16)
        let nsExpr = expression as NSString
        var index = 0

        func spaces() {
            while index < units.count && Self.isWhitespace(units[index]) { index += 1 }
        }

        func decodeStringLiteral(_ literal: String, quote: UInt16) -> String? {
            guard literal.utf16.count >= 2 else { return nil }
            let jsonLiteral: String
            if quote == 0x22 {
                jsonLiteral = literal
            } else {
                // Convert single-quoted JS literal to JSON double-quoted string
                let inner = String(literal.dropFirst().dropLast())
                    .replacingOccurrences(of: "\\'", with: "'")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                jsonLiteral = "\"\(inner)\""
            }
            guard let data = jsonLiteral.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? String else {
                return nil
            }
            return parsed
        }

        func read(_ depth: Int) -> String? {
            if depth > 64 { return nil }
            var result = ""
            while true {
                spaces()
                guard index < units.count else { return nil }
                let ch = units[index]
                let value: String?
                if ch == 0x27 || ch == 0x22 { // ' or "
                    let start = index
                    index += 1
                    while index < units.count {
                        if units[index] == 0x5C {
                            index = min(index + 2, units.count)
                            continue
                        }
                        let cur = units[index]
                        index += 1
                        if cur == ch { break }
                    }
                    let literal = nsExpr.substring(with: NSRange(location: start, length: index - start))
                    guard literal.utf16.last == ch else { return nil }
                    value = decodeStringLiteral(literal, quote: ch)
                } else if ch == 0x28 { // (
                    index += 1
                    guard let nested = read(depth + 1) else { return nil }
                    spaces()
                    guard index < units.count && units[index] == 0x29 else { return nil }
                    index += 1
                    value = nested
                } else {
                    let rem = NSRange(location: index, length: units.count - index)
                    guard let m = Self.reIdPath.firstMatch(in: expression, options: .anchored, range: rem) else {
                        return nil
                    }
                    index = m.range.location + m.range.length
                    value = bindings[key(nsExpr.substring(with: m.range))]
                }
                guard let v = value else { return nil }
                if result.utf16.count + v.utf16.count > 1_048_576 { return nil }
                result += v
                spaces()
                if index >= units.count || units[index] != 0x2B { return result } // +
                index += 1
            }
        }

        guard let res = read(0) else { return nil }
        spaces()
        return index == units.count ? res : nil
    }
}
