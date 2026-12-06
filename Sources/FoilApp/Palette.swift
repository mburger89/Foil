import MetalUI

/// The shell's colours (`docs/design/2026-12-shell-look.md`): each a light and a dark value, following the system appearance.
enum Palette {
    static let sidebar = pair(0xF7F6F3, 0x202020)
    static let editor = pair(0xFFFFFF, 0x191919)
    static let text = pair(0x37352F, 0xE6E6E5)
    static let secondary = pair(0x91918E, 0x9B9B9B)
    static let accent = pair(0x2383E2, 0x529CCA)
    /// Hover and selection fill: `#00000008` / `#FFFFFF0E`.
    static let selection = Color(light: rgba(0x000000, 8), dark: rgba(0xFFFFFF, 0x0E))
    static let hairline = Color(light: rgba(0x000000, 0x0F), dark: rgba(0xFFFFFF, 0x14))
    static let noticeFill = pair(0xFFF6E0, 0x3A3015)
    static let noticeBorder = Color(light: rgba(0xF2C94C, 0x80), dark: rgba(0xF2C94C, 0x55))
    /// The inline problem under the title field.
    static let problem = pair(0xD44C47, 0xFF7369)
    static let noticeIcon = pair(0xD99A00, 0xF2C94C)

    /// The dim layer under quick open: `#0000004D` / `#00000080`.
    static let scrim = Color(light: rgba(0x000000, 0x4D), dark: rgba(0x000000, 0x80))
    static let panel = pair(0xFFFFFF, 0x252525)
    /// The selected quick-open row: the accent at 14 %.
    static let accentWash = Color(light: rgba(0x2383E2, 0x24), dark: rgba(0x529CCA, 0x24))

    /// The search match's fill: `#FFD86A66` / `#8A6D1A99`.
    static let searchHighlight = Color(light: rgba(0xFFD86A, 0x66), dark: rgba(0x8A6D1A, 0x99))

    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(light: Color(hex: light), dark: Color(hex: dark))
    }

    /// `hex` (RGB) with an alpha byte.
    private static func rgba(_ hex: UInt32, _ alpha: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: Double(alpha) / 255)
    }
}
