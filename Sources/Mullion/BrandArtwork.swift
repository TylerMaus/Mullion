import AppKit

/// Draw the folded M in the app and in the icon compiler from the same paths.
enum BrandArtwork {
    private static func color(_ rgb: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    static func draw(in rect: NSRect, template: Bool = false) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        let box = template ? CGRect(x: 185, y: 184, width: 654, height: 654) :
            CGRect(x: 0, y: 0, width: 1024, height: 1024)
        cg.translateBy(x: rect.minX, y: rect.minY)
        cg.scaleBy(x: rect.width / box.width, y: rect.height / box.height)
        cg.translateBy(x: -box.minX, y: -box.minY)

        if !template {
            let base = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                                    xRadius: 193, yRadius: 193)
            cg.saveGState()
            if rect.width >= 64 {
                cg.setShadow(offset: CGSize(width: 0, height: -23), blur: 35, color: NSColor.black.withAlphaComponent(0.36).cgColor)
            }
            color(0x131339).setFill()
            base.fill()
            cg.restoreGState()
            NSGradient(colors: [color(0x5747C7), color(0x2F2978), color(0x121231)])?.draw(in: base, angle: -67)
            NSColor.white.withAlphaComponent(0.24).setStroke()
            base.lineWidth = 5
            base.stroke()
        }

        func facet(_ points: [(CGFloat, CGFloat)], _ from: UInt32, _ to: UInt32, _ angle: CGFloat) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: points[0].0, y: points[0].1))
            for p in points.dropFirst() { path.line(to: NSPoint(x: p.0, y: p.1)) }
            path.close()
            path.lineJoinStyle = .round
            path.lineWidth = 18
            if template {
                NSColor.black.set()
                path.fill()
                path.stroke()
            } else {
                let outline = path.cgPath.copy(strokingWithWidth: 18, lineCap: .round, lineJoin: .round, miterLimit: 1)
                let shape = NSBezierPath(cgPath: outline)
                shape.append(path)
                shape.windingRule = .nonZero
                // Fill the interior separately so either winding direction works.
                let gradient = NSGradient(starting: color(from), ending: color(to))!
                gradient.draw(in: shape, angle: angle)
                gradient.draw(in: path, angle: angle)
            }
        }
        facet([(222, 247), (222, 674), (354, 763), (354, 336)], 0xFFFFFF, 0xB0BCFF, -77)
        facet([(354, 763), (512, 597), (512, 397), (354, 561)], 0xA8A4FF, 0x594CD4, -28)
        facet([(512, 397), (512, 597), (670, 763), (670, 561)], 0xFEFAFF, 0xCFB6FF, -105)
        facet([(670, 763), (802, 674), (802, 247), (670, 336)], 0xC9AEFF, 0x8469FA, -74)
    }

    static func image(size: CGFloat, template: Bool = false) -> NSImage {
        let result = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(in: rect, template: template)
            return true
        }
        result.isTemplate = template
        return result
    }
}
