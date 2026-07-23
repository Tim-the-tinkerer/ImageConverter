import Foundation
import CoreGraphics

/// Baseline sequential JPEG encoder with explicit chroma subsampling.
/// Used when the user picks 4:4:4 / 4:2:2 / 4:2:0 (not Automatic / ImageIO).
enum JPEGEncoder {

    enum EncodeError: LocalizedError {
        case cannotReadPixels
        case emptyImage
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .cannotReadPixels: return "Could not read image pixels for JPEG encode"
            case .emptyImage: return "Image has no pixels"
            case .writeFailed: return "JPEG encode failed"
            }
        }
    }

    /// Write a baseline JPEG to `url` with the given quality (0…1) and subsampling.
    static func write(
        image: CGImage,
        to url: URL,
        quality: Double,
        subsampling: JPEGChromaSubsampling
    ) throws {
        guard subsampling != .automatic else {
            preconditionFailure("Use ImageIO for automatic subsampling")
        }

        let q = max(0.05, min(1.0, quality))
        let data = try encode(image: image, quality: q, subsampling: subsampling)
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Encode

    static func encode(
        image: CGImage,
        quality: Double,
        subsampling: JPEGChromaSubsampling
    ) throws -> Data {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { throw EncodeError.emptyImage }

        let rgba = try extractRGBA(from: image)
        let factors = subsampling.samplingFactors
        let yH = factors.yH
        let yV = factors.yV
        let cH = factors.cH
        let cV = factors.cV

        // Component dimensions after padding to MCU alignment
        let mcuW = 8 * yH
        let mcuH = 8 * yV
        let padW = ((width + mcuW - 1) / mcuW) * mcuW
        let padH = ((height + mcuH - 1) / mcuH) * mcuH

        // Full-res Y, Cb, Cr planes (padded)
        var yPlane = [Float](repeating: 0, count: padW * padH)
        var cbPlane = [Float](repeating: 0, count: padW * padH)
        var crPlane = [Float](repeating: 0, count: padW * padH)

        for row in 0..<padH {
            let srcRow = min(row, height - 1)
            for col in 0..<padW {
                let srcCol = min(col, width - 1)
                let i = (srcRow * width + srcCol) * 4
                let r = Float(rgba[i])
                let g = Float(rgba[i + 1])
                let b = Float(rgba[i + 2])
                // BT.601 full-range style used by JFIF
                let y = 0.299 * r + 0.587 * g + 0.114 * b
                let cb = -0.168736 * r - 0.331264 * g + 0.5 * b + 128
                let cr = 0.5 * r - 0.418688 * g - 0.081312 * b + 128
                let idx = row * padW + col
                yPlane[idx] = y
                cbPlane[idx] = cb
                crPlane[idx] = cr
            }
        }

        let cbW = padW * cH / yH
        let cbH = padH * cV / yV
        let crW = cbW
        let crH = cbH

        let cbSub = downsample(plane: cbPlane, srcW: padW, srcH: padH, dstW: cbW, dstH: cbH)
        let crSub = downsample(plane: crPlane, srcW: padW, srcH: padH, dstW: crW, dstH: crH)

        let quantScale = qualityToQuantScale(quality)
        let lumQuant = Self.stdLuminanceQuant.map { clampQuant(Int((Float($0) * quantScale).rounded())) }
        let chrQuant = Self.stdChrominanceQuant.map { clampQuant(Int((Float($0) * quantScale).rounded())) }

        var writer = BitWriter()
        writeHeaders(
            writer: &writer,
            width: width,
            height: height,
            yH: yH,
            yV: yV,
            cH: cH,
            cV: cV,
            lumQuant: lumQuant,
            chrQuant: chrQuant
        )

        // Encode MCUs
        var prevDC: [Int] = [0, 0, 0] // Y, Cb, Cr
        let mcusX = padW / mcuW
        let mcusY = padH / mcuH

        for my in 0..<mcusY {
            for mx in 0..<mcusX {
                // Y blocks
                for v in 0..<yV {
                    for h in 0..<yH {
                        let bx = mx * yH + h
                        let by = my * yV + v
                        let block = extractBlock(plane: yPlane, width: padW, blockX: bx, blockY: by)
                        prevDC[0] = encodeBlock(
                            block: block,
                            quant: lumQuant,
                            prevDC: prevDC[0],
                            dcTable: .lumDC,
                            acTable: .lumAC,
                            writer: &writer
                        )
                    }
                }
                // Cb
                for v in 0..<cV {
                    for h in 0..<cH {
                        let bx = mx * cH + h
                        let by = my * cV + v
                        let block = extractBlock(plane: cbSub, width: cbW, blockX: bx, blockY: by)
                        prevDC[1] = encodeBlock(
                            block: block,
                            quant: chrQuant,
                            prevDC: prevDC[1],
                            dcTable: .chrDC,
                            acTable: .chrAC,
                            writer: &writer
                        )
                    }
                }
                // Cr
                for v in 0..<cV {
                    for h in 0..<cH {
                        let bx = mx * cH + h
                        let by = my * cV + v
                        let block = extractBlock(plane: crSub, width: crW, blockX: bx, blockY: by)
                        prevDC[2] = encodeBlock(
                            block: block,
                            quant: chrQuant,
                            prevDC: prevDC[2],
                            dcTable: .chrDC,
                            acTable: .chrAC,
                            writer: &writer
                        )
                    }
                }
            }
        }

        writer.flushBits()
        writer.appendMarker(0xD9) // EOI
        return writer.data
    }

    // MARK: - Pixels

    private static func extractRGBA(from image: CGImage) throws -> [UInt8] {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw EncodeError.cannotReadPixels
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Un-premultiply for encoding
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = pixels[i + 3]
            if a == 0 {
                pixels[i] = 255
                pixels[i + 1] = 255
                pixels[i + 2] = 255
            } else if a < 255 {
                let fa = Float(a)
                pixels[i] = UInt8(min(255, Int((Float(pixels[i]) * 255 / fa).rounded())))
                pixels[i + 1] = UInt8(min(255, Int((Float(pixels[i + 1]) * 255 / fa).rounded())))
                pixels[i + 2] = UInt8(min(255, Int((Float(pixels[i + 2]) * 255 / fa).rounded())))
            }
        }
        return pixels
    }

    private static func downsample(
        plane: [Float],
        srcW: Int,
        srcH: Int,
        dstW: Int,
        dstH: Int
    ) -> [Float] {
        if srcW == dstW && srcH == dstH { return plane }
        var out = [Float](repeating: 0, count: dstW * dstH)
        let scaleX = Float(srcW) / Float(dstW)
        let scaleY = Float(srcH) / Float(dstH)
        for y in 0..<dstH {
            for x in 0..<dstW {
                let x0 = Int(Float(x) * scaleX)
                let y0 = Int(Float(y) * scaleY)
                let x1 = min(srcW, Int(Float(x + 1) * scaleX))
                let y1 = min(srcH, Int(Float(y + 1) * scaleY))
                var sum: Float = 0
                var count: Float = 0
                for sy in y0..<max(y0 + 1, y1) {
                    for sx in x0..<max(x0 + 1, x1) {
                        sum += plane[sy * srcW + sx]
                        count += 1
                    }
                }
                out[y * dstW + x] = sum / max(1, count)
            }
        }
        return out
    }

    private static func extractBlock(plane: [Float], width: Int, blockX: Int, blockY: Int) -> [Float] {
        var block = [Float](repeating: 0, count: 64)
        let ox = blockX * 8
        let oy = blockY * 8
        for y in 0..<8 {
            for x in 0..<8 {
                block[y * 8 + x] = plane[(oy + y) * width + (ox + x)] - 128
            }
        }
        return block
    }

    // MARK: - Block encode

    @discardableResult
    private static func encodeBlock(
        block: [Float],
        quant: [Int],
        prevDC: Int,
        dcTable: HuffmanTableID,
        acTable: HuffmanTableID,
        writer: inout BitWriter
    ) -> Int {
        let coeffs = fdct(block)
        var quantized = [Int](repeating: 0, count: 64)
        for i in 0..<64 {
            quantized[i] = Int((coeffs[i] / Float(quant[i])).rounded())
        }

        // Zigzag
        var zz = [Int](repeating: 0, count: 64)
        for i in 0..<64 {
            zz[i] = quantized[Self.zigzag[i]]
        }

        // DC
        let dc = zz[0]
        let diff = dc - prevDC
        writeDC(diff: diff, table: dcTable, writer: &writer)

        // AC
        writeAC(zz: zz, table: acTable, writer: &writer)
        return dc
    }

    private static func writeDC(diff: Int, table: HuffmanTableID, writer: inout BitWriter) {
        let (bits, mag) = categoryAndBits(diff)
        let code = huffmanCode(table: table, symbol: bits)
        writer.writeBits(code.value, count: code.length)
        if bits > 0 {
            writer.writeBits(UInt32(mag), count: bits)
        }
    }

    private static func writeAC(zz: [Int], table: HuffmanTableID, writer: inout BitWriter) {
        var zeroRun = 0
        for i in 1..<64 {
            let v = zz[i]
            if v == 0 {
                zeroRun += 1
                continue
            }
            while zeroRun >= 16 {
                let code = huffmanCode(table: table, symbol: 0xF0) // ZRL
                writer.writeBits(code.value, count: code.length)
                zeroRun -= 16
            }
            let (bits, mag) = categoryAndBits(v)
            let symbol = (zeroRun << 4) | bits
            let code = huffmanCode(table: table, symbol: symbol)
            writer.writeBits(code.value, count: code.length)
            writer.writeBits(UInt32(mag), count: bits)
            zeroRun = 0
        }
        if zeroRun > 0 {
            let code = huffmanCode(table: table, symbol: 0x00) // EOB
            writer.writeBits(code.value, count: code.length)
        }
    }

    private static func categoryAndBits(_ value: Int) -> (Int, Int) {
        if value == 0 { return (0, 0) }
        var v = value
        if v < 0 { v = -v }
        var cat = 0
        var tmp = v
        while tmp > 0 {
            cat += 1
            tmp >>= 1
        }
        var bits = value
        if value < 0 {
            bits = value - 1
            // Keep only `cat` low bits (two's complement style for JPEG)
            bits &= (1 << cat) - 1
        }
        return (cat, bits)
    }

    // MARK: - DCT (AAN-style float, adequate for baseline)

    private static func fdct(_ block: [Float]) -> [Float] {
        // Separable 8-point DCT-II, orthonormal-ish scale matching IJG integer approx
        var data = block
        // Rows
        for i in 0..<8 {
            let o = i * 8
            var t = [Float](repeating: 0, count: 8)
            for j in 0..<8 { t[j] = data[o + j] }
            let r = dct8(t)
            for j in 0..<8 { data[o + j] = r[j] }
        }
        // Cols
        for j in 0..<8 {
            var t = [Float](repeating: 0, count: 8)
            for i in 0..<8 { t[i] = data[i * 8 + j] }
            let r = dct8(t)
            for i in 0..<8 { data[i * 8 + j] = r[i] }
        }
        // Scale to match standard quant tables (IJG-style)
        for i in 0..<8 {
            for j in 0..<8 {
                data[i * 8 + j] *= Self.dctScale[i] * Self.dctScale[j]
            }
        }
        return data
    }

    private static func dct8(_ x: [Float]) -> [Float] {
        // Naive DCT-II for clarity and correctness
        var out = [Float](repeating: 0, count: 8)
        for k in 0..<8 {
            var sum: Float = 0
            for n in 0..<8 {
                sum += x[n] * cos(Float.pi / 8 * (Float(n) + 0.5) * Float(k))
            }
            out[k] = sum
        }
        return out
    }

    /// Scales so that fdct + standard quant tables behave like libjpeg approx.
    private static let dctScale: [Float] = {
        // After unnormalized DCT-II, divide by 2 for k=0 and sqrt factors:
        // We use: out[k] *= (k==0 ? 1/sqrt(8) : 1/2) but our dct8 doesn't include alpha.
        // Combined row/col: factor (a_i * a_j) where a_0 = 1/(2*sqrt(2)), a_k=1/2.
        var s = [Float](repeating: 0.5, count: 8)
        s[0] = 1.0 / (2.0 * sqrt(2.0))
        return s
    }()

    // MARK: - Headers

    private static func writeHeaders(
        writer: inout BitWriter,
        width: Int,
        height: Int,
        yH: Int,
        yV: Int,
        cH: Int,
        cV: Int,
        lumQuant: [Int],
        chrQuant: [Int]
    ) {
        // SOI
        writer.appendMarker(0xD8)

        // APP0 JFIF
        writer.appendMarker(0xE0)
        writer.appendUInt16(16)
        writer.append(contentsOf: [0x4A, 0x46, 0x49, 0x46, 0x00]) // JFIF\0
        writer.append(contentsOf: [0x01, 0x01]) // version 1.1
        writer.appendByte(0) // density units: none
        writer.appendUInt16(1)
        writer.appendUInt16(1)
        writer.appendByte(0) // thumb w
        writer.appendByte(0) // thumb h

        // DQT lum
        writer.appendMarker(0xDB)
        writer.appendUInt16(67)
        writer.appendByte(0x00) // table 0, 8-bit
        for i in 0..<64 {
            writer.appendByte(UInt8(lumQuant[Self.zigzag[i]]))
        }

        // DQT chr
        writer.appendMarker(0xDB)
        writer.appendUInt16(67)
        writer.appendByte(0x01) // table 1
        for i in 0..<64 {
            writer.appendByte(UInt8(chrQuant[Self.zigzag[i]]))
        }

        // SOF0
        writer.appendMarker(0xC0)
        writer.appendUInt16(17) // 8 + 3*3
        writer.appendByte(8) // precision
        writer.appendUInt16(UInt16(height))
        writer.appendUInt16(UInt16(width))
        writer.appendByte(3) // components
        // Y
        writer.appendByte(1)
        writer.appendByte(UInt8((yH << 4) | yV))
        writer.appendByte(0) // quant table 0
        // Cb
        writer.appendByte(2)
        writer.appendByte(UInt8((cH << 4) | cV))
        writer.appendByte(1)
        // Cr
        writer.appendByte(3)
        writer.appendByte(UInt8((cH << 4) | cV))
        writer.appendByte(1)

        // DHT — standard tables
        writeHuffmanTable(writer: &writer, isDC: true, tableID: 0, bits: stdDCLuminanceBits, values: stdDCLuminanceValues)
        writeHuffmanTable(writer: &writer, isDC: false, tableID: 0, bits: stdACLuminanceBits, values: stdACLuminanceValues)
        writeHuffmanTable(writer: &writer, isDC: true, tableID: 1, bits: stdDCChrominanceBits, values: stdDCChrominanceValues)
        writeHuffmanTable(writer: &writer, isDC: false, tableID: 1, bits: stdACChrominanceBits, values: stdACChrominanceValues)

        // SOS
        writer.appendMarker(0xDA)
        writer.appendUInt16(12)
        writer.appendByte(3)
        writer.appendByte(1); writer.appendByte(0x00) // Y: DC0 AC0
        writer.appendByte(2); writer.appendByte(0x11) // Cb: DC1 AC1
        writer.appendByte(3); writer.appendByte(0x11) // Cr: DC1 AC1
        writer.appendByte(0) // Ss
        writer.appendByte(63) // Se
        writer.appendByte(0) // Ah/Al
    }

    private static func writeHuffmanTable(
        writer: inout BitWriter,
        isDC: Bool,
        tableID: UInt8,
        bits: [UInt8],
        values: [UInt8]
    ) {
        writer.appendMarker(0xC4)
        let length = 2 + 1 + 16 + values.count
        writer.appendUInt16(UInt16(length))
        writer.appendByte((isDC ? 0x00 : 0x10) | tableID)
        for b in bits { writer.appendByte(b) }
        for v in values { writer.appendByte(v) }
    }

    // MARK: - Quant helpers

    private static func qualityToQuantScale(_ quality: Double) -> Float {
        // Similar to libjpeg quality mapping
        var q = quality * 100
        if q <= 0 { q = 1 }
        if q > 100 { q = 100 }
        if q < 50 {
            return Float(5000 / q) / 100
        } else {
            return Float(200 - 2 * q) / 100
        }
    }

    private static func clampQuant(_ v: Int) -> Int {
        min(255, max(1, v))
    }

    // MARK: - Huffman lookup

    private enum HuffmanTableID {
        case lumDC, lumAC, chrDC, chrAC
    }

    private struct HuffCode {
        var value: UInt32
        var length: Int
    }

    private static let huffmanMaps: [HuffmanTableID: [Int: HuffCode]] = {
        var maps: [HuffmanTableID: [Int: HuffCode]] = [:]
        maps[.lumDC] = buildHuffmanMap(bits: stdDCLuminanceBits, values: stdDCLuminanceValues)
        maps[.lumAC] = buildHuffmanMap(bits: stdACLuminanceBits, values: stdACLuminanceValues)
        maps[.chrDC] = buildHuffmanMap(bits: stdDCChrominanceBits, values: stdDCChrominanceValues)
        maps[.chrAC] = buildHuffmanMap(bits: stdACChrominanceBits, values: stdACChrominanceValues)
        return maps
    }()

    private static func huffmanCode(table: HuffmanTableID, symbol: Int) -> HuffCode {
        guard let code = huffmanMaps[table]?[symbol] else {
            // Fallback EOB
            return huffmanMaps[table]?[0] ?? HuffCode(value: 0, length: 4)
        }
        return code
    }

    private static func buildHuffmanMap(bits: [UInt8], values: [UInt8]) -> [Int: HuffCode] {
        var map: [Int: HuffCode] = [:]
        var code: UInt32 = 0
        var k = 0
        for length in 1...16 {
            let count = Int(bits[length - 1])
            for _ in 0..<count {
                let symbol = Int(values[k])
                map[symbol] = HuffCode(value: code, length: length)
                code += 1
                k += 1
            }
            code <<= 1
        }
        return map
    }

    // MARK: - Tables (JPEG standard Annex K)

    private static let zigzag: [Int] = [
        0, 1, 8, 16, 9, 2, 3, 10,
        17, 24, 32, 25, 18, 11, 4, 5,
        12, 19, 26, 33, 40, 48, 41, 34,
        27, 20, 13, 6, 7, 14, 21, 28,
        35, 42, 49, 56, 57, 50, 43, 36,
        29, 22, 15, 23, 30, 37, 44, 51,
        58, 59, 52, 45, 38, 31, 39, 46,
        53, 60, 61, 54, 47, 55, 62, 63
    ]

    private static let stdLuminanceQuant: [Int] = [
        16, 11, 10, 16, 24, 40, 51, 61,
        12, 12, 14, 19, 26, 58, 60, 55,
        14, 13, 16, 24, 40, 57, 69, 56,
        14, 17, 22, 29, 51, 87, 80, 62,
        18, 22, 37, 56, 68, 109, 103, 77,
        24, 35, 55, 64, 81, 104, 113, 92,
        49, 64, 78, 87, 103, 121, 120, 101,
        72, 92, 95, 98, 112, 100, 103, 99
    ]

    private static let stdChrominanceQuant: [Int] = [
        17, 18, 24, 47, 99, 99, 99, 99,
        18, 21, 26, 66, 99, 99, 99, 99,
        24, 26, 56, 99, 99, 99, 99, 99,
        47, 66, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99
    ]

    private static let stdDCLuminanceBits: [UInt8] = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0]
    private static let stdDCLuminanceValues: [UInt8] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]

    private static let stdDCChrominanceBits: [UInt8] = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0]
    private static let stdDCChrominanceValues: [UInt8] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]

    private static let stdACLuminanceBits: [UInt8] = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d]
    private static let stdACLuminanceValues: [UInt8] = [
        0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
        0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, 0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0,
        0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28,
        0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
        0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
        0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
        0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7,
        0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5,
        0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
        0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
        0xf9, 0xfa
    ]

    private static let stdACChrominanceBits: [UInt8] = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77]
    private static let stdACChrominanceValues: [UInt8] = [
        0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71,
        0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, 0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0,
        0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26,
        0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48,
        0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
        0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
        0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5,
        0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3,
        0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
        0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
        0xf9, 0xfa
    ]
}

