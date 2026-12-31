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
    let edge: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let accent: Color
    let accentOn: Color
    let accentSoft: Color
    let toggleOn: Color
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
    let onVivid: Color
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
        background: Color(hex: 0xD5DAE4),
        surface: Color(hex: 0xEBEEF4),
        surfaceRaised: Color(hex: 0xF7F8FB),
        fill: Color(hex: 0xD6DBE5),
        separator: Color(hex: 0xCDD3DE),
        edge: Color(hex: 0xF9FAFC),
        textPrimary: Color(hex: 0x12141A),
        textSecondary: Color(hex: 0x444B5A),
        textTertiary: Color(hex: 0x444B5A),
        accent: Color(hex: 0x15171E),
        accentOn: Color(hex: 0xFFFFFF),
        accentSoft: Color(hex: 0xBCC5D6),
        toggleOn: Color(hex: 0x0B7A4D),
        work: Color(hex: 0x0A5F3D),
        workSoft: Color(hex: 0xCDE9DB),
        study: Color(hex: 0x8F2268),
        studySoft: Color(hex: 0xF3D9E8),
        errand: Color(hex: 0x0B5380),
        errandSoft: Color(hex: 0xCFE3F3),
        danger: Color(hex: 0xA32020),
        dangerOn: Color(hex: 0xFFFFFF),
        dangerSoft: Color(hex: 0xF6D9D7),
        warning: Color(hex: 0x7E4300),
        warningSoft: Color(hex: 0xF6E3C6),
        success: Color(hex: 0x0A5F3D),
        chartWork: Color(hex: 0x066A3F),
        chartStudy: Color(hex: 0xC5308F),
        chartErrand: Color(hex: 0x2D74C8),
        heroWork: Color(hex: 0xBBDFCC),
        heroStudy: Color(hex: 0xEBCADF),
        heroErrand: Color(hex: 0xBFD9EC),
        heroNeutral: Color(hex: 0xC9D0DD),
        heroOn: Color(hex: 0x12141A),
        onVivid: Color(hex: 0xFFFFFF),
        heroWorkOn2: Color(hex: 0x343B49),
        heroStudyOn2: Color(hex: 0x343B49),
        heroErrandOn2: Color(hex: 0x343B49),
        heroNeutralOn2: Color(hex: 0x343B49),
        heroWorkWell: Color(hex: 0xEDF6F1),
        heroStudyWell: Color(hex: 0xF8ECF3),
        heroErrandWell: Color(hex: 0xEAF3F9),
        heroNeutralWell: Color(hex: 0xEEF1F6),
        heroWorkFill: Color(hex: 0x0A6B44),
        heroStudyFill: Color(hex: 0xA0246F),
        heroErrandFill: Color(hex: 0x11639A),
        heroNeutralFill: Color(hex: 0x15171E),
        heroOver: Color(hex: 0x7E4300)
    )
    static let dark = Palette(
        background: Color(hex: 0x0B0C11),
        surface: Color(hex: 0x1A1C23),
        surfaceRaised: Color(hex: 0x24272F),
        fill: Color(hex: 0x2C2F3A),
        separator: Color(hex: 0x2B2E39),
        edge: Color(hex: 0x343845),
        textPrimary: Color(hex: 0xF4F5F8),
        textSecondary: Color(hex: 0xA9AEBC),
        textTertiary: Color(hex: 0xA9AEBC),
        accent: Color(hex: 0xF4F5F8),
        accentOn: Color(hex: 0x0B0C11),
        accentSoft: Color(hex: 0x343845),
        toggleOn: Color(hex: 0x2FBE7E),
        work: Color(hex: 0x4FE3A1),
        workSoft: Color(hex: 0x163A2B),
        study: Color(hex: 0xFF93D2),
        studySoft: Color(hex: 0x43203A),
        errand: Color(hex: 0x7CC7FF),
        errandSoft: Color(hex: 0x17344A),
        danger: Color(hex: 0xFF8A7E),
        dangerOn: Color(hex: 0x3A0B08),
        dangerSoft: Color(hex: 0x47201D),
        warning: Color(hex: 0xFFC259),
        warningSoft: Color(hex: 0x40300F),
        success: Color(hex: 0x4FE3A1),
        chartWork: Color(hex: 0x34C98A),
        chartStudy: Color(hex: 0xE455A6),
        chartErrand: Color(hex: 0x4FA3E8),
        heroWork: Color(hex: 0x11362A),
        heroStudy: Color(hex: 0x3A1C32),
        heroErrand: Color(hex: 0x132F43),
        heroNeutral: Color(hex: 0x1B1E27),
        heroOn: Color(hex: 0xF4F5F8),
        onVivid: Color(hex: 0x07140E),
        heroWorkOn2: Color(hex: 0xBFC5D2),
        heroStudyOn2: Color(hex: 0xBFC5D2),
        heroErrandOn2: Color(hex: 0xBFC5D2),
        heroNeutralOn2: Color(hex: 0xBFC5D2),
        heroWorkWell: Color(hex: 0x24463A),
        heroStudyWell: Color(hex: 0x4D2F45),
        heroErrandWell: Color(hex: 0x274456),
        heroNeutralWell: Color(hex: 0x30343F),
        heroWorkFill: Color(hex: 0x4FE3A1),
        heroStudyFill: Color(hex: 0xFF93D2),
        heroErrandFill: Color(hex: 0x7CC7FF),
        heroNeutralFill: Color(hex: 0xF4F5F8),
        heroOver: Color(hex: 0xFFC259)
    )
    static let amoled = Palette(
        background: Color(hex: 0x000000),
        surface: Color(hex: 0x121319),
        surfaceRaised: Color(hex: 0x1D1F27),
        fill: Color(hex: 0x272A34),
        separator: Color(hex: 0x23252E),
        edge: Color(hex: 0x2A2D38),
        textPrimary: Color(hex: 0xF4F5F8),
        textSecondary: Color(hex: 0xA9AEBC),
        textTertiary: Color(hex: 0xA9AEBC),
        accent: Color(hex: 0xF4F5F8),
        accentOn: Color(hex: 0x0B0C11),
        accentSoft: Color(hex: 0x343845),
        toggleOn: Color(hex: 0x2FBE7E),
        work: Color(hex: 0x4FE3A1),
        workSoft: Color(hex: 0x163A2B),
        study: Color(hex: 0xFF93D2),
        studySoft: Color(hex: 0x43203A),
        errand: Color(hex: 0x7CC7FF),
        errandSoft: Color(hex: 0x17344A),
        danger: Color(hex: 0xFF8A7E),
        dangerOn: Color(hex: 0x3A0B08),
        dangerSoft: Color(hex: 0x47201D),
        warning: Color(hex: 0xFFC259),
        warningSoft: Color(hex: 0x40300F),
        success: Color(hex: 0x4FE3A1),
        chartWork: Color(hex: 0x34C98A),
        chartStudy: Color(hex: 0xE455A6),
        chartErrand: Color(hex: 0x4FA3E8),
        heroWork: Color(hex: 0x11362A),
        heroStudy: Color(hex: 0x3A1C32),
        heroErrand: Color(hex: 0x132F43),
        heroNeutral: Color(hex: 0x1B1E27),
        heroOn: Color(hex: 0xF4F5F8),
        onVivid: Color(hex: 0x07140E),
        heroWorkOn2: Color(hex: 0xBFC5D2),
        heroStudyOn2: Color(hex: 0xBFC5D2),
        heroErrandOn2: Color(hex: 0xBFC5D2),
        heroNeutralOn2: Color(hex: 0xBFC5D2),
        heroWorkWell: Color(hex: 0x24463A),
        heroStudyWell: Color(hex: 0x4D2F45),
        heroErrandWell: Color(hex: 0x274456),
        heroNeutralWell: Color(hex: 0x30343F),
        heroWorkFill: Color(hex: 0x4FE3A1),
        heroStudyFill: Color(hex: 0xFF93D2),
        heroErrandFill: Color(hex: 0x7CC7FF),
        heroNeutralFill: Color(hex: 0xF4F5F8),
        heroOver: Color(hex: 0xFFC259)
    )
    static func palette(_ mode: ThemeMode) -> Palette { switch mode { case .light: return light; case .dark: return dark; case .amoled: return amoled } }
    enum Radius {
        static let small: CGFloat = 14
        static let medium: CGFloat = 20
        static let group: CGFloat = 28
        static let large: CGFloat = 32
        static let sheet: CGFloat = 36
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
