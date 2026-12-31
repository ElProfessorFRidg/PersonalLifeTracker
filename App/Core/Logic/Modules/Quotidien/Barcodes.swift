import Foundation

/// Les codes qu'une carte peut porter.
enum CardCodeKind: String, Codable, CaseIterable {
    case ean13, ean8, code128, code39, itf, codabar
    case qr, aztec, pdf417

    /// Dessiné trait par trait par l'app. Les autres viennent d'iOS.
    var isStriped: Bool { return [.ean13, .ean8, .code128, .code39, .itf, .codabar].contains(self) }
    var isSquare: Bool { return self == .qr || self == .aztec }
}

/// Le dessin d'un code-barres : des largeurs qui alternent trait et vide, en commençant par un trait. Pur.
enum Barcodes {
    static func widths(_ code: String, kind: CardCodeKind) -> [Int]? {
        switch kind {
        case .ean13: return ean(code, count: 13)
        case .ean8: return ean(code, count: 8)
        case .code128: return code128(code)
        case .code39:
            // Un signe inconnu sauterait : le code lu à la caisse serait un autre.
            guard !code.isEmpty, code.allSatisfy({ "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. ".contains($0) }) else { return nil }
            return Code39.bars(code, wide: 3).map { Int($0) }
        case .itf: return itf(code)
        case .codabar: return codabar(code)
        case .qr, .aztec, .pdf417: return nil
        }
    }

    /// Un numéro tapé à la main : le type le plus probable, que les magasins utilisent.
    static func guess(_ code: String) -> CardCodeKind {
        let digits: Bool = code.allSatisfy { $0.isASCII && $0.isNumber }
        if digits, code.count == 13, isValid(code) { return .ean13 }
        if digits, code.count == 8, isValid(code) { return .ean8 }
        return .code128
    }

    // MARK: EAN

    /// Le dernier chiffre se calcule avec les autres.
    static func isValid(_ code: String) -> Bool {
        let digits: [Int] = code.compactMap { $0.wholeNumberValue }
        guard digits.count == code.count, let last = digits.last, digits.count >= 8 else { return false }
        return checkDigit(Array(digits.dropLast())) == last
    }

    static func checkDigit(_ digits: [Int]) -> Int {
        var sum: Int = 0
        for (index, digit) in digits.reversed().enumerated() { sum += index % 2 == 0 ? digit * 3 : digit }
        return (10 - sum % 10) % 10
    }

