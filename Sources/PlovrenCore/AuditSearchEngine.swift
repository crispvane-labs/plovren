import Foundation

/// Parse errors surfaced when a user enters a malformed Boolean/operator search query.
public enum AuditSearchParseError: Error, Equatable, Sendable {
    case unclosedQuote
    case unmatchedOpeningParenthesis
    case unexpectedClosingParenthesis
    case trailingOperator(String)
    case invalidBlockedComparison(String)

    public var message: String {
        switch self {
        case .unclosedQuote:
            return "Unclosed quote in search query. Close exact phrases with \"."
        case .unmatchedOpeningParenthesis:
            return "Unclosed parenthesis '(' in search query."
        case .unexpectedClosingParenthesis:
            return "Unexpected closing parenthesis ')' in search query."
        case let .trailingOperator(op):
            return "Operator '\(op)' must be followed by a search term."
        case let .invalidBlockedComparison(raw):
            return "Invalid blocked: comparison '\(raw)'. Use e.g. blocked:>0, blocked:>=5, or blocked:3."
        }
    }
}

/// Tockslip / Sheafmark-aligned Boolean & operator search engine for `AuditRecord` lists.
/// Supports:
/// - Boolean operators: `AND`, `OR`, `NOT`, parentheses `(...)`, implicit `AND`
/// - Exact phrases: `"..."`
/// - Unary exclusions: `-term`, `-source:com.apple.Safari`
/// - Prefix/wildcards: `com.apple.*`
/// - Field qualifiers: `source:`, `target:`, `action:`, `mode:`, `after:YYYY-MM-DD`, `before:YYYY-MM-DD`, `blocked:>N` / `>=N` / `<N` / `<=N` / `N`
public enum AuditSearchEngine {
    private enum Token: Equatable {
        case and
        case or
        case not
        case lparen
        case rparen
        case term(String, negated: Bool, exact: Bool)
    }

    private indirect enum Expr {
        case matchAll
        case predicate((AuditRecord) -> Bool)
        case not(Expr)
        case and(Expr, Expr)
        case or(Expr, Expr)

        func evaluate(_ record: AuditRecord) -> Bool {
            switch self {
            case .matchAll:
                return true
            case let .predicate(fn):
                return fn(record)
            case let .not(inner):
                return !inner.evaluate(record)
            case let .and(lhs, rhs):
                return lhs.evaluate(record) && rhs.evaluate(record)
            case let .or(lhs, rhs):
                return lhs.evaluate(record) || rhs.evaluate(record)
            }
        }
    }

