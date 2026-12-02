import AppKit
import SealCore

public enum GlyphGeometry {
    // locationForCharacter is a caret offset, which sits halfway into the previous glyph's kern; adding
    // that half back gives where the glyph is drawn. Without it a tag after a word drifted 6pt left.
    public static func x(_ line: NSTextLineFragment, _ index: Int) -> CGFloat {
        var x = line.locationForCharacter(at: index).x
        if index > line.characterRange.location,
            let kern = line.attributedString.attribute(.kern, at: index - 1, effectiveRange: nil) as? CGFloat
        {
            x += kern / 2
        }
        return x
    }
}

/// Paints code blocks, quote bars, tag capsules, bullets and checkboxes over plain markdown text.
/// The syntax they replace is zero-width (see `MarkdownStyler`), so this fragment paints over it.
final class DecorationLayoutFragment: NSTextLayoutFragment {
    /// Must match the spacing MarkdownStyler adds around tags, or neighbouring capsules touch.
    static let capsulePadX: CGFloat = 9
    static var tagIconWidth: CGFloat { Theme.bodySize * 1.18 }
    var tagSymbol: ((String) -> String?)?

    override var renderingSurfaceBounds: CGRect {
        // Room for the quote bar, which is drawn half a line spacing below the fragment.
        let base = super.renderingSurfaceBounds.insetBy(
            dx: -(Self.capsulePadX + 2), dy: -(Theme.blockLineSpacing / 2 + 2))
        // Code blocks and quote bars span the whole column, wider than this fragment's frame.
        guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0,
            text.attribute(.sealCodeBlock, at: 0, effectiveRange: nil) != nil
                || text.attribute(.sealQuote, at: 0, effectiveRange: nil) != nil
                || text.attribute(.sealRule, at: 0, effectiveRange: nil) != nil
                || text.attribute(.sealTableRow, at: 0, effectiveRange: nil) != nil
        else { return base }
        let (left, right) = columnEdges
        return base.union(CGRect(x: left - 8, y: base.minY, width: right - left + 16, height: base.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        if let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0 {
            context.saveGState()
            drawDecorations(paragraph.attributedString, at: point, in: context)
            context.restoreGState()
        }
        super.draw(at: point, in: context)
    }

    // MARK: Geometry helpers

    /// Column edges relative to the fragment: its frame starts past the padding, so subtract its origin.
    private var columnEdges: (left: CGFloat, right: CGFloat) {
        let container = textLayoutManager?.textContainer
        let padding = container?.lineFragmentPadding ?? 0
        let width = container?.size.width ?? layoutFragmentFrame.maxX
        let origin = layoutFragmentFrame.origin.x
        return (padding - origin, width - padding - origin)
    }

    /// Vertical extent of the paragraph's own lines, excluding paragraph spacing before/after.
    private func contentSpan(_ text: NSAttributedString, at point: CGPoint) -> (y: CGFloat, height: CGFloat) {
        let style = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        let before = style?.paragraphSpacingBefore ?? 0
        let after = style?.paragraphSpacing ?? 0
        return (point.y + before, max(0, layoutFragmentFrame.height - before - after))
    }

    private func lineSpacing(of text: NSAttributedString) -> CGFloat {
        (text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.lineSpacing
            ?? Theme.lineSpacing
    }

    private func lineCenterY(_ line: NSTextLineFragment, at point: CGPoint) -> CGFloat {
        // The line box has extra spacing below the glyphs: centre on the glyphs, nudged down for x-height text.
        let b = line.typographicBounds
        return point.y + b.minY + (b.height - Theme.lineSpacing) / 2 + 2
    }

    /// The same rectangle used for drawing, in the text container's coordinates.
    func checkboxRect(at offset: Int) -> CGRect? {
        guard let line = textLineFragments.first(where: { NSLocationInRange(offset, $0.characterRange) }) else {
            return nil
        }
        let origin = layoutFragmentFrame.origin
        let x = origin.x + line.typographicBounds.minX + line.locationForCharacter(at: offset).x
        let y = lineCenterY(line, at: origin)
        return CGRect(x: x, y: y - Theme.checkboxSize / 2, width: Theme.checkboxSize, height: Theme.checkboxSize)
    }

    // MARK: Drawing

    private func drawDecorations(_ text: NSAttributedString, at point: CGPoint, in context: CGContext) {
        let whole = NSRange(location: 0, length: text.length)

        if let raw = text.attribute(.sealCodeBlock, at: 0, effectiveRange: nil) as? Int,
            let position = CodeBlockPosition(rawValue: raw)
        {
            let (left, right) = columnEdges
            let (y, h) = contentSpan(text, at: point)
            let rect = CGRect(x: point.x + left - 6, y: y, width: right - left + 12, height: h)
            let r: CGFloat = 10
            let path = Self.roundedRect(
                rect, topLeft: position == .first ? r : 0, topRight: position == .first ? r : 0,
                bottomRight: position == .last ? r : 0, bottomLeft: position == .last ? r : 0)
            context.setFillColor(Theme.codeBlockFill.cgColor)
            context.addPath(path)
            context.fillPath()
        }

        if let depth = text.attribute(.sealQuote, at: 0, effectiveRange: nil) as? Int, depth > 0 {
            let (left, _) = columnEdges
            // TextKit 2 puts line spacing above the glyphs, so shifting down by half of it centres the bar.
            // Quote lines have no paragraph spacing, so consecutive bars join without a gap.
            let (y, h) = contentSpan(text, at: point)
            let spacing = lineSpacing(of: text)
            context.setFillColor(NSColor.tertiaryLabelColor.cgColor)
            for level in 0..<depth {
                let bar = CGRect(
                    x: point.x + left + CGFloat(level) * Theme.quoteIndent, y: y + spacing / 2, width: 3, height: h)
                context.addPath(CGPath(rect: bar, transform: nil))  // square ends: stacked lines join without a notch
            }
            context.fillPath()
        }

        if text.attribute(.sealRule, at: 0, effectiveRange: nil) != nil {
            let (left, right) = columnEdges
            let (y, h) = contentSpan(text, at: point)
            let spacing = lineSpacing(of: text)
            let mid = (y + spacing + y + h) / 2
            context.setFillColor(NSColor.separatorColor.cgColor)
            context.fill(CGRect(x: point.x + left, y: mid.rounded() - 0.5, width: right - left, height: 1))
        }

        if let row = text.attribute(.sealTableRow, at: 0, effectiveRange: nil) as? TableRowContext,
            row.kind != .delimiter
        {
            let (left, _) = columnEdges
            let (y, h) = contentSpan(text, at: point)
            let spacing = lineSpacing(of: text)
            let top = y + spacing / 2, bottom = y + h + spacing / 2
            let width = CGFloat(row.columns) * row.columnWidth
            let x0 = point.x + left
            if row.kind == .header {
                context.setFillColor(Theme.codeBlockFill.cgColor)
                context.fill(CGRect(x: x0, y: top, width: width, height: bottom - top))
                context.setFillColor(NSColor.separatorColor.cgColor)
                context.fill(CGRect(x: x0, y: top, width: width, height: 1))
            }
            context.setFillColor(NSColor.separatorColor.cgColor)
            context.fill(CGRect(x: x0, y: bottom - 1, width: width, height: 1))
            for k in 0...row.columns {
                context.fill(
                    CGRect(
                        x: x0 + CGFloat(k) * row.columnWidth - (k == row.columns ? 1 : 0), y: top, width: 1,
                        height: bottom - top))
            }
        }

        // Per-attribute enumeration: enumerateAttributes splits runs at the kern after a tag's last character,
        // which would draw one capsule as two overlapping ones.
        text.enumerateAttribute(.sealMark, in: whole) { value, run, _ in
            if value != nil {
                drawRun(run, in: text, fill: Theme.highlightBackground, padX: 2, radius: 4, at: point, context: context)
            }
        }
        text.enumerateAttribute(.sealImage, in: whole) { value, run, _ in
            if value != nil {
                drawRun(
                    run, in: text, fill: NSColor.controlAccentColor.withAlphaComponent(0.16), padX: 4, radius: 5,
                    at: point, context: context)
            }
        }
        text.enumerateAttribute(.sealInlineCode, in: whole) { value, run, _ in
            if value != nil {
                drawRun(run, in: text, fill: Theme.inlineCodeFill, padX: 4, radius: 5, at: point, context: context)
            }
        }
        text.enumerateAttribute(.sealTag, in: whole) { value, run, _ in
            if let icon = value as? Bool { drawCapsule(run, in: text, icon: icon, at: point, in: context) }
        }
        text.enumerateAttribute(.sealBullet, in: whole) { value, run, _ in
            if let level = value as? Int { drawBullet(run, level: level, at: point, in: context) }
        }
        text.enumerateAttribute(.sealCheckbox, in: whole) { value, run, _ in
            if let checked = value as? Bool { drawCheckbox(run, checked: checked, at: point, in: context) }
        }
    }

    private func glyphX(_ line: NSTextLineFragment, _ index: Int) -> CGFloat { GlyphGeometry.x(line, index) }

    private func drawCapsule(
        _ run: NSRange, in text: NSAttributedString, icon: Bool, at point: CGPoint, in context: CGContext
    ) {
        let symbol = icon ? symbolName(forTagIn: run, of: text) : nil
        for line in textLineFragments {
            let part = NSIntersectionRange(line.characterRange, run)
            guard part.length > 0 else { continue }
            let x0 = glyphX(line, part.location)
            // TextKit can drop the trailing kern at line ends; measure the visible glyph instead.
            let lastHidden =
                part.upperBound == run.upperBound && part.length > 1
                && (line.attributedString.attribute(.foregroundColor, at: part.upperBound - 1, effectiveRange: nil)
                    as? NSColor) == .clear
            let x1: CGFloat
            if lastHidden {
                x1 = glyphX(line, part.upperBound - 1)
            } else {
                let ns = line.attributedString.string as NSString
                let last = ns.rangeOfComposedCharacterSequence(at: part.upperBound - 1)
                let font =
                    line.attributedString.attribute(.font, at: last.location, effectiveRange: nil) as? NSFont
                    ?? Theme.font()
                let width = (ns.substring(with: last) as NSString).size(withAttributes: [.font: font]).width
                x1 = glyphX(line, last.location) + width
            }
            let b = line.typographicBounds
            let rect = CGRect(
                x: point.x + b.minX + x0 - Self.capsulePadX, y: point.y + b.minY - 2,
                width: (x1 - x0) + 2 * Self.capsulePadX, height: b.height - Theme.lineSpacing + 6)
            let radius = rect.height / 2
            context.setFillColor(Theme.capsuleFill.cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            if icon && part.location == run.location {
                let origin = CGPoint(x: point.x + b.minX + x0, y: rect.midY)
                if let symbol, drawSymbol(symbol, at: origin, in: context) { continue }
                drawTagIcon(at: origin, in: context)
            }
        }
    }

    private func symbolName(forTagIn run: NSRange, of text: NSAttributedString) -> String? {
        guard let tagSymbol else { return nil }
        let scalars = Array(text.attributedSubstring(from: run).string.unicodeScalars)
        return TextRules.scanTags(inLine: scalars).first.flatMap { tagSymbol($0.path) }
    }

    /// Centred where the drawn `#` sits; false when the symbol doesn't exist, so the `#` is drawn instead.
    private func drawSymbol(_ name: String, at point: CGPoint, in context: CGContext) -> Bool {
        let config = NSImage.SymbolConfiguration(pointSize: Theme.bodySize * 0.78, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.secondaryLabelColor]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        else { return false }
        let size = image.size
        let centerX = point.x + 7.5 * Theme.bodySize / 17
        let rect = CGRect(x: centerX - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        return true
    }

    private func drawTagIcon(at point: CGPoint, in context: CGContext) {
        let scale = Theme.bodySize / 17
        let x = point.x + 1 * scale, y = point.y
        context.setStrokeColor(NSColor.secondaryLabelColor.cgColor)
        context.setLineWidth(1.6 * scale)
        context.setLineCap(.round)
        for offset: CGFloat in [4, 10] {
            for (start, end): (CGFloat, CGFloat) in [(-7, -5), (-2, 2), (5, 7)] {
                context.move(to: CGPoint(x: x + offset * scale, y: y + start * scale))
                context.addLine(to: CGPoint(x: x + offset * scale, y: y + end * scale))
            }
        }
        for offset: CGFloat in [-3, 3] {
            context.move(to: CGPoint(x: x + scale, y: y + offset * scale))
            context.addLine(to: CGPoint(x: x + 13 * scale, y: y + offset * scale))
        }
        context.strokePath()
    }

    /// One rounded background per wrapped line. The right edge is the last visible glyph's end, since
    /// TextKit sometimes drops the kern that the next character's position would include.
    private func drawRun(
        _ run: NSRange, in text: NSAttributedString, fill: NSColor, padX: CGFloat, radius: CGFloat,
        at point: CGPoint, context: CGContext
    ) {
        context.setFillColor(fill.cgColor)
        let ns = text.string as NSString
        for line in textLineFragments {
            let part = NSIntersectionRange(line.characterRange, run)
            guard part.length > 0 else { continue }
            var last = part.upperBound - 1
            while last > part.location,
                (text.attribute(.foregroundColor, at: last, effectiveRange: nil) as? NSColor) == .clear
            {
                last -= 1
            }
            let font = text.attribute(.font, at: last, effectiveRange: nil) as? NSFont ?? Theme.font()
            let lastWidth = (ns.substring(with: NSRange(location: last, length: 1)) as NSString).size(withAttributes: [
                .font: font
            ]).width
            let x0 = glyphX(line, part.location)
            let x1 = glyphX(line, last) + lastWidth
            let b = line.typographicBounds
            let style = text.attribute(.paragraphStyle, at: part.location, effectiveRange: nil) as? NSParagraphStyle
            let spacing = style?.lineSpacing ?? Theme.lineSpacing
            let rect = CGRect(
                x: point.x + b.minX + x0 - padX, y: point.y + b.minY + 1,
                width: max(0, x1 - x0) + 2 * padX, height: b.height - spacing + 1)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
    }

    private func drawBullet(_ run: NSRange, level: Int, at point: CGPoint, in context: CGContext) {
        guard let line = textLineFragments.first(where: { NSLocationInRange(run.location, $0.characterRange) }) else {
            return
        }
        let x = point.x + line.typographicBounds.minX + line.locationForCharacter(at: run.location).x + 5
        let y = lineCenterY(line, at: point)
        let d = Theme.bulletSize
        let rect = CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
        let accent = Theme.accent.cgColor
        switch level {
        case 0:
            context.setFillColor(accent)
            context.fillEllipse(in: rect)
        case 1:
            context.setStrokeColor(accent)
            context.setLineWidth(1.5)
            context.strokeEllipse(in: rect.insetBy(dx: 0.75, dy: 0.75))
        default:
            context.setFillColor(accent)
            context.move(to: CGPoint(x: x, y: y - d / 2 - 1))
            context.addLine(to: CGPoint(x: x + d / 2 + 1, y: y))
            context.addLine(to: CGPoint(x: x, y: y + d / 2 + 1))
            context.addLine(to: CGPoint(x: x - d / 2 - 1, y: y))
            context.closePath()
            context.fillPath()
        }
    }

    private func drawCheckbox(_ run: NSRange, checked: Bool, at point: CGPoint, in context: CGContext) {
        guard let line = textLineFragments.first(where: { NSLocationInRange(run.location, $0.characterRange) }) else {
            return
        }
        let s = Theme.checkboxSize
        let x = point.x + line.typographicBounds.minX + line.locationForCharacter(at: run.location).x
        let y = lineCenterY(line, at: point)
        let rect = CGRect(x: x, y: y - s / 2, width: s, height: s)
        let path = CGPath(
            roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
        if checked {
            context.setStrokeColor(NSColor.secondaryLabelColor.withAlphaComponent(0.65).cgColor)
            context.setLineWidth(1.2)
            context.addPath(path)
            context.strokePath()
            context.setStrokeColor(NSColor.secondaryLabelColor.cgColor)
            context.setLineWidth(1.8)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.move(to: CGPoint(x: rect.minX + s * 0.27, y: rect.minY + s * 0.52))
            context.addLine(to: CGPoint(x: rect.minX + s * 0.43, y: rect.minY + s * 0.68))
            context.addLine(to: CGPoint(x: rect.minX + s * 0.74, y: rect.minY + s * 0.32))
            context.strokePath()
        } else {
            context.setStrokeColor(NSColor.labelColor.withAlphaComponent(0.40).cgColor)
            context.setLineWidth(1.5)
            context.addPath(path)
            context.strokePath()
        }
    }

    /// Layout space is flipped: the top corners sit at minY.
    private static func roundedRect(
        _ r: CGRect, topLeft: CGFloat, topRight: CGFloat, bottomRight: CGFloat, bottomLeft: CGFloat
    ) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + topLeft, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - topRight, y: r.minY))
        if topRight > 0 {
            p.addArc(
                tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + topRight),
                radius: topRight)
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottomRight))
        if bottomRight > 0 {
            p.addArc(
                tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - bottomRight, y: r.maxY),
                radius: bottomRight)
        }
        p.addLine(to: CGPoint(x: r.minX + bottomLeft, y: r.maxY))
        if bottomLeft > 0 {
            p.addArc(
                tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - bottomLeft),
                radius: bottomLeft)
        }
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + topLeft))
        if topLeft > 0 {
            p.addArc(
                tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + topLeft, y: r.minY),
                radius: topLeft)
        }
        p.closeSubpath()
        return p
    }
}
