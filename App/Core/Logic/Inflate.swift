import Foundation

/// Décompression DEFLATE (RFC 1951), pour lire un fichier .xlsx sans dépendance. Pur.
enum Inflate {
    private struct Huffman {
        /// Nombre de codes par longueur, puis symboles rangés par code.
        var counts: [Int] = Array(repeating: 0, count: 16)
        var symbols: [Int] = []

        init(_ lengths: [Int]) {
            for length in lengths { counts[length] += 1 }
            counts[0] = 0
            var offsets: [Int] = Array(repeating: 0, count: 17)
            for i in 1...15 { offsets[i + 1] = offsets[i] + counts[i] }
            symbols = Array(repeating: 0, count: lengths.filter { $0 > 0 }.count)
            for (symbol, length) in lengths.enumerated() where length > 0 {
                symbols[offsets[length]] = symbol
                offsets[length] += 1
            }
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        var position: Int = 0
        var buffer: Int = 0
        var available: Int = 0

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        mutating func bits(_ count: Int) -> Int? {
            while available < count {
                if position >= bytes.count { return nil }
                buffer |= Int(bytes[position]) << available
                position += 1
                available += 8
            }
            let value: Int = buffer & ((1 << count) - 1)
            buffer >>= count
            available -= count
            return value
        }

        mutating func symbol(_ table: Huffman) -> Int? {
            var code: Int = 0
            var first: Int = 0
            var index: Int = 0
            for length in 1...15 {
                guard let bit = bits(1) else { return nil }
                code |= bit
                let count: Int = table.counts[length]
                if code - count < first {
                    // Table abîmée : mieux vaut un fichier illisible qu'un plantage.
                    let at: Int = index + code - first
                    return table.symbols.indices.contains(at) ? table.symbols[at] : nil
                }
                index += count
                first = (first + count) << 1
                code <<= 1
            }
            return nil
        }

        mutating func alignToByte() {
            buffer = 0
            available = 0
        }
    }

    private static let lengthBase: [Int] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra: [Int] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBase: [Int] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073,
                                              4097, 6145, 8193, 12289, 16385, 24577]
    private static let distanceExtra: [Int] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let order: [Int] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    private static let fixedLengths: Huffman = Huffman(Array(repeating: 8, count: 144) + Array(repeating: 9, count: 112)
                                                       + Array(repeating: 7, count: 24) + Array(repeating: 8, count: 8))
    private static let fixedDistances: Huffman = Huffman(Array(repeating: 5, count: 30))

    /// nil si les données sont abîmées ou dépassent `limit` octets.
    static func inflate(_ bytes: [UInt8], limit: Int) -> [UInt8]? {
        var input: Reader = Reader(bytes)
        var output: [UInt8] = []
        while true {
            guard let isLast = input.bits(1), let kind = input.bits(2) else { return nil }
            switch kind {
            case 0:
                input.alignToByte()
                guard input.position + 4 <= bytes.count else { return nil }
                let length: Int = Int(bytes[input.position]) | Int(bytes[input.position + 1]) << 8
                input.position += 4
                guard input.position + length <= bytes.count, output.count + length <= limit else { return nil }
                output.append(contentsOf: bytes[input.position..<(input.position + length)])
                input.position += length
            case 1:
                guard block(&input, &output, fixedLengths, fixedDistances, limit) else { return nil }
            case 2:
                guard let tables = tables(&input), block(&input, &output, tables.0, tables.1, limit) else { return nil }
            default:
                return nil
            }
            if isLast == 1 { return output }
        }
    }

    private static func tables(_ input: inout Reader) -> (Huffman, Huffman)? {
        guard let a = input.bits(5), let b = input.bits(5), let c = input.bits(4) else { return nil }
        let lengthCount: Int = a + 257
        let distanceCount: Int = b + 1
        var lengths: [Int] = Array(repeating: 0, count: 19)
        for i in 0..<(c + 4) {
            guard let value = input.bits(3) else { return nil }
            lengths[order[i]] = value
        }
        let codes: Huffman = Huffman(lengths)
        var all: [Int] = []
        while all.count < lengthCount + distanceCount {
            guard let symbol = input.symbol(codes) else { return nil }
            switch symbol {
            case 0...15:
                all.append(symbol)
            case 16:
                guard let last = all.last, let more = input.bits(2) else { return nil }
                all.append(contentsOf: Array(repeating: last, count: 3 + more))
            case 17:
                guard let more = input.bits(3) else { return nil }
                all.append(contentsOf: Array(repeating: 0, count: 3 + more))
            default:
                guard let more = input.bits(7) else { return nil }
                all.append(contentsOf: Array(repeating: 0, count: 11 + more))
            }
        }
        guard all.count == lengthCount + distanceCount else { return nil }
        return (Huffman(Array(all[..<lengthCount])), Huffman(Array(all[lengthCount...])))
    }

