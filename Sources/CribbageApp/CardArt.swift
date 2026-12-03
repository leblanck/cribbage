import AppKit
import CoreGraphics
import CribbageCore

/// Procedurally draws card faces, the card back, and table/board textures with Core Graphics.
enum CardArt {
    static let size = CGSize(width: 420, height: 588)

    static let red = CGColor(srgbRed: 0.76, green: 0.08, blue: 0.13, alpha: 1)
    static let black = CGColor(srgbRed: 0.09, green: 0.09, blue: 0.12, alpha: 1)

    // MARK: - Faces

    static func face(for card: Card) -> CGImage {
        render(size) { ctx in
            let w = size.width, h = size.height
            let ink = card.suit.isRed ? red : black

            // Paper with a faint warm gradient.
            let paper = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                   colors: [CGColor(srgbRed: 1, green: 0.995, blue: 0.975, alpha: 1),
                                            CGColor(srgbRed: 0.965, green: 0.955, blue: 0.93, alpha: 1)] as CFArray,
                                   locations: [0, 1])!
            ctx.drawLinearGradient(paper, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
            ctx.setStrokeColor(CGColor(gray: 0.78, alpha: 1))
            ctx.setLineWidth(3)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 1.5, y: 1.5, width: w - 3, height: h - 3), cornerWidth: 28, cornerHeight: 28, transform: nil))
            ctx.strokePath()

            drawIndex(card, in: ctx, ink: ink)
            ctx.saveGState()
            ctx.translateBy(x: w, y: h)
            ctx.rotate(by: .pi)
            drawIndex(card, in: ctx, ink: ink)
            ctx.restoreGState()

            switch card.rank {
            case .jack, .queen, .king:
                drawCourt(card, in: ctx, ink: ink)
            case .ace:
                let s: CGFloat = card.suit == .spades ? 190 : 150
                drawSuit(card.suit, in: ctx, rect: CGRect(x: (w - s) / 2, y: (h - s) / 2, width: s, height: s), color: ink)
            default:
                drawPips(card, in: ctx, ink: ink)
            }
        }
    }

    private static func drawIndex(_ card: Card, in ctx: CGContext, ink: CGColor) {
        let h = size.height
        let font = NSFont(name: "Georgia-Bold", size: card.rank == .ten ? 58 : 66) ?? .boldSystemFont(ofSize: 62)
        drawText(card.rank.label, font: font, color: ink, centerX: 46, topY: h - 18, in: ctx)
        drawSuit(card.suit, in: ctx, rect: CGRect(x: 24, y: h - 136, width: 44, height: 44), color: ink)
    }

    private static func drawPips(_ card: Card, in ctx: CGContext, ink: CGColor) {
        let layouts: [Int: [(CGFloat, CGFloat)]] = [
            2: [(0.5, 0), (0.5, 1)],
            3: [(0.5, 0), (0.5, 0.5), (0.5, 1)],
            4: [(0, 0), (1, 0), (0, 1), (1, 1)],
            5: [(0, 0), (1, 0), (0.5, 0.5), (0, 1), (1, 1)],
            6: [(0, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (1, 1)],
            7: [(0, 0), (1, 0), (0.5, 0.25), (0, 0.5), (1, 0.5), (0, 1), (1, 1)],
            8: [(0, 0), (1, 0), (0.5, 0.25), (0, 0.5), (1, 0.5), (0.5, 0.75), (0, 1), (1, 1)],
            9: [(0, 0), (1, 0), (0, 1.0 / 3), (1, 1.0 / 3), (0.5, 0.5), (0, 2.0 / 3), (1, 2.0 / 3), (0, 1), (1, 1)],
            10: [(0, 0), (1, 0), (0.5, 1.0 / 6), (0, 1.0 / 3), (1, 1.0 / 3), (0, 2.0 / 3), (1, 2.0 / 3), (0.5, 5.0 / 6), (0, 1), (1, 1)],
        ]
        let area = CGRect(x: 122, y: 120, width: 176, height: 348)
        let pip: CGFloat = 70
        for (fx, fy) in layouts[card.rank.rawValue] ?? [] {
            let cx = area.minX + fx * area.width
            let cy = area.maxY - fy * area.height // fy measured from the top
            ctx.saveGState()
            ctx.translateBy(x: cx, y: cy)
            if fy > 0.5 { ctx.rotate(by: .pi) }
            drawSuit(card.suit, in: ctx, rect: CGRect(x: -pip / 2, y: -pip / 2, width: pip, height: pip), color: ink)
            ctx.restoreGState()
        }
    }

    private static func drawCourt(_ card: Card, in ctx: CGContext, ink: CGColor) {
        let w = size.width, h = size.height
        let frame = CGRect(x: 86, y: 96, width: w - 172, height: h - 192)
        let tint = card.suit.isRed
            ? [CGColor(srgbRed: 0.99, green: 0.93, blue: 0.82, alpha: 1), CGColor(srgbRed: 0.95, green: 0.80, blue: 0.62, alpha: 1)]
            : [CGColor(srgbRed: 0.92, green: 0.93, blue: 0.97, alpha: 1), CGColor(srgbRed: 0.77, green: 0.81, blue: 0.90, alpha: 1)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: tint as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: frame, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(gradient, start: CGPoint(x: frame.midX, y: frame.maxY), end: CGPoint(x: frame.midX, y: frame.minY), options: [])
        // Diagonal hatch for an engraved feel.
        ctx.setStrokeColor(ink.copy(alpha: 0.07)!)
        ctx.setLineWidth(2)
        var x = frame.minX - frame.height
        while x < frame.maxX {
            ctx.move(to: CGPoint(x: x, y: frame.minY))
            ctx.addLine(to: CGPoint(x: x + frame.height, y: frame.maxY))
            x += 14
        }
        ctx.strokePath()
        ctx.restoreGState()

        ctx.setStrokeColor(ink)
        ctx.setLineWidth(4)
        ctx.stroke(frame.insetBy(dx: 2, dy: 2))
        ctx.setLineWidth(1.5)
        ctx.stroke(frame.insetBy(dx: 10, dy: 10))

        // Crown / emblem above the letter.
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.80, green: 0.62, blue: 0.18, alpha: 1))
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(2.5)
        let crown = CGMutablePath()
        let cx = frame.midX, base = frame.midY + 70
        switch card.rank {
        case .king:
            crown.move(to: CGPoint(x: cx - 48, y: base))
            crown.addLine(to: CGPoint(x: cx - 56, y: base + 52))
            crown.addLine(to: CGPoint(x: cx - 26, y: base + 26))
            crown.addLine(to: CGPoint(x: cx, y: base + 62))
            crown.addLine(to: CGPoint(x: cx + 26, y: base + 26))
            crown.addLine(to: CGPoint(x: cx + 56, y: base + 52))
            crown.addLine(to: CGPoint(x: cx + 48, y: base))
        case .queen:
            crown.move(to: CGPoint(x: cx - 42, y: base))
            crown.addCurve(to: CGPoint(x: cx, y: base + 54), control1: CGPoint(x: cx - 52, y: base + 30), control2: CGPoint(x: cx - 20, y: base + 54))
            crown.addCurve(to: CGPoint(x: cx + 42, y: base), control1: CGPoint(x: cx + 20, y: base + 54), control2: CGPoint(x: cx + 52, y: base + 30))
        default:
            crown.addEllipse(in: CGRect(x: cx - 34, y: base + 6, width: 68, height: 40))
        }
        crown.closeSubpath()
        ctx.addPath(crown)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()

        let font = NSFont(name: "Georgia-Bold", size: 150) ?? .boldSystemFont(ofSize: 150)
        drawText(card.rank.label, font: font, color: ink, centerX: frame.midX, topY: frame.midY + 78, in: ctx)
        drawSuit(card.suit, in: ctx, rect: CGRect(x: frame.midX - 30, y: frame.minY + 26, width: 60, height: 60), color: ink)
    }

    // MARK: - Back

    static func back() -> CGImage {
        render(size) { ctx in
            let w = size.width, h = size.height
            ctx.setFillColor(CGColor(srgbRed: 0.98, green: 0.97, blue: 0.94, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: size))
            let inner = CGRect(x: 22, y: 22, width: w - 44, height: h - 44)
            let innerPath = CGPath(roundedRect: inner, cornerWidth: 16, cornerHeight: 16, transform: nil)
            ctx.addPath(innerPath)
            ctx.setFillColor(CGColor(srgbRed: 0.42, green: 0.06, blue: 0.10, alpha: 1))
            ctx.fillPath()

            ctx.saveGState()
            ctx.addPath(innerPath)
            ctx.clip()
            let gold = CGColor(srgbRed: 0.86, green: 0.70, blue: 0.36, alpha: 0.55)
            ctx.setStrokeColor(gold)
            ctx.setLineWidth(2)
            var d: CGFloat = -h
            while d < w + h {
                ctx.move(to: CGPoint(x: d, y: 0)); ctx.addLine(to: CGPoint(x: d + h, y: h))
                ctx.move(to: CGPoint(x: d, y: h)); ctx.addLine(to: CGPoint(x: d + h, y: 0))
                d += 26
            }
            ctx.strokePath()
            // Central medallion.
            let medallion = CGRect(x: w / 2 - 80, y: h / 2 - 110, width: 160, height: 220)
            ctx.setFillColor(CGColor(srgbRed: 0.42, green: 0.06, blue: 0.10, alpha: 1))
            ctx.fillEllipse(in: medallion)
            ctx.setStrokeColor(CGColor(srgbRed: 0.90, green: 0.76, blue: 0.42, alpha: 1))
            ctx.setLineWidth(4)
            ctx.strokeEllipse(in: medallion)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: medallion.insetBy(dx: 10, dy: 10))
            ctx.restoreGState()

            for (i, suit) in [Suit.spades, .hearts, .clubs, .diamonds].enumerated() {
                let angle = CGFloat(i) * .pi / 2
                let p = CGPoint(x: w / 2 + sin(angle) * 0, y: h / 2 + cos(angle) * 58)
                let q = CGPoint(x: w / 2 + sin(angle) * 44, y: h / 2)
                let center = i % 2 == 0 ? p : q
                drawSuit(suit, in: ctx, rect: CGRect(x: center.x - 20, y: center.y - 20, width: 40, height: 40),
                         color: CGColor(srgbRed: 0.93, green: 0.80, blue: 0.48, alpha: 1))
            }
            ctx.setStrokeColor(CGColor(srgbRed: 0.86, green: 0.70, blue: 0.36, alpha: 1))
            ctx.setLineWidth(3)
            ctx.addPath(CGPath(roundedRect: inner.insetBy(dx: 8, dy: 8), cornerWidth: 10, cornerHeight: 10, transform: nil))
            ctx.strokePath()
        }
    }

    // MARK: - Suits

    /// Suit glyph drawn from vector paths (avoids emoji rendering of ♥ etc.).
    static func drawSuit(_ suit: Suit, in ctx: CGContext, rect: CGRect, color: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width, y: rect.height)
        ctx.setFillColor(color)
        switch suit {
        case .diamonds:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0.5, y: 0.0))
            p.addQuadCurve(to: CGPoint(x: 0.88, y: 0.5), control: CGPoint(x: 0.7, y: 0.28))
            p.addQuadCurve(to: CGPoint(x: 0.5, y: 1.0), control: CGPoint(x: 0.7, y: 0.72))
            p.addQuadCurve(to: CGPoint(x: 0.12, y: 0.5), control: CGPoint(x: 0.3, y: 0.72))
            p.addQuadCurve(to: CGPoint(x: 0.5, y: 0.0), control: CGPoint(x: 0.3, y: 0.28))
            ctx.addPath(p)
            ctx.fillPath()
        case .hearts:
            ctx.addPath(heartPath)
            ctx.fillPath()
        case .spades:
            var t = CGAffineTransform(translationX: 0, y: 1.02).scaledBy(x: 1, y: -0.8)
            ctx.addPath(heartPath.copy(using: &t)!)
            ctx.fillPath()
            ctx.addPath(stemPath)
            ctx.fillPath()
        case .clubs:
            for (x, y) in [(0.5, 0.72), (0.27, 0.45), (0.73, 0.45)] {
                ctx.fillEllipse(in: CGRect(x: x - 0.21, y: y - 0.21, width: 0.42, height: 0.42))
            }
            ctx.fillEllipse(in: CGRect(x: 0.38, y: 0.38, width: 0.24, height: 0.24))
            ctx.addPath(stemPath)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    private static let heartPath: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0.5, y: 0.04))
        p.addCurve(to: CGPoint(x: 0.03, y: 0.64), control1: CGPoint(x: 0.36, y: 0.22), control2: CGPoint(x: 0.03, y: 0.40))
        p.addCurve(to: CGPoint(x: 0.5, y: 0.76), control1: CGPoint(x: 0.03, y: 0.98), control2: CGPoint(x: 0.44, y: 1.02))
        p.addCurve(to: CGPoint(x: 0.97, y: 0.64), control1: CGPoint(x: 0.56, y: 1.02), control2: CGPoint(x: 0.97, y: 0.98))
        p.addCurve(to: CGPoint(x: 0.5, y: 0.04), control1: CGPoint(x: 0.97, y: 0.40), control2: CGPoint(x: 0.64, y: 0.22))
        p.closeSubpath()
        return p
    }()

    private static let stemPath: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0.5, y: 0.42))
        p.addQuadCurve(to: CGPoint(x: 0.30, y: 0.0), control: CGPoint(x: 0.46, y: 0.12))
        p.addLine(to: CGPoint(x: 0.70, y: 0.0))
        p.addQuadCurve(to: CGPoint(x: 0.5, y: 0.42), control: CGPoint(x: 0.54, y: 0.12))
        p.closeSubpath()
        return p
    }()

    // MARK: - Table textures

    static func felt() -> CGImage {
        noiseTexture(width: 256, height: 256) { x, y, n in
            let base = (r: 0.075, g: 0.33, b: 0.21)
            let v = (n - 0.5) * 0.05
            return (base.r + v * 0.6, base.g + v, base.b + v * 0.8)
        }
    }

    static func wood() -> CGImage {
        var rng = SeededGenerator(seed: 1234)
        let phases = (0..<8).map { _ in Double.random(in: 0..<(2 * .pi), using: &rng) }
        return noiseTexture(width: 256, height: 1024) { x, y, n in
            let fx = Double(x) / 256, fy = Double(y) / 1024
            var t = fx * 8 + 0.9 * sin(fx * 5.3 + phases[3]) + 0.4 * sin(fx * 13.1 + phases[4])
            t += 0.12 * sin(fy * 5 + phases[0]) + 0.05 * sin(fy * 17 + phases[1] + fx * 6) + n * 0.1
            t += 0.03 * sin(fy * 47 + phases[2] + fx * 11)
            let ring = t - floor(t)
            let k = pow(ring, 3.5)
            let light = (0.68, 0.46, 0.27), dark = (0.50, 0.31, 0.16)
            let grain = (n - 0.5) * 0.04
            return (light.0 + (dark.0 - light.0) * k + grain,
                    light.1 + (dark.1 - light.1) * k + grain,
                    light.2 + (dark.2 - light.2) * k + grain)
        }
    }

    // MARK: - Helpers

    private static func noiseTexture(width: Int, height: Int, _ color: (Int, Int, Double) -> (Double, Double, Double)) -> CGImage {
        var rng = SeededGenerator(seed: UInt64(width * 7919 + height))
        var data = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let n = Double(rng.next() % 1000) / 1000
                let (r, g, b) = color(x, y, n)
                let i = (y * width + x) * 4
                data[i] = UInt8(max(0, min(255, r * 255)))
                data[i + 1] = UInt8(max(0, min(255, g * 255)))
                data[i + 2] = UInt8(max(0, min(255, b * 255)))
            }
        }
        let provider = CGDataProvider(data: Data(data) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }

    static func render(_ size: CGSize, _ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        draw(ctx)
        return ctx.makeImage()!
    }

    static func drawText(_ text: String, font: NSFont, color: CGColor, centerX: CGFloat, topY: CGFloat, in ctx: CGContext) {
        let attributed = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: NSColor(cgColor: color) ?? .black,
            .kern: text.count > 1 ? -4 : 0,
        ])
        let bounds = attributed.size()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        attributed.draw(at: CGPoint(x: centerX - bounds.width / 2, y: topY - bounds.height))
        NSGraphicsContext.restoreGraphicsState()
    }
}
