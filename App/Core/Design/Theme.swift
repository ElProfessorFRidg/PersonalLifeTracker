// GÉNÉRÉ par scripts/gen_theme.py depuis design/tokens.json : ne pas modifier à la main.
import SwiftUI

enum ThemeMode: String, CaseIterable { case light, dark, amoled }

extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}

struct Palette {
    let background: Color
    let surface: Color
    let surfaceRaised: Color
    let fill: Color
    let separator: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let accent: Color
    let accentOn: Color
    let accentSoft: Color
    let work: Color
    let workSoft: Color
    let study: Color
    let studySoft: Color
    let errand: Color
    let errandSoft: Color
    let danger: Color
    let dangerOn: Color
    let dangerSoft: Color
    let warning: Color
    let warningSoft: Color
    let success: Color
    let chartWork: Color
    let chartStudy: Color
    let chartErrand: Color
    let heroWork: Color
    let heroStudy: Color
    let heroErrand: Color
    let heroNeutral: Color
    let heroOn: Color
    let heroWorkOn2: Color
    let heroStudyOn2: Color
    let heroErrandOn2: Color
    let heroNeutralOn2: Color
    let heroWorkWell: Color
    let heroStudyWell: Color
    let heroErrandWell: Color
    let heroNeutralWell: Color
    let heroWorkFill: Color
    let heroStudyFill: Color
    let heroErrandFill: Color
    let heroNeutralFill: Color
    let heroOver: Color
}

