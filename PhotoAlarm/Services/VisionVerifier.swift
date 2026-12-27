import CoreGraphics
import Foundation
import UIKit

enum VisionVerifier {
    private static let size = 64

    private struct Features {
        let rgb: [(r: Double, g: Double, b: Double)]
        let meanLum: Double
        let stdLum: Double
        let hist: [Double]
        let gridRgb: [(r: Double, g: Double, b: Double)]
        let edgeGrid: [Double]
        let orientHist: [Double]
        let edgeDensity: Double
    }

    private static func normalizeAndScale(_ image: UIImage) -> [UInt8]? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let targetSize = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let cg = rendered.cgImage else { return nil }
        var buffer = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(
            data: &buffer,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
        return buffer
    }

    private static func rgbToHsl(r: Double, g: Double, b: Double) -> (h: Double, s: Double, l: Double) {
        let rf = r / 255.0, gf = g / 255.0, bf = b / 255.0
        let mx = max(rf, max(gf, bf))
        let mn = min(rf, min(gf, bf))
        let l = (mx + mn) / 2.0
        var h = 0.0, s = 0.0
        if mx != mn {
            let d = mx - mn
            s = l > 0.5 ? d / (2.0 - mx - mn) : d / (mx + mn)
            if mx == rf {
                h = ((gf - bf) / d + (gf < bf ? 6.0 : 0.0)) * 60.0
            } else if mx == gf {
                h = ((bf - rf) / d + 2.0) * 60.0
            } else {
                h = ((rf - gf) / d + 4.0) * 60.0
            }
        }
        return (h, s, l)
    }

    private static func extractFeatures(from image: UIImage) -> Features? {
        guard let buf = normalizeAndScale(image) else { return nil }
        let total = size * size
        var rgb = [(r: Double, g: Double, b: Double)]()
        rgb.reserveCapacity(total)
        var gray = [Double](repeating: 0, count: total)
        var hist = [Double](repeating: 0, count: 22)
        var grid = [(r: Double, g: Double, b: Double, c: Double)](repeating: (0, 0, 0, 0), count: 16)
        var sumLum = 0.0, sumLumSq = 0.0

        for y in 0..<size {
            for x in 0..<size {
                let idx = y * size + x
                let p = idx * 4
                let r = Double(buf[p])
                let g = Double(buf[p + 1])
                let b = Double(buf[p + 2])
                rgb.append((r, g, b))
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                gray[idx] = lum
                sumLum += lum
                sumLumSq += lum * lum

                let (h, s, l) = rgbToHsl(r: r, g: g, b: b)
                if s < 0.16 {
                    let nb = min(3, Int(floor(l * 4.0)))
                    hist[12 + nb] += 1.0
                } else {
                    let hb = Int(floor(h / 30.0)) % 12
                    hist[hb] += 1.0
                }
                let sb = min(2, Int(floor(s * 3.0)))
                let lb = l > 0.5 ? 1 : 0
                hist[16 + sb * 2 + lb] += 0.5

                let gi = ((y * 4) / size) * 4 + ((x * 4) / size)
                grid[gi].r += r
                grid[gi].g += g
                grid[gi].b += b
                grid[gi].c += 1.0
            }
        }

        let meanLum = sumLum / Double(total)
        let stdLum = sqrt(max(0.0, sumLumSq / Double(total) - meanLum * meanLum))
        hist = hist.map { $0 / Double(total) }
        let gridRgb = grid.map { cell -> (Double, Double, Double) in
            let cnt = max(1.0, cell.c)
            return (cell.r / cnt, cell.g / cnt, cell.b / cnt)
        }

        var edgeGrid = [Double](repeating: 0, count: 16)
        var orientHist = [Double](repeating: 0, count: 8)
        var strongEdges = 0

        for y in 1..<(size - 1) {
            for x in 1..<(size - 1) {
                let gx = -gray[(y - 1) * size + x - 1] + gray[(y - 1) * size + x + 1]
                    - 2.0 * gray[y * size + x - 1] + 2.0 * gray[y * size + x + 1]
                    - gray[(y + 1) * size + x - 1] + gray[(y + 1) * size + x + 1]
                let gy = -gray[(y - 1) * size + x - 1] - 2.0 * gray[(y - 1) * size + x] - gray[(y - 1) * size + x + 1]
                    + gray[(y + 1) * size + x - 1] + 2.0 * gray[(y + 1) * size + x] + gray[(y + 1) * size + x + 1]
                let mag = hypot(gx, gy)
                if mag > 45.0 {
                    strongEdges += 1
                    let ob = min(7, Int(floor(((atan2(gy, gx) + .pi) / (2.0 * .pi)) * 8.0)))
                    orientHist[ob] += mag
                }
                let gi = ((y * 4) / size) * 4 + ((x * 4) / size)
                edgeGrid[gi] += mag
            }
        }

        return Features(
            rgb: rgb,
            meanLum: meanLum,
            stdLum: stdLum,
            hist: hist,
            gridRgb: gridRgb,
            edgeGrid: edgeGrid,
            orientHist: orientHist,
            edgeDensity: Double(strongEdges) / Double(total)
        )
    }

