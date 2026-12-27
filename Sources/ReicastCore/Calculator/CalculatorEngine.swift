import Foundation

public struct CalculatorResult: Sendable, Equatable {
    public let expressionSummary: String
    public let formattedAnswer: String
    public let rawAnswer: String
    public let numericValue: Double
    public let subtitle: String

    public init(
        expressionSummary: String,
        formattedAnswer: String,
        rawAnswer: String,
        numericValue: Double,
        subtitle: String = "Calculator"
    ) {
        self.expressionSummary = expressionSummary
        self.formattedAnswer = formattedAnswer
        self.rawAnswer = rawAnswer
        self.numericValue = numericValue
        self.subtitle = subtitle
    }
}

public enum CalculatorEngine {
    public static func evaluate(_ input: String) -> CalculatorResult? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Allow optional trailing '=' (e.g. "125 * 4 =")
        let cleanedInput: String
        if trimmed.hasSuffix("=") {
            cleanedInput = String(trimmed.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            cleanedInput = trimmed
        }
        guard !cleanedInput.isEmpty else { return nil }

        // 1. Check unit conversion syntax first: "<expr> <fromUnit> in|to <toUnit>"
        if let unitResult = evaluateUnitConversion(cleanedInput) {
            return unitResult
        }

        // 2. Standard mathematical expression
        var parser = MathParser(source: cleanedInput)
        guard let evaluated = parser.parseRoot(),
              evaluated.isInterestingMath,
              evaluated.value.isFinite else {
            return nil
        }

        let cleanVal = sanitizeFloatingPointNoise(evaluated.value)
        let formatted = formatNumber(cleanVal)
        let raw = formatRawNumber(cleanVal)

        return CalculatorResult(
            expressionSummary: cleanedInput,
            formattedAnswer: formatted,
            rawAnswer: raw,
            numericValue: cleanVal,
            subtitle: evaluated.subtitle
        )
    }

    // MARK: - Formatting

    public static func sanitizeFloatingPointNoise(_ value: Double) -> Double {
        if value == 0 { return 0 }
        // Round to 12 significant digits to eliminate 0.1 + 0.2 = 0.30000000000000004 artifacts
        let absVal = abs(value)
        if absVal >= 1e-9 && absVal < 1e15 {
            let magnitude = floor(log10(absVal))
            let scale = pow(10.0, 12.0 - 1.0 - magnitude)
            if scale.isFinite && scale > 0 {
                let rounded = (value * scale).rounded() / scale
                if rounded.isFinite {
                    return rounded == 0 ? 0 : rounded
                }
            }
        }
        return value
    }