// MARK: - Bit writer

private struct BitWriter {
    private(set) var data = Data()
    private var bitBuffer: UInt32 = 0
    private var bitCount: Int = 0

    mutating func appendByte(_ b: UInt8) {
        data.append(b)
    }

    mutating func append(contentsOf bytes: [UInt8]) {
        data.append(contentsOf: bytes)
    }

    mutating func appendMarker(_ marker: UInt8) {
        data.append(0xFF)
        data.append(marker)
    }

    mutating func appendUInt16(_ v: UInt16) {
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }

    mutating func writeBits(_ value: UInt32, count: Int) {
        guard count > 0 else { return }
        var remaining = count
        let bits = value
        while remaining > 0 {
            let take = min(remaining, 16)
            let shift = remaining - take
            let chunk = UInt32((bits >> shift) & ((1 << take) - 1))
            bitBuffer = (bitBuffer << take) | chunk
            bitCount += take
            remaining -= take
            while bitCount >= 8 {
                let outShift = bitCount - 8
                let byte = UInt8((bitBuffer >> outShift) & 0xFF)
                data.append(byte)
                if byte == 0xFF {
                    data.append(0x00) // byte stuffing
                }
                bitCount -= 8
            }
            if bitCount == 0 {
                bitBuffer = 0
            } else {
                bitBuffer &= (1 << bitCount) - 1
            }
        }
    }

    mutating func flushBits() {
        if bitCount > 0 {
            let pad = 8 - bitCount
            let ones = UInt32((1 << pad) - 1)
            let byte = UInt8(((bitBuffer << pad) | ones) & 0xFF)
            data.append(byte)
            if byte == 0xFF {
                data.append(0x00)
            }
            bitBuffer = 0
            bitCount = 0
        }
    }
}
