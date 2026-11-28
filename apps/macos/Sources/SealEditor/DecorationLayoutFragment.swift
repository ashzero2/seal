import AppKit

/// Draws everything the design adds around the text, then the text on top:
///  - a rounded block behind fenced code
///  - the bar beside a block quote
///  - capsules behind tags
///  - dots / rings / diamonds in place of `-` list markers
///  - rounded checkboxes in place of `[ ]` / `[x]`
///
/// The text storage stays plain markdown; the syntax characters those replace are invisible and
/// zero-width (see `MarkdownStyler`), and this fragment paints over them.
final class DecorationLayoutFragment: NSTextLayoutFragment {
    /// Horizontal padding of a tag capsule. `MarkdownStyler` adds the same amount of spacing around
    /// tags so neighbouring capsules do not touch.
    static let capsulePadX: CGFloat = 5

    override var renderingSurfaceBounds: CGRect {
        // dy: room for a quote bar drawn half a line spacing below the fragment (see the quote bar).
        let base = super.renderingSurfaceBounds.insetBy(
            dx: -(Self.capsulePadX + 2), dy: -(Theme.blockLineSpacing / 2 + 2))
        // Code blocks and quote bars are drawn across the whole text column, wider than the
        // fragment's own (text-sized) frame, so the surface has to cover the column too.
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

    /// The text column's left and right edges in this fragment's coordinate space.
    ///
    /// A fragment draws in its own space (origin 0,0), but its frame is only as wide as its text and
    /// starts at `lineFragmentPadding + the paragraph's indent` in the container. So the column
    /// edges relative to the fragment are measured from `frame.origin.x`, not from zero.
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
        // The line box includes the extra line spacing below the glyphs; centre on the glyphs,
        // then nudge down: x-height text looks centred a little below the geometric middle of
        // the ascender-to-descender box.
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

        // Fenced code block: one rounded rectangle across the lines of the block.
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
            // TextKit 2 puts a line's spacing *above* its glyphs, so the fragment's full height,
            // shifted down by half the spacing, centres the bar on the text. Quote lines have no
            // paragraph spacing, so each bar starts exactly where the one above ends.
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

        // Per-attribute enumeration (not `enumerateAttributes`): that API splits ranges wherever
        // *any* attribute changes, e.g. at the spacing kern on a tag's last character, and a split
        // tag would be drawn as two overlapping capsules.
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
            if value != nil { drawCapsule(run, at: point, in: context) }
        }
        text.enumerateAttribute(.sealBullet, in: whole) { value, run, _ in
            if let level = value as? Int { drawBullet(run, level: level, at: point, in: context) }
        }
        text.enumerateAttribute(.sealCheckbox, in: whole) { value, run, _ in
            if let checked = value as? Bool { drawCheckbox(run, checked: checked, at: point, in: context) }
        }
    }

    private func drawCapsule(_ run: NSRange, at point: CGPoint, in context: CGContext) {
        context.setFillColor(Theme.capsuleFill.cgColor)
        for line in textLineFragments {
            let part = NSIntersectionRange(line.characterRange, run)
            guard part.length > 0 else { continue }
            let x0 = line.locationForCharacter(at: part.location).x
            // The end location includes the spacing kern the styler adds after the tag; the capsule
            // should wrap the text plus its own padding only.
            // A hidden closing "#" ends the visible tag at its *start*: measuring to its end relies
            // on its negative kern, which TextKit drops on the last glyph of a line.
            let lastHidden =
                part.upperBound == run.upperBound && part.length > 1
                && (line.attributedString.attribute(.foregroundColor, at: part.upperBound - 1, effectiveRange: nil)
                    as? NSColor) == .clear
            let x1 =
                lastHidden
                ? line.locationForCharacter(at: part.upperBound - 1).x
                : line.locationForCharacter(at: part.location + part.length).x
                    - (part.upperBound == run.upperBound ? Self.capsulePadX : 0)
            let b = line.typographicBounds
            let rect = CGRect(
                x: point.x + b.minX + x0 - Self.capsulePadX, y: point.y + b.minY + 1,
                width: (x1 - x0) + 2 * Self.capsulePadX, height: b.height - Theme.lineSpacing + 1)
            let radius = rect.height / 2
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
    }

    /// A rounded background behind a run (inline code, highlight), one piece per line it wraps
    /// onto. The right edge is the last *visible* glyph's end, measured directly rather than from
    /// the next character's position, which would include kern that TextKit sometimes drops.
    private func drawRun(
        _ run: NSRange, in text: NSAttributedString, fill: NSColor, padX: CGFloat, radius: CGFloat,
        at point: CGPoint, context: CGContext
    ) {
        context.setFillColor(fill.cgColor)
        let ns = text.string as NSString
        for line in textLineFragments {
            let part = NSIntersectionRange(line.characterRange, run)
            guard part.length > 0 else { continue }
            // Skip hidden characters at the end (a closing ` that is invisible and zero-width).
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
            let x0 = line.locationForCharacter(at: part.location).x
            let x1 = line.locationForCharacter(at: last).x + lastWidth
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

    /// Level 0: filled dot. Level 1: ring. Level 2+: diamond.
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
            context.setFillColor(Theme.accent.cgColor)
            context.addPath(path)
            context.fillPath()
            context.setStrokeColor(NSColor.white.cgColor)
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

    /// A rounded rectangle with independently rounded corners (y grows downward in layout space).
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