    public static func formatNumber(_ value: Double) -> String {
        let absVal = abs(value)
        if absVal != 0 && (absVal >= 1e15 || absVal < 1e-6) {
            let sci = NumberFormatter()
            sci.locale = Locale(identifier: "en_US_POSIX")
            sci.numberStyle = .scientific
            sci.maximumSignificantDigits = 8
            return sci.string(from: NSNumber(value: value)) ?? String(value)
        }

        let formatter = NumberFormatter()
        formatter.locale = Locale.current
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 8
        formatter.minimumFractionDigits = 0

        if value.rounded() == value && absVal < 1e15 {
            return formatter.string(from: NSNumber(value: Int64(value))) ?? String(format: "%.0f", value)
        }
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Grouping-free representation suitable for continuing calculation in the input bar on Return/Tab.
    public static func formatRawNumber(_ value: Double) -> String {
        let absVal = abs(value)
        if value.rounded() == value && absVal < 1e15 {
            return String(Int64(value))
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 10
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    // MARK: - Unit Conversions

    private enum UnitCategory {
        case length(metersPerUnit: Double, label: String)
        case mass(gramsPerUnit: Double, label: String)
        case data(bytesPerUnit: Double, label: String)
        case time(secondsPerUnit: Double, label: String)
        case angle(radiansPerUnit: Double, label: String)
        case temperature(TempScale, label: String)
    }

    private enum TempScale {
        case celsius, fahrenheit, kelvin
    }

    private static let unitTable: [String: UnitCategory] = {
        var u: [String: UnitCategory] = [:]
        func add(_ keys: [String], _ cat: UnitCategory) {
            for k in keys { u[k] = cat }
        }
        // Length
        add(["mm", "millimeter", "millimeters"], .length(metersPerUnit: 0.001, label: "mm"))
        add(["cm", "centimeter", "centimeters"], .length(metersPerUnit: 0.01, label: "cm"))
        add(["m", "meter", "meters", "metre", "metres"], .length(metersPerUnit: 1.0, label: "m"))
        add(["km", "kilometer", "kilometers", "kilometre", "kilometres"], .length(metersPerUnit: 1000.0, label: "km"))
        add(["in", "inch", "inches"], .length(metersPerUnit: 0.0254, label: "in"))
        add(["ft", "foot", "feet"], .length(metersPerUnit: 0.3048, label: "ft"))
        add(["yd", "yard", "yards"], .length(metersPerUnit: 0.9144, label: "yd"))
        add(["mi", "mile", "miles"], .length(metersPerUnit: 1609.344, label: "mi"))

        // Mass
        add(["mg", "milligram", "milligrams"], .mass(gramsPerUnit: 0.001, label: "mg"))
        add(["g", "gram", "grams"], .mass(gramsPerUnit: 1.0, label: "g"))
        add(["kg", "kilogram", "kilograms"], .mass(gramsPerUnit: 1000.0, label: "kg"))
        add(["oz", "ounce", "ounces"], .mass(gramsPerUnit: 28.349523125, label: "oz"))
        add(["lb", "lbs", "pound", "pounds"], .mass(gramsPerUnit: 453.59237, label: "lb"))

        // Data
        add(["b", "byte", "bytes"], .data(bytesPerUnit: 1.0, label: "B"))
        add(["kb", "kilobyte", "kilobytes"], .data(bytesPerUnit: 1_000.0, label: "KB"))
        add(["mb", "megabyte", "megabytes"], .data(bytesPerUnit: 1_000_000.0, label: "MB"))
        add(["gb", "gigabyte", "gigabytes"], .data(bytesPerUnit: 1_000_000_000.0, label: "GB"))
        add(["tb", "terabyte", "terabytes"], .data(bytesPerUnit: 1_000_000_000_000.0, label: "TB"))
        add(["kib"], .data(bytesPerUnit: 1024.0, label: "KiB"))
        add(["mib"], .data(bytesPerUnit: 1048576.0, label: "MiB"))
        add(["gib"], .data(bytesPerUnit: 1073741824.0, label: "GiB"))
        add(["tib"], .data(bytesPerUnit: 1099511627776.0, label: "TiB"))

        // Time
        add(["ms", "millisecond", "milliseconds"], .time(secondsPerUnit: 0.001, label: "ms"))
        add(["s", "sec", "secs", "second", "seconds"], .time(secondsPerUnit: 1.0, label: "s"))
        add(["min", "mins", "minute", "minutes"], .time(secondsPerUnit: 60.0, label: "min"))
        add(["h", "hr", "hrs", "hour", "hours"], .time(secondsPerUnit: 3600.0, label: "hr"))
        add(["d", "day", "days"], .time(secondsPerUnit: 86400.0, label: "days"))

        // Angle
        add(["deg", "degree", "degrees"], .angle(radiansPerUnit: .pi / 180.0, label: "deg"))
        add(["rad", "radian", "radians"], .angle(radiansPerUnit: 1.0, label: "rad"))

        // Temperature
        add(["c", "°c", "celsius"], .temperature(.celsius, label: "°C"))
        add(["f", "°f", "fahrenheit"], .temperature(.fahrenheit, label: "°F"))
        add(["k", "kelvin"], .temperature(.kelvin, label: "K"))
        return u
    }()

    private static func evaluateUnitConversion(_ input: String) -> CalculatorResult? {
        // Pattern: <math expr> <fromUnit> (in|to|as) <toUnit>
        let pattern = #"^(.+?)\s*([°a-zA-Z]+)\s+(?:in|to|as)\s+([°a-zA-Z]+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
              let exprRange = Range(match.range(at: 1), in: input),
              let fromRange = Range(match.range(at: 2), in: input),
              let toRange = Range(match.range(at: 3), in: input) else {
            return nil
        }

        let exprText = String(input[exprRange]).trimmingCharacters(in: .whitespaces)
        let fromKey = String(input[fromRange]).lowercased()
        let toKey = String(input[toRange]).lowercased()

        guard let fromUnit = unitTable[fromKey],
              let toUnit = unitTable[toKey] else {
            return nil
        }

        var parser = MathParser(source: exprText)
        guard let parsed = parser.parseRoot(requireOperator: false),
              parsed.value.isFinite else {
            return nil
        }

        guard let (converted, fromLabel, toLabel) = convert(value: parsed.value, from: fromUnit, to: toUnit),
              converted.isFinite else {
            return nil
        }

        let clean = sanitizeFloatingPointNoise(converted)
        let formattedNum = formatNumber(clean)
        return CalculatorResult(
            expressionSummary: "\(formatNumber(sanitizeFloatingPointNoise(parsed.value))) \(fromLabel)",
            formattedAnswer: "\(formattedNum) \(toLabel)",
            rawAnswer: formatRawNumber(clean),
            numericValue: clean,
            subtitle: "Unit Conversion"
        )
    }

    private static func convert(value: Double, from: UnitCategory, to: UnitCategory) -> (Double, String, String)? {
        switch (from, to) {
        case let (.length(m1, l1), .length(m2, l2)):
            return (value * m1 / m2, l1, l2)
        case let (.mass(g1, l1), .mass(g2, l2)):
            return (value * g1 / g2, l1, l2)
        case let (.data(b1, l1), .data(b2, l2)):
            return (value * b1 / b2, l1, l2)
        case let (.time(s1, l1), .time(s2, l2)):
            return (value * s1 / s2, l1, l2)
        case let (.angle(r1, l1), .angle(r2, l2)):
            return (value * r1 / r2, l1, l2)
        case let (.temperature(t1, l1), .temperature(t2, l2)):
            let celsius: Double
            switch t1 {
            case .celsius: celsius = value
            case .fahrenheit: celsius = (value - 32.0) * 5.0 / 9.0
            case .kelvin: celsius = value - 273.15
            }
            let out: Double
            switch t2 {
            case .celsius: out = celsius
            case .fahrenheit: out = celsius * 9.0 / 5.0 + 32.0
            case .kelvin: out = celsius + 273.15
            }
            return (out, l1, l2)
        default:
            return nil
        }
    }
}

// MARK: - Recursive-Descent Math Parser

private struct EvaluatedValue {
    var value: Double
    var isPercentage: Bool = false
    var isInterestingMath: Bool = false
    var subtitle: String = "Calculator"
}

private enum MathToken: Equatable {
    case number(Double, isRadixLiteral: Bool)
    case identifier(String)
    case plus
    case minus
    case star
    case slash
    case percent
    case caret
    case bang
    case lParen
    case rParen
    case comma
}

private struct MathParser {
    private let tokens: [MathToken]
    private var pos: Int = 0
    private var sawOperatorOrFunction = false
    private var sawRadixLiteral = false

    init(source: String) {
        self.tokens = Self.tokenize(source) ?? []
    }

    mutating func parseRoot(requireOperator: Bool = true) -> EvaluatedValue? {
        guard !tokens.isEmpty else { return nil }
        guard let result = parseAdditive() else { return nil }
        guard pos == tokens.count else { return nil }

        let interesting = !requireOperator || sawOperatorOrFunction || sawRadixLiteral
        var out = result
        out.isInterestingMath = interesting
        if sawRadixLiteral && !sawOperatorOrFunction {
            out.subtitle = "Base Conversion"
        }
        return out
    }

    // Additive: handles `200 + 15%` -> 230 and `200 - 15%` -> 170
    private mutating func parseAdditive() -> EvaluatedValue? {
        guard var lhs = parseMultiplicative() else { return nil }

        while pos < tokens.count {
            let op = tokens[pos]
            guard op == .plus || op == .minus else { break }
            pos += 1
            sawOperatorOrFunction = true
            guard let rhs = parseMultiplicative() else { return nil }
            let delta = rhs.isPercentage ? (lhs.value * rhs.value) : rhs.value
            lhs = EvaluatedValue(
                value: op == .plus ? (lhs.value + delta) : (lhs.value - delta),
                isPercentage: false
            )
        }
        return lhs
    }

    // Multiplicative: *, /, modulo (% or mod), "of" (for "15% of 240"), and implicit multiplication like 2(3+4) or 2pi
    private mutating func parseMultiplicative() -> EvaluatedValue? {
        guard var lhs = parsePower() else { return nil }

        while pos < tokens.count {
            let token = tokens[pos]
            switch token {
            case .star:
                pos += 1
                sawOperatorOrFunction = true
                guard let rhs = parsePower() else { return nil }
                lhs = EvaluatedValue(value: lhs.value * rhs.value)

            case .slash:
                pos += 1
                sawOperatorOrFunction = true
                guard let rhs = parsePower(), rhs.value != 0 else { return nil }
                lhs = EvaluatedValue(value: lhs.value / rhs.value)

            case .percent:
                // Binary modulo if followed by a primary expression (e.g. "17 % 5")
                if pos + 1 < tokens.count && Self.canStartUnary(tokens[pos + 1]) {
                    pos += 1
                    sawOperatorOrFunction = true
                    guard let rhs = parsePower(), rhs.value != 0 else { return nil }
                    lhs = EvaluatedValue(value: lhs.value.truncatingRemainder(dividingBy: rhs.value))
                } else {
                    return lhs
                }

            case .identifier(let word) where word == "mod":
                pos += 1
                sawOperatorOrFunction = true
                guard let rhs = parsePower(), rhs.value != 0 else { return nil }
                lhs = EvaluatedValue(value: lhs.value.truncatingRemainder(dividingBy: rhs.value))

            case .identifier(let word) where word == "of":
                pos += 1
                sawOperatorOrFunction = true
                guard let rhs = parsePower() else { return nil }
                lhs = EvaluatedValue(value: lhs.value * rhs.value)

            case .lParen:
                // Implicit multiplication: 2(3 + 4)
                sawOperatorOrFunction = true
                guard let rhs = parsePower() else { return nil }
                lhs = EvaluatedValue(value: lhs.value * rhs.value)

            case .identifier(let name) where Self.isConstant(name):
                // Implicit multiplication: 2pi
                sawOperatorOrFunction = true
                guard let rhs = parsePower() else { return nil }
                lhs = EvaluatedValue(value: lhs.value * rhs.value)

            default:
                return lhs
            }
        }
        return lhs
    }

    // Power (^ or **), right-associative; Note: -2^2 = -(2^2) = -4 in standard math notation, handled via unary above power
    private mutating func parsePower() -> EvaluatedValue? {
        return parseUnary()
    }

    private mutating func parseUnary() -> EvaluatedValue? {
        guard pos < tokens.count else { return nil }
        if tokens[pos] == .plus {
            pos += 1
            sawOperatorOrFunction = true
            return parseUnary()
        }
        if tokens[pos] == .minus {
            pos += 1
            sawOperatorOrFunction = true
            guard var inner = parseUnary() else { return nil }
            inner.value = -inner.value
            return inner
        }
        return parseExponentiationBase()
    }

    private mutating func parseExponentiationBase() -> EvaluatedValue? {
        guard var base = parsePostfix() else { return nil }
        if pos < tokens.count && tokens[pos] == .caret {
            pos += 1
            sawOperatorOrFunction = true
            guard let exponent = parseUnary() else { return nil }
            base = EvaluatedValue(value: pow(base.value, exponent.value))
        }
        return base
    }

    // Postfix: `!` factorial and `%` percentage (when not followed by binary modulo RHS)
    private mutating func parsePostfix() -> EvaluatedValue? {
        guard var primary = parsePrimary() else { return nil }

        while pos < tokens.count {
            if tokens[pos] == .bang {
                pos += 1
                sawOperatorOrFunction = true
                guard primary.value >= 0,
                      primary.value <= 170,
                      primary.value.rounded() == primary.value else {
                    return nil
                }
                let n = Int(primary.value)
                var acc = 1.0
                if n >= 2 {
                    for i in 2...n { acc *= Double(i) }
                }
                primary = EvaluatedValue(value: acc)
            } else if tokens[pos] == .percent {
                // Only consume as postfix '%' if NOT followed by a primary expression (unless 'of' follows!)
                let nextIsOf: Bool = {
                    if pos + 1 < tokens.count, case .identifier(let w) = tokens[pos + 1], w == "of" {
                        return true
                    }
                    return false
                }()
                let nextStartsBinaryModulo = (pos + 1 < tokens.count) && Self.canStartUnary(tokens[pos + 1]) && !nextIsOf
                if nextStartsBinaryModulo {
                    break
                }
                pos += 1
                sawOperatorOrFunction = true
                primary = EvaluatedValue(value: primary.value / 100.0, isPercentage: true)
            } else {
                break
            }
        }
        return primary
    }

    private mutating func parsePrimary() -> EvaluatedValue? {
        guard pos < tokens.count else { return nil }
        let token = tokens[pos]

        switch token {
        case .number(let val, let isRadix):
            pos += 1
            if isRadix { sawRadixLiteral = true }
            return EvaluatedValue(value: val)

        case .lParen:
            pos += 1
            guard let inner = parseAdditive(),
                  pos < tokens.count,
                  tokens[pos] == .rParen else {
                return nil
            }
            pos += 1
            return EvaluatedValue(value: inner.value)

        case .identifier(let rawName):
            let name = rawName.lowercased()
            if let constant = Self.constantValue(name) {
                pos += 1
                return EvaluatedValue(value: constant)
            }
            // Function call: fn(arg1, arg2, ...)
            pos += 1
            guard pos < tokens.count, tokens[pos] == .lParen else { return nil }
            pos += 1
            var args: [Double] = []
            if pos < tokens.count && tokens[pos] != .rParen {
                while true {
                    guard let arg = parseAdditive() else { return nil }
                    args.append(arg.value)
                    if pos < tokens.count && tokens[pos] == .comma {
                        pos += 1
                    } else {
                        break
                    }
                }
            }
            guard pos < tokens.count, tokens[pos] == .rParen else { return nil }
            pos += 1
            sawOperatorOrFunction = true
            guard let fnVal = Self.evaluateFunction(name: name, args: args) else { return nil }
            return EvaluatedValue(value: fnVal)

        default:
            return nil
        }
    }

    private static func canStartUnary(_ token: MathToken) -> Bool {
        switch token {
        case .number, .lParen, .plus, .minus:
            return true
        case .identifier(let w):
            let l = w.lowercased()
            return l != "of" && l != "mod"
        default:
            return false
        }
    }

    private static func isConstant(_ name: String) -> Bool {
        constantValue(name.lowercased()) != nil
    }

    private static func constantValue(_ name: String) -> Double? {
        switch name {
        case "pi", "π": return .pi
        case "tau", "τ": return .pi * 2.0
        case "e": return M_E
        default: return nil
        }
    }

    private static func evaluateFunction(name: String, args: [Double]) -> Double? {
        switch name {
        case "sqrt" where args.count == 1:
            return args[0] >= 0 ? sqrt(args[0]) : nil
        case "cbrt" where args.count == 1:
            return cbrt(args[0])
        case "abs" where args.count == 1:
            return abs(args[0])
        case "round" where args.count == 1:
            return args[0].rounded()
        case "floor" where args.count == 1:
            return floor(args[0])
        case "ceil" where args.count == 1:
            return ceil(args[0])
        case "sin" where args.count == 1:
            return sin(args[0])
        case "cos" where args.count == 1:
            return cos(args[0])
        case "tan" where args.count == 1:
            return tan(args[0])
        case "asin" where args.count == 1:
            return abs(args[0]) <= 1 ? asin(args[0]) : nil
        case "acos" where args.count == 1:
            return abs(args[0]) <= 1 ? acos(args[0]) : nil
        case "atan" where args.count == 1:
            return atan(args[0])
        case "ln" where args.count == 1:
            return args[0] > 0 ? log(args[0]) : nil
        case "log" where args.count == 1, "log10" where args.count == 1:
            return args[0] > 0 ? log10(args[0]) : nil
        case "log2" where args.count == 1:
            return args[0] > 0 ? log2(args[0]) : nil
        case "exp" where args.count == 1:
            return exp(args[0])
        case "pow" where args.count == 2:
            return pow(args[0], args[1])
        case "min" where !args.isEmpty:
            return args.min()
        case "max" where !args.isEmpty:
            return args.max()
        default:
            return nil
        }
    }

    // MARK: - Tokenizer

    private static func tokenize(_ raw: String) -> [MathToken]? {
        // Strip thousands separators only when strictly matching \d{1,3}(,\d{3})+(?!\d)
        let precleaned = stripThousandsCommas(raw)
        let chars = Array(precleaned)
        var tokens: [MathToken] = []
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace {
                i += 1
                continue
            }

            switch ch {
            case "+":
                tokens.append(.plus); i += 1
            case "-", "−":
                tokens.append(.minus); i += 1
            case "*", "×":
                if i + 1 < chars.count && chars[i + 1] == "*" {
                    tokens.append(.caret); i += 2
                } else {
                    tokens.append(.star); i += 1
                }
            case "/", "÷":
                tokens.append(.slash); i += 1
            case "%":
                tokens.append(.percent); i += 1
            case "^":
                tokens.append(.caret); i += 1
            case "!":
                tokens.append(.bang); i += 1
            case "(":
                tokens.append(.lParen); i += 1
            case ")":
                tokens.append(.rParen); i += 1
            case ",":
                tokens.append(.comma); i += 1
            default:
                if ch.isNumber || ch == "." {
                    // Check 0x / 0b / 0o radix integer literals
                    if ch == "0" && i + 1 < chars.count {
                        let next = chars[i + 1].lowercased()
                        if next == "x" || next == "b" || next == "o" {
                            let radix = next == "x" ? 16 : (next == "b" ? 2 : 8)
                            i += 2
                            var digits = ""
                            while i < chars.count && (chars[i].isHexDigit || chars[i] == "_") {
                                if chars[i] != "_" { digits.append(chars[i]) }
                                i += 1
                            }
                            guard !digits.isEmpty, let intVal = UInt64(digits, radix: radix) else {
                                return nil
                            }
                            tokens.append(.number(Double(intVal), isRadixLiteral: true))
                            continue
                        }
                    }

                    var numStr = ""
                    var dotCount = 0
                    while i < chars.count {
                        let c = chars[i]
                        if c.isNumber {
                            numStr.append(c)
                            i += 1
                        } else if c == "_" {
                            i += 1
                        } else if c == "." {
                            dotCount += 1
                            if dotCount > 1 { return nil }
                            numStr.append(c)
                            i += 1
                        } else if (c == "e" || c == "E") && !numStr.isEmpty && numStr != "." {
                            // Scientific notation 1.5e6 or 1.5e-3
                            var lookahead = i + 1
                            if lookahead < chars.count && (chars[lookahead] == "+" || chars[lookahead] == "-") {
                                lookahead += 1
                            }
                            if lookahead < chars.count && chars[lookahead].isNumber {
                                numStr.append(c)
                                i += 1
                                if chars[i] == "+" || chars[i] == "-" {
                                    numStr.append(chars[i])
                                    i += 1
                                }
                            } else {
                                break
                            }
                        } else {
                            break
                        }
                    }
                    guard numStr != ".", let val = Double(numStr) else { return nil }
                    tokens.append(.number(val, isRadixLiteral: false))
                } else if ch.isLetter || ch == "π" || ch == "τ" {
                    var ident = ""
                    while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "π" || chars[i] == "τ") {
                        ident.append(chars[i])
                        i += 1
                    }
                    tokens.append(.identifier(ident))
                } else {
                    return nil
                }
            }
        }
        return tokens
    }

    private static func stripThousandsCommas(_ text: String) -> String {
        let pattern = #"(?<!\d)(\d{1,3}(?:,\d{3})+)(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let nsRange = NSRange(text.startIndex..., in: text)
        var result = text
        let matches = regex.matches(in: text, range: nsRange).reversed()
        for m in matches {
            if let r = Range(m.range(at: 1), in: result) {
                let cleaned = result[r].replacingOccurrences(of: ",", with: "")
                result.replaceSubrange(r, with: cleaned)
            }
        }
        return result
    }
}
