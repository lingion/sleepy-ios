// JwScriptMask.swift — ← JwScriptMask.kt
import Foundation

/// Preserve UTF-16 offsets while hiding comments, strings and regexes from static data readers.
enum JwScriptMask {
    private static let reJsIdStart = try! NSRegularExpression(pattern: JwScriptConstants.JS_IDENTIFIER_START)
    private static let reJsIdPart = try! NSRegularExpression(pattern: JwScriptConstants.JS_IDENTIFIER_PART)

    private static func matchesSingle(_ re: NSRegularExpression, _ scalar: UnicodeScalar) -> Bool {
        let s = String(scalar)
        let r = NSRange(s.startIndex..., in: s)
        return re.firstMatch(in: s, range: r)?.range == r
    }

    private static func scalarAt(_ units: [UInt16], _ index: Int) -> (UnicodeScalar, Int)? {
        guard index < units.count else { return nil }
        let u = units[index]
        if UTF16.isLeadSurrogate(u), index + 1 < units.count, UTF16.isTrailSurrogate(units[index + 1]) {
            let v = 0x10000 + ((UInt32(u) - 0xD800) << 10) + (UInt32(units[index + 1]) - 0xDC00)
            if let s = UnicodeScalar(v) { return (s, 2) }
        }
        if let s = UnicodeScalar(u) { return (s, 1) }
        return nil
    }

    private static func isWhitespaceUnit(_ u: UInt16) -> Bool {
        guard let s = UnicodeScalar(u) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(s)
    }

    static func read(_ raw: String) -> (plain: String, code: String) {
        let units = Array(raw.utf16)
        var plain = units
        var code = units
        var controls: [Bool] = []
        var objects: [Bool] = []
        var operand = true
        var token = ""
        var i = 0
        let space = UInt16(0x20)
        let lf = UInt16(0x0A)
        let cr = UInt16(0x0D)

        func hide(_ start: Int, _ end: Int, _ data: Bool) {
            guard start < end else { return }
            for n in start..<end where units[n] != lf && units[n] != cr {
                code[n] = space
                if data { plain[n] = space }
            }
        }

        let operandKeywords: Set<String> = [
            "return", "throw", "case", "delete", "void", "typeof", "new",
            "in", "instanceof", "yield", "await", "else", "do"
        ]
        let controlKeywords: Set<String> = ["if", "while", "for", "with", "switch", "catch"]
        let nonObjectTokens: Set<String> = ["", ";", ")", "=>", "else", "try", "finally", "do"]

        while i < units.count {
            let u = units[i]
            let next: UInt16? = i + 1 < units.count ? units[i + 1] : nil
            if isWhitespaceUnit(u) {
                i += 1
            } else if u == 0x2F && next == 0x2F { // //
                let start = i
                while i < units.count && units[i] != lf && units[i] != cr { i += 1 }
                hide(start, i, true)
            } else if u == 0x2F && next == 0x2A { // /*
                let start = i
                i += 2
                var closed = false
                while i + 1 < units.count {
                    if units[i] == 0x2A && units[i + 1] == 0x2F {
                        i += 2
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed { i = units.count }
                hide(start, i, true)
            } else if u == 0x27 || u == 0x22 || u == 0x60 { // ' " `
                let quote = u
                let start = i
                i += 1
                while i < units.count {
                    if units[i] == 0x5C { // \
                        i = min(i + 2, units.count)
                        continue
                    }
                    let ch = units[i]
                    i += 1
                    if ch == quote { break }
                }
                hide(start, i, false)
                operand = false
                token = "literal"
            } else if u == 0x2F && operand && next != 0x3D { // /regex/
                let start = i
                i += 1
                var characterClass = false
                while i < units.count && units[i] != lf && units[i] != cr {
                    let ch = units[i]
                    i += 1
                    if ch == 0x5C { // \
                        if i < units.count { i += 1 }
                        continue
                    }
                    if ch == 0x5B { characterClass = true } // [
                    if ch == 0x5D { characterClass = false } // ]
                    if ch == 0x2F && !characterClass { break } // /
                }
                while let (s, width) = scalarAt(units, i), matchesSingle(reJsIdPart, s) {
                    i += width
                }
                hide(start, i, true)
                operand = false
                token = "literal"
            } else if let (s, width) = scalarAt(units, i), matchesSingle(reJsIdStart, s) {
                let start = i
                i += width
                while let (ps, pWidth) = scalarAt(units, i), matchesSingle(reJsIdPart, ps) {
                    i += pWidth
                }
                let member = token == "."
                token = String(utf16CodeUnits: Array(units[start..<i]), count: i - start)
                operand = !member && operandKeywords.contains(token)
            } else if u >= 0x30 && u <= 0x39 { // ASCII digit
                i += 1
                while i < units.count {
                    let ch = units[i]
                    let isAsciiAlnum = (ch >= 0x30 && ch <= 0x39) || (ch >= 0x41 && ch <= 0x5A) || (ch >= 0x61 && ch <= 0x7A)
                    if isAsciiAlnum || ch == 0x2E || ch == 0x5F {
                        i += 1
                    } else if let (s, width) = scalarAt(units, i), CharacterSet.alphanumerics.contains(s) {
                        i += width
                    } else {
                        break
                    }
                }
                token = "literal"
                operand = false
            } else {
                switch u {
                case 0x28: // (
                    controls.append(controlKeywords.contains(token))
                    operand = true
                case 0x29: // )
                    operand = (controls.popLast() ?? false)
                case 0x7B: // {
                    objects.append(operand && !nonObjectTokens.contains(token))
                    operand = true
                case 0x7D: // }
                    operand = (objects.popLast() ?? true) != true
                case 0x5D: // ]
                    operand = false
                case 0x2E: // .
                    operand = false
                case 0x2B, 0x2D: // + -
                    if next == u {
                        i += 1
                        operand = false
                    } else {
                        operand = true
                    }
                default:
                    operand = true
                }
                if u == 0x3D && next == 0x3E { // =>
                    i += 1
                    operand = true
                    token = "=>"
                } else {
                    token = String(utf16CodeUnits: [u], count: 1)
                }
                i += 1
            }
        }

        let plainStr = String(utf16CodeUnits: plain, count: plain.count)
        let codeStr = String(utf16CodeUnits: code, count: code.count)
        return (plainStr, codeStr)
    }
}