    private static func block(_ input: inout Reader, _ output: inout [UInt8], _ lengths: Huffman, _ distances: Huffman, _ limit: Int) -> Bool {
        while true {
            guard let symbol = input.symbol(lengths) else { return false }
            if symbol == 256 { return true }
            if symbol < 256 {
                if output.count >= limit { return false }
                output.append(UInt8(symbol))
                continue
            }
            let index: Int = symbol - 257
            guard index < lengthBase.count, let more = input.bits(lengthExtra[index]),
                  let code = input.symbol(distances), code < distanceBase.count, let far = input.bits(distanceExtra[code]) else { return false }
            let length: Int = lengthBase[index] + more
            let distance: Int = distanceBase[code] + far
            guard distance <= output.count, output.count + length <= limit else { return false }
            for _ in 0..<length { output.append(output[output.count - distance]) }
        }
    }
}

/// Lecture d'une archive ZIP par son répertoire central. Pur.
struct ZipArchiveReader {
    private struct Entry {
        let method: Int
        let packed: Int
        let offset: Int
    }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]
    /// Une feuille de planning fait quelques centaines de kilo-octets : au-delà, le fichier n'en est pas un.
    static let entryLimit: Int = 24_000_000

    var names: [String] { return entries.keys.sorted() }

    init?(_ data: Data) {
        bytes = [UInt8](data)
        guard bytes.count > 22, bytes[0] == 0x50, bytes[1] == 0x4B else { return nil }
        var end: Int = bytes.count - 22
        let floor: Int = max(0, bytes.count - 66_000)
        while end >= floor && ZipArchiveReader.number(bytes, end, 4) != 0x0605_4B50 { end -= 1 }
        guard end >= floor, let count = ZipArchiveReader.number(bytes, end + 10, 2), var at = ZipArchiveReader.number(bytes, end + 16, 4) else { return nil }
        for _ in 0..<count {
            guard ZipArchiveReader.number(bytes, at, 4) == 0x0201_4B50, let method = ZipArchiveReader.number(bytes, at + 10, 2),
                  let packed = ZipArchiveReader.number(bytes, at + 20, 4), let name = ZipArchiveReader.number(bytes, at + 28, 2),
                  let extra = ZipArchiveReader.number(bytes, at + 30, 2), let comment = ZipArchiveReader.number(bytes, at + 32, 2),
                  let offset = ZipArchiveReader.number(bytes, at + 42, 4), at + 46 + name <= bytes.count else { return nil }
            entries[String(decoding: bytes[(at + 46)..<(at + 46 + name)], as: UTF8.self)] = Entry(method: method, packed: packed, offset: offset)
            at += 46 + name + extra + comment
        }
    }

    func data(_ name: String) -> Data? {
        guard let entry = entries[name], ZipArchiveReader.number(bytes, entry.offset, 4) == 0x0403_4B50,
              let nameLength = ZipArchiveReader.number(bytes, entry.offset + 26, 2),
              let extraLength = ZipArchiveReader.number(bytes, entry.offset + 28, 2) else { return nil }
        let start: Int = entry.offset + 30 + nameLength + extraLength
        guard start + entry.packed <= bytes.count else { return nil }
        let packed: [UInt8] = Array(bytes[start..<(start + entry.packed)])
        if entry.method == 0 { return Data(packed) }
        return entry.method == 8 ? Inflate.inflate(packed, limit: ZipArchiveReader.entryLimit).map { Data($0) } : nil
    }

    private static func number(_ bytes: [UInt8], _ at: Int, _ size: Int) -> Int? {
        guard at >= 0, at + size <= bytes.count else { return nil }
        var value: Int = 0
        for i in 0..<size { value |= Int(bytes[at + i]) << (8 * i) }
        return value
    }
}