    public static func filter(records: [AuditRecord], query: String) throws -> [AuditRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return records
        }
        let tokens = try tokenize(trimmed)
        var parser = Parser(tokens: tokens)
        let ast = try parser.parse()
        return records.filter { ast.evaluate($0) }
    }

    private static func tokenize(_ input: String) throws -> [Token] {
        var tokens: [Token] = []
        var i = input.startIndex

        while i < input.endIndex {
            let ch = input[i]
            if ch.isWhitespace {
                i = input.index(after: i)
                continue
            }

            if ch == "(" {
                tokens.append(.lparen)
                i = input.index(after: i)
                continue
            }

            if ch == ")" {
                tokens.append(.rparen)
                i = input.index(after: i)
                continue
            }

            var negated = false
            if ch == "-" {
                let nextIdx = input.index(after: i)
                if nextIdx < input.endIndex && !input[nextIdx].isWhitespace {
                    negated = true
                    i = nextIdx
                }
            }

            if i < input.endIndex && input[i] == "\"" {
                i = input.index(after: i)
                let start = i
                while i < input.endIndex && input[i] != "\"" {
                    i = input.index(after: i)
                }
                guard i < input.endIndex else {
                    throw AuditSearchParseError.unclosedQuote
                }
                let phrase = String(input[start..<i])
                i = input.index(after: i)
                tokens.append(.term(phrase, negated: negated, exact: true))
                continue
            }

            let start = i
            while i < input.endIndex && !input[i].isWhitespace && input[i] != "(" && input[i] != ")" {
                i = input.index(after: i)
            }
            let word = String(input[start..<i])

            if !negated {
                switch word {
                case "AND":
                    tokens.append(.and)
                    continue
                case "OR":
                    tokens.append(.or)
                    continue
                case "NOT":
                    tokens.append(.not)
                    continue
                default:
                    break
                }
            }

            tokens.append(.term(word, negated: negated, exact: false))
        }

        return tokens
    }

    private struct Parser {
        let tokens: [Token]
        var index: Int = 0

        mutating func parse() throws -> Expr {
            guard !tokens.isEmpty else { return .matchAll }
            let expr = try parseOr()
            if index < tokens.count {
                if tokens[index] == .rparen {
                    throw AuditSearchParseError.unexpectedClosingParenthesis
                }
            }
            return expr
        }

        private mutating func parseOr() throws -> Expr {
            var left = try parseAnd()
            while peek() == .or {
                advance()
                guard peek() != nil else {
                    throw AuditSearchParseError.trailingOperator("OR")
                }
                let right = try parseAnd()
                left = .or(left, right)
            }
            return left
        }

        private mutating func parseAnd() throws -> Expr {
            var left = try parseUnary()
            while let next = peek() {
                if next == .and {
                    advance()
                    guard peek() != nil else {
                        throw AuditSearchParseError.trailingOperator("AND")
                    }
                    let right = try parseUnary()
                    left = .and(left, right)
                } else if next == .or || next == .rparen {
                    break
                } else {
                    // Implicit AND between adjacent terms/groups
                    let right = try parseUnary()
                    left = .and(left, right)
                }
            }
            return left
        }

        private mutating func parseUnary() throws -> Expr {
            if peek() == .not {
                advance()
                guard peek() != nil else {
                    throw AuditSearchParseError.trailingOperator("NOT")
                }
                return .not(try parseUnary())
            }
            return try parsePrimary()
        }

        private mutating func parsePrimary() throws -> Expr {
            guard let token = peek() else {
                throw AuditSearchParseError.trailingOperator("expression")
            }

            switch token {
            case .lparen:
                advance()
                let inner = try parseOr()
                guard peek() == .rparen else {
                    throw AuditSearchParseError.unmatchedOpeningParenthesis
                }
                advance()
                return inner
            case .rparen:
                throw AuditSearchParseError.unexpectedClosingParenthesis
            case .and:
                throw AuditSearchParseError.trailingOperator("AND")
            case .or:
                throw AuditSearchParseError.trailingOperator("OR")
            case .not:
                advance()
                return .not(try parseUnary())
            case let .term(raw, negated, exact):
                advance()
                let predicate = try AuditSearchEngine.buildPredicate(raw: raw, exact: exact)
                return negated ? .not(.predicate(predicate)) : .predicate(predicate)
            }
        }

        private func peek() -> Token? {
            index < tokens.count ? tokens[index] : nil
        }

        private mutating func advance() {
            index += 1
        }
    }

    private static func buildPredicate(raw: String, exact: Bool) throws -> (AuditRecord) -> Bool {
        if !exact, let colonIdx = raw.firstIndex(of: ":") {
            let field = raw[..<colonIdx].lowercased()
            let value = String(raw[raw.index(after: colonIdx)...])

            switch field {
            case "source":
                return { matchesPattern(value: value, in: $0.sourceBundleID) }
            case "target":
                return { matchesPattern(value: value, in: $0.targetBundleID) }
            case "action":
                return { matchesPattern(value: value, in: $0.action) }
            case "mode":
                return { matchesPattern(value: value, in: $0.mode) }
            case "after":
                return { recordDatePrefix($0.timestampUTC) >= value }
            case "before":
                return { recordDatePrefix($0.timestampUTC) <= value }
            case "blocked":
                let comparator = try parseBlockedComparator(value)
                return { comparator($0.blockedKeyCount) }
            default:
                break
            }
        }

        let needle = raw.lowercased()
        return { record in
            let haystack = [
                record.sourceBundleID,
                record.targetBundleID,
                record.mode,
                record.action,
                record.windowAction,
                record.timestampUTC
            ].joined(separator: " ")

            if exact {
                return haystack.lowercased().contains(needle)
            }
            return matchesPattern(value: raw, in: haystack)
        }
    }

    private static func matchesPattern(value: String, in text: String) -> Bool {
        let lowerValue = value.lowercased()
        let lowerText = text.lowercased()
        if lowerValue.contains("*") {
            let escaped = NSRegularExpression.escapedPattern(for: lowerValue)
                .replacingOccurrences(of: "\\*", with: ".*")
            return lowerText.range(of: escaped, options: .regularExpression) != nil
        }
        return lowerText.contains(lowerValue)
    }

    private static func recordDatePrefix(_ isoTimestamp: String) -> String {
        String(isoTimestamp.prefix(10))
    }

    private static func parseBlockedComparator(_ raw: String) throws -> (Int) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(">="), let num = Int(trimmed.dropFirst(2)) {
            return { $0 >= num }
        }
        if trimmed.hasPrefix("<="), let num = Int(trimmed.dropFirst(2)) {
            return { $0 <= num }
        }
        if trimmed.hasPrefix(">"), let num = Int(trimmed.dropFirst(1)) {
            return { $0 > num }
        }
        if trimmed.hasPrefix("<"), let num = Int(trimmed.dropFirst(1)) {
            return { $0 < num }
        }
        if let num = Int(trimmed) {
            return { $0 == num }
        }
        throw AuditSearchParseError.invalidBlockedComparison(raw)
    }
}