    private static let left: [String] = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
    private static let parity: [String] = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]

    private static func right(_ digit: Int) -> String { return String(left[digit].map { $0 == "0" ? "1" : "0" }) }
    private static func mirrored(_ digit: Int) -> String { return String(right(digit).reversed()) }

    private static func ean(_ code: String, count: Int) -> [Int]? {
        guard code.count == count, isValid(code) else { return nil }
        let digits: [Int] = code.compactMap { $0.wholeNumberValue }
        let half: Int = count == 13 ? 6 : 4
        let body: [Int] = count == 13 ? Array(digits.dropFirst()) : digits
        let pattern: [Character] = count == 13 ? Array(parity[digits[0]]) : Array("LLLL")
        var modules: String = "101"
        for index in 0..<half { modules += pattern[index] == "L" ? left[body[index]] : mirrored(body[index]) }
        modules += "01010"
        for index in half..<(half * 2) { modules += right(body[index]) }
        return runs(modules + "101")
    }

    private static func runs(_ modules: String) -> [Int] {
        var result: [Int] = []
        var last: Character? = nil
        for one in modules {
            if one == last { result[result.count - 1] += 1 } else { result.append(1) }
            last = one
        }
        return result
    }

    // MARK: Code 128

    private static let signs: [String] = [
        "212222", "222122", "222221", "121223", "121322", "131222", "122213", "122312", "132212", "221213", "221312", "231212", "112232", "122132", "122231", "113222", "123122", "123221",
        "223211", "221132", "221231", "213212", "223112", "312131", "311222", "321122", "321221", "312212", "322112", "322211", "212123", "212321", "232121", "111323", "131123", "131321",
        "112313", "132113", "132311", "211313", "231113", "231311", "112133", "112331", "132131", "113123", "113321", "133121", "313121", "211331", "231131", "213113", "213311", "213131",
        "311123", "311321", "331121", "312113", "312311", "332111", "314111", "221411", "431111", "111224", "111422", "121124", "121421", "141122", "141221", "112214", "112412", "122114",
        "122411", "142112", "142211", "241211", "221114", "413111", "241112", "134111", "111242", "121142", "121241", "114212", "124112", "124211", "411212", "421112", "421211", "212141",
        "214121", "412121", "111143", "111341", "131141", "114113", "114311", "411113", "411311", "113141", "114131", "311141", "411131", "211412", "211214", "211232", "2331112"
    ]

    /// Une suite de chiffres se range deux par deux (jeu C), le reste lettre par lettre (jeu B).
    private static func code128(_ code: String) -> [Int]? {
        let bytes: [Int] = code.unicodeScalars.map { Int($0.value) }
        guard !bytes.isEmpty, bytes.count <= 48, bytes.allSatisfy({ (32...126).contains($0) }) else { return nil }
        func digits(from index: Int) -> Int { return bytes[index...].prefix { (48...57).contains($0) }.count }
        var values: [Int] = []
        var isPaired: Bool = false
        var index: Int = 0
        while index < bytes.count {
            let run: Int = digits(from: index)
            // Changer de jeu coûte un signe : il en faut assez pour que ça serve.
            let pays: Bool = run >= 4 || (run == bytes.count && run >= 2)
            if !isPaired && pays && run % 2 == 0 || isPaired && run >= 2 {
                if values.isEmpty { values.append(105) } else if !isPaired { values.append(99) }
                isPaired = true
                values.append((bytes[index] - 48) * 10 + bytes[index + 1] - 48)
                index += 2
            } else {
                if values.isEmpty { values.append(104) } else if isPaired { values.append(100) }
                isPaired = false
                values.append(bytes[index] - 32)
                index += 1
            }
        }
        let sum: Int = values.enumerated().reduce(0) { $0 + max(1, $1.offset) * $1.element }
        return (values + [sum % 103, 106]).flatMap { (value: Int) -> [Int] in signs[value].compactMap { $0.wholeNumberValue } }
    }

    // MARK: ITF

    private static let pairs: [String] = ["nnwwn", "wnnnw", "nwnnw", "wwnnn", "nnwnw", "wnwnn", "nwwnn", "nnnww", "wnnwn", "nwnwn"]

    private static func itf(_ code: String) -> [Int]? {
        let digits: [Int] = code.compactMap { $0.wholeNumberValue }
        guard digits.count == code.count, digits.count >= 2, digits.count % 2 == 0 else { return nil }
        var widths: [Int] = [1, 1, 1, 1]
        for index in stride(from: 0, to: digits.count, by: 2) {
            for (bar, space) in zip(pairs[digits[index]], pairs[digits[index + 1]]) { widths += [bar == "w" ? 3 : 1, space == "w" ? 3 : 1] }
        }
        return widths + [3, 1, 1]
    }

    // MARK: Codabar, les bibliothèques

    private static let codabarSigns: [Character: String] = [
        "0": "nnnnnww", "1": "nnnnwwn", "2": "nnnwnnw", "3": "wwnnnnn", "4": "nnwnnwn", "5": "wnnnnwn", "6": "nwnnnnw", "7": "nwnnwnn", "8": "nwwnnnn", "9": "wnnwnnn",
        "-": "nnnwwnn", "$": "nnwwnnn", ":": "wnnnwnw", "/": "wnwnnnw", ".": "wnwnwnn", "+": "nnwnwnw", "A": "nnwwnwn", "B": "nwnwnnw", "C": "nnnwnww", "D": "nnnwwwn"
    ]

    /// Sans ses lettres de début et de fin, on met A des deux côtés.
    private static func codabar(_ code: String) -> [Int]? {
        let ends: Set<Character> = ["A", "B", "C", "D"]
        let text: String = code.uppercased()
        guard let first = text.first, let last = text.last else { return nil }
        let full: String = text.count > 2 && ends.contains(first) && ends.contains(last) ? text : "A\(text)A"
        if full.dropFirst().dropLast().contains(where: { ends.contains($0) }) { return nil }
        var widths: [Int] = []
        for sign in full {
            guard let pattern = codabarSigns[sign] else { return nil }
            if !widths.isEmpty { widths.append(1) }
            widths += pattern.map { $0 == "w" ? 3 : 1 }
        }
        return widths
    }
}