    private static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        var dot = 0.0, na = 0.0, nb = 0.0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        return (na > 0 && nb > 0) ? dot / (sqrt(na) * sqrt(nb)) : 0.0
    }

    static func verifyReference(reference: UIImage, candidate: UIImage, threshold: Int) -> VerificationResult {
        guard let fR = extractFeatures(from: reference), let fT = extractFeatures(from: candidate) else {
            return VerificationResult(passed: false, score: 0, kind: .blocked, reason: "تعذر تحليل الصورة.", colorScore: nil, spatialScore: nil, structureScore: nil, coverageScore: nil, luminance: 0)
        }

        if fT.meanLum < 22.0 {
            return VerificationResult(passed: false, score: 0, kind: .blocked, reason: "الصورة معتمة جداً! يبدو أن الكاميرا مغطاة أو الغرفة مظلمة.", colorScore: 0, spatialScore: 0, structureScore: 0, coverageScore: nil, luminance: Int(fT.meanLum.rounded()))
        }
        if fT.stdLum < 9.0 && fT.edgeDensity < 0.03 {
            return VerificationResult(passed: false, score: 5, kind: .blocked, reason: "الصورة مسطّحة بدون تفاصيل (جدار أو لون موحّد). وجّه الكاميرا نحو الغرض الحقيقي.", colorScore: 0, spatialScore: 0, structureScore: 0, coverageScore: nil, luminance: Int(fT.meanLum.rounded()))
        }

        let colorSim = cosine(fR.hist, fT.hist)
        var diffSum = 0.0
        for i in 0..<16 {
            let dr = fR.gridRgb[i].r - fT.gridRgb[i].r
            let dg = fR.gridRgb[i].g - fT.gridRgb[i].g
            let db = fR.gridRgb[i].b - fT.gridRgb[i].b
            diffSum += sqrt(dr * dr + dg * dg + db * db) / 441.0
        }
        let spatialSim = max(0.0, 1.0 - (diffSum / 16.0) * 1.45)
        let structSim = cosine(fR.edgeGrid, fT.edgeGrid) * 0.55 + cosine(fR.orientHist, fT.orientHist) * 0.45
        let score = min(100, max(0, Int(((colorSim * 0.40 + spatialSim * 0.35 + structSim * 0.25) * 100.0).rounded())))
        let passed = score >= threshold

        let reason: String
        if passed {
            reason = "تطابق ممتاز! تم التحقق من الغرض بنجاح."
        } else if colorSim < 0.5 {
            reason = "الألوان مختلفة عن الصورة المرجعية. تأكد أنك تصوّر نفس الغرض وبإضاءة مناسبة."
        } else if structSim < 0.5 {
            reason = "شكل وتفاصيل الغرض غير متطابقة. حاول التصوير من زاوية أقرب."
        } else {
            reason = "نسبة التطابق \(score)% أقل من المطلوب (\(threshold)%). اقترب أكثر من الغرض."
        }

        return VerificationResult(
            passed: passed,
            score: score,
            kind: passed ? .pass : .fail,
            reason: reason,
            colorScore: Int((colorSim * 100).rounded()),
            spatialScore: Int((spatialSim * 100).rounded()),
            structureScore: Int((structSim * 100).rounded()),
            coverageScore: nil,
            luminance: Int(fT.meanLum.rounded())
        )
    }

    static func verifyQuick(missionId: String, candidate: UIImage) -> VerificationResult {
        guard let f = extractFeatures(from: candidate) else {
            return VerificationResult(passed: false, score: 0, kind: .blocked, reason: "تعذر تحليل الصورة.", colorScore: nil, spatialScore: nil, structureScore: nil, coverageScore: 0, luminance: 0)
        }
        if f.meanLum < 22.0 {
            return VerificationResult(passed: false, score: 0, kind: .blocked, reason: "الصورة معتمة جداً! افتح الضوء وأزل يدك عن عدسة الكاميرا.", colorScore: nil, spatialScore: nil, structureScore: nil, coverageScore: 0, luminance: Int(f.meanLum.rounded()))
        }
        if f.stdLum < 7.0 && f.edgeDensity < 0.025 && missionId != "light" {
            return VerificationResult(passed: false, score: 12, kind: .blocked, reason: "الصورة بلون موحّد بلا تفاصيل. صوّر جسماً حقيقياً.", colorScore: nil, spatialScore: nil, structureScore: nil, coverageScore: 0, luminance: Int(f.meanLum.rounded()))
        }

        if missionId == "light" {
            let minLum = 150.0
            let score = min(100, Int(((f.meanLum / minLum) * 100.0).rounded()))
            let passed = f.meanLum >= minLum
            return VerificationResult(
                passed: passed,
                score: score,
                kind: passed ? .pass : .fail,
                reason: passed ? "ممتاز! مستوى الإضاءة كافٍ (\(Int(f.meanLum.rounded()))/255)." : "المكان ما زال مظلماً (\(Int(f.meanLum.rounded()))/150). افتح الستارة أو شغّل الضوء!",
                colorScore: nil, spatialScore: nil, structureScore: nil, coverageScore: score, luminance: Int(f.meanLum.rounded())
            )
        }

        var matched = 0
        for px in f.rgb {
            let (h, s, l) = rgbToHsl(r: px.r, g: px.g, b: px.b)
            let hit: Bool
            switch missionId {
            case "green": hit = (72.0...168.0).contains(h) && s >= 0.20 && (0.12...0.85).contains(l)
            case "blue": hit = (190.0...255.0).contains(h) && s >= 0.22 && (0.12...0.86).contains(l)
            case "red": hit = (h <= 18.0 || h >= 338.0) && s >= 0.30 && (0.14...0.82).contains(l)
            case "yellow": hit = (22.0...68.0).contains(h) && s >= 0.28 && (0.20...0.88).contains(l)
            case "white": hit = s <= 0.18 && l >= 0.72
            default: hit = false
            }
            if hit { matched += 1 }
        }

        let minRatio: Double = missionId == "white" ? 0.25 : ((missionId == "red" || missionId == "yellow") ? 0.12 : 0.14)
        let ratio = Double(matched) / Double(size * size)
        let score = min(100, Int(((ratio / minRatio) * 100.0).rounded()))
        let passed = ratio >= minRatio
        let pct = Int((ratio * 100.0).rounded())
        let req = Int((minRatio * 100.0).rounded())

        return VerificationResult(
            passed: passed,
            score: score,
            kind: passed ? .pass : .fail,
            reason: passed ? "رائع! تم التحقق بنسبة تغطية \(pct)%." : "النسبة المرصودة \(pct)% والمطلوب \(req)% على الأقل. اقترب أكثر من الغرض.",
            colorScore: nil, spatialScore: nil, structureScore: nil, coverageScore: pct, luminance: Int(f.meanLum.rounded())
        )
    }
}