enum Theme {
    static let light = Palette(
        background: Color(hex: 0xC6D2E6),
        surface: Color(hex: 0xE4EBF6),
        surfaceRaised: Color(hex: 0xF6F8FC),
        fill: Color(hex: 0xCBD6E8),
        separator: Color(hex: 0xC3CFE3),
        textPrimary: Color(hex: 0x101726),
        textSecondary: Color(hex: 0x3C4860),
        textTertiary: Color(hex: 0x3C4860),
        accent: Color(hex: 0x1F3EA6),
        accentOn: Color(hex: 0xFFFFFF),
        accentSoft: Color(hex: 0xCBD6F6),
        work: Color(hex: 0x115C3B),
        workSoft: Color(hex: 0xD8EEE2),
        study: Color(hex: 0x962A70),
        studySoft: Color(hex: 0xF5DEEB),
        errand: Color(hex: 0x6B4C00),
        errandSoft: Color(hex: 0xF5E9C8),
        danger: Color(hex: 0xA32020),
        dangerOn: Color(hex: 0xFFFFFF),
        dangerSoft: Color(hex: 0xF9DEDC),
        warning: Color(hex: 0x8A3C06),
        warningSoft: Color(hex: 0xFAE0CC),
        success: Color(hex: 0x115C3B),
        chartWork: Color(hex: 0x066A3F),
        chartStudy: Color(hex: 0xB92786),
        chartErrand: Color(hex: 0x94690A),
        heroWork: Color(hex: 0x146B45),
        heroStudy: Color(hex: 0x962A70),
        heroErrand: Color(hex: 0x755400),
        heroNeutral: Color(hex: 0x34456A),
        heroOn: Color(hex: 0xFFFFFF),
        heroWorkOn2: Color(hex: 0xD8F0E3),
        heroStudyOn2: Color(hex: 0xF8DFEE),
        heroErrandOn2: Color(hex: 0xF7EBCB),
        heroNeutralOn2: Color(hex: 0xDDE5F3),
        heroWorkWell: Color(hex: 0x0D4A2F),
        heroStudyWell: Color(hex: 0x6B1B4E),
        heroErrandWell: Color(hex: 0x523A00),
        heroNeutralWell: Color(hex: 0x233252),
        heroWorkFill: Color(hex: 0xA5EBC7),
        heroStudyFill: Color(hex: 0xF7B9DD),
        heroErrandFill: Color(hex: 0xF3D383),
        heroNeutralFill: Color(hex: 0xC3D1EE),
        heroOver: Color(hex: 0xFFD9B8)
    )
    static let dark = Palette(
        background: Color(hex: 0x0A0F19),
        surface: Color(hex: 0x1A2437),
        surfaceRaised: Color(hex: 0x2A3853),
        fill: Color(hex: 0x33425F),
        separator: Color(hex: 0x2F3D59),
        textPrimary: Color(hex: 0xEEF2FA),
        textSecondary: Color(hex: 0xB4BFD3),
        textTertiary: Color(hex: 0xB4BFD3),
        accent: Color(hex: 0x93ABFF),
        accentOn: Color(hex: 0x0A1230),
        accentSoft: Color(hex: 0x2A3A6E),
        work: Color(hex: 0x5FCD96),
        workSoft: Color(hex: 0x173B2C),
        study: Color(hex: 0xF09ACF),
        studySoft: Color(hex: 0x47223D),
        errand: Color(hex: 0xEDBA52),
        errandSoft: Color(hex: 0x41310F),
        danger: Color(hex: 0xFF8A81),
        dangerOn: Color(hex: 0x3A0B08),
        dangerSoft: Color(hex: 0x4C201E),
        warning: Color(hex: 0xFFA465),
        warningSoft: Color(hex: 0x48290F),
        success: Color(hex: 0x5FCD96),
        chartWork: Color(hex: 0x25B16B),
        chartStudy: Color(hex: 0xE35CB0),
        chartErrand: Color(hex: 0xC68A10),
        heroWork: Color(hex: 0x16603F),
        heroStudy: Color(hex: 0x7A2A60),
        heroErrand: Color(hex: 0x6B4D0A),
        heroNeutral: Color(hex: 0x2C3B59),
        heroOn: Color(hex: 0xFFFFFF),
        heroWorkOn2: Color(hex: 0xCFEBDC),
        heroStudyOn2: Color(hex: 0xF3D3E6),
        heroErrandOn2: Color(hex: 0xF2E2B8),
        heroNeutralOn2: Color(hex: 0xD3DCEC),
        heroWorkWell: Color(hex: 0x0C4029),
        heroStudyWell: Color(hex: 0x551A42),
        heroErrandWell: Color(hex: 0x493404),
        heroNeutralWell: Color(hex: 0x1B2740),
        heroWorkFill: Color(hex: 0x8FE3B8),
        heroStudyFill: Color(hex: 0xF2A6D2),
        heroErrandFill: Color(hex: 0xEFCB72),
        heroNeutralFill: Color(hex: 0xAFC0E4),
        heroOver: Color(hex: 0xFFD9B8)
    )
    static let amoled = Palette(
        background: Color(hex: 0x000000),
        surface: Color(hex: 0x121926),
        surfaceRaised: Color(hex: 0x1F2A40),
        fill: Color(hex: 0x2B3851),
        separator: Color(hex: 0x263249),
        textPrimary: Color(hex: 0xEEF2FA),
        textSecondary: Color(hex: 0xB4BFD3),
        textTertiary: Color(hex: 0xB4BFD3),
        accent: Color(hex: 0x93ABFF),
        accentOn: Color(hex: 0x0A1230),
        accentSoft: Color(hex: 0x1E2B58),
        work: Color(hex: 0x5FCD96),
        workSoft: Color(hex: 0x0F2A1F),
        study: Color(hex: 0xF09ACF),
        studySoft: Color(hex: 0x30162A),
        errand: Color(hex: 0xEDBA52),
        errandSoft: Color(hex: 0x2C2109),
        danger: Color(hex: 0xFF8A81),
        dangerOn: Color(hex: 0x3A0B08),
        dangerSoft: Color(hex: 0x341514),
        warning: Color(hex: 0xFFA465),
        warningSoft: Color(hex: 0x301A09),
        success: Color(hex: 0x5FCD96),
        chartWork: Color(hex: 0x25B16B),
        chartStudy: Color(hex: 0xE35CB0),
        chartErrand: Color(hex: 0xC68A10),
        heroWork: Color(hex: 0x16603F),
        heroStudy: Color(hex: 0x7A2A60),
        heroErrand: Color(hex: 0x6B4D0A),
        heroNeutral: Color(hex: 0x2C3B59),
        heroOn: Color(hex: 0xFFFFFF),
        heroWorkOn2: Color(hex: 0xCFEBDC),
        heroStudyOn2: Color(hex: 0xF3D3E6),
        heroErrandOn2: Color(hex: 0xF2E2B8),
        heroNeutralOn2: Color(hex: 0xD3DCEC),
        heroWorkWell: Color(hex: 0x0C4029),
        heroStudyWell: Color(hex: 0x551A42),
        heroErrandWell: Color(hex: 0x493404),
        heroNeutralWell: Color(hex: 0x1B2740),
        heroWorkFill: Color(hex: 0x8FE3B8),
        heroStudyFill: Color(hex: 0xF2A6D2),
        heroErrandFill: Color(hex: 0xEFCB72),
        heroNeutralFill: Color(hex: 0xAFC0E4),
        heroOver: Color(hex: 0xFFD9B8)
    )
    static func palette(_ mode: ThemeMode) -> Palette { switch mode { case .light: return light; case .dark: return dark; case .amoled: return amoled } }
    enum Radius {
        static let small: CGFloat = 8
        static let medium: CGFloat = 14
        static let group: CGFloat = 18
        static let large: CGFloat = 22
        static let sheet: CGFloat = 28
        static let pill: CGFloat = 999
    }
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
        static let xxl: CGFloat = 48
    }
}
