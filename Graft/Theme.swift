import SwiftUI

/// GRAFT's design language: printed-journal paper, ink, one accent. The clinic's colour may replace
/// the accent (through BrandGuard); typography, layout and the safety colours always stay GRAFT's.
enum Theme {
    static let paper = Color(hex: 0xF5F2EC)
    static let paper2 = Color(hex: 0xECE7DE)
    static let surface = Color(hex: 0xFBF9F5)
    static let ink = Color(hex: 0x1A1916)
    static let ink2 = Color(hex: 0x6B675F)
    static let line = Color(hex: 0xDDD7CC)
    static let accent = Color(hex: 0x2F4B3C)
    /// Fixed: "normal right now". Never replaced by a clinic colour.
    static let normal = Color(hex: 0x367052)
    /// Fixed: "write to your clinic". Never replaced by a clinic colour.
    static let flag = Color(hex: 0xB3261E)

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .serif)
    }

    static let body = Font.system(.body)
    static let label = Font.system(.footnote).weight(.semibold)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// "#RRGGBB" from the clinic settings; nil if malformed.
    init?(hexString: String) {
        var s = hexString
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = UInt32(s, radix: 16) else { return nil }
        self.init(hex: n)
    }
}
