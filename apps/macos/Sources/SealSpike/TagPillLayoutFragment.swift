import AppKit

/// Draws a rounded "pill" behind every run marked with `.sealTag`, then the text on top.
/// NSAttributedString backgrounds are square-cornered, so this is done in the layout fragment.
final class TagPillLayoutFragment: NSTextLayoutFragment {
    private static let padX: CGFloat = 4

    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.insetBy(dx: -(Self.padX + 2), dy: -2)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        let t0 = Profile.now()
        defer { Profile.pillNs += Profile.now() - t0; Profile.pillCalls += 1 }  // includes super.draw
        if let paragraph = textElement as? NSTextParagraph {
            let text = paragraph.attributedString
            context.saveGState()
            context.setFillColor(Theme.tagBackground.cgColor)
            text.enumerateAttribute(.sealTag, in: NSRange(location: 0, length: text.length)) { value, run, _ in
                guard value != nil else { return }
                for line in textLineFragments {
                    let part = NSIntersectionRange(line.characterRange, run)
                    guard part.length > 0 else { continue }
                    let x0 = line.locationForCharacter(at: part.location).x
                    let x1 = line.locationForCharacter(at: part.location + part.length).x
                    let b = line.typographicBounds
                    let rect = CGRect(
                        x: point.x + b.minX + x0 - Self.padX,
                        y: point.y + b.minY + 1,
                        width: (x1 - x0) + 2 * Self.padX,
                        height: b.height - 2
                    )
                    let r = rect.height / 2
                    context.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
                    context.fillPath()
                }
            }
            context.restoreGState()
        }
        super.draw(at: point, in: context)
    }
}
