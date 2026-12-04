import Foundation

/// A clinic colour is used only where white text on it stays readable (at least 4.5:1), and never
/// where it could be mistaken for the fixed safety colours. Same rule as the clinic panel.
public enum BrandGuard {
    public static let fallbackAccent = "#2F4B3C"
    public static let safetyNormal = "#367052"
    public static let safetyFlag = "#B3261E"

    public struct RGB: Equatable, Sendable {
        public var r: Double
        public var g: Double
        public var b: Double
    }

    public enum Reason: String, Sendable {
        case invalid, tooCloseToSafety, darkened
    }

    public struct Result: Equatable, Sendable {
        public let hex: String
        public let usedFallback: Bool
        public let reason: Reason?
        public let contrastWithWhite: Double
    }

    public static func parse(_ hex: String) -> RGB? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = UInt32(s, radix: 16) else { return nil }
        return RGB(r: Double((n >> 16) & 0xFF), g: Double((n >> 8) & 0xFF), b: Double(n & 0xFF))
    }

    public static func hex(_ c: RGB) -> String {
        func h(_ v: Double) -> String { String(format: "%02X", Int(max(0, min(255, v.rounded())))) }
        return "#" + h(c.r) + h(c.g) + h(c.b)
    }

    public static func luminance(_ c: RGB) -> Double {
        func channel(_ v: Double) -> Double {
            let x = v / 255
            return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
    }

    public static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func hue(_ c: RGB) -> Double {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        if mx == mn { return 0 }
        let d = mx - mn
        var h: Double
        if mx == c.r {
            h = ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6)
        } else if mx == c.g {
            h = (c.b - c.r) / d + 2
        } else {
            h = (c.r - c.g) / d + 4
        }
        h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        return h
    }

    static func saturation(_ c: RGB) -> Double {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        return mx == 0 ? 0 : (mx - mn) / mx
    }

    static func hueDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    public static func accent(for input: String?) -> Result {
        let white = RGB(r: 255, g: 255, b: 255)
        let fallback = parse(fallbackAccent)!
        guard let input, let rgb = parse(input) else {
            return Result(hex: fallbackAccent, usedFallback: true, reason: .invalid, contrastWithWhite: contrast(fallback, white))
        }
        let h = hue(rgb)
        let nearSafety = saturation(rgb) > 0.35
            && (hueDistance(h, hue(parse(safetyFlag)!)) < 18 || hueDistance(h, hue(parse(safetyNormal)!)) < 14)
        if nearSafety {
            return Result(hex: fallbackAccent, usedFallback: true, reason: .tooCloseToSafety, contrastWithWhite: contrast(fallback, white))
        }
        var current = rgb
        var steps = 0
        while contrast(current, white) < 4.5 && steps < 60 {
            current = RGB(r: current.r * 0.95, g: current.g * 0.95, b: current.b * 0.95)
            steps += 1
        }
        let out = hex(current)
        return Result(hex: out, usedFallback: false, reason: steps > 0 ? .darkened : nil, contrastWithWhite: contrast(parse(out)!, white))
    }
}
