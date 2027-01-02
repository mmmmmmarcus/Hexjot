import UIKit

/// Only horizontal rules scroll with the text. The vertical margin belongs to the page.
final class NotePaperView: UIView {
    var ruleColor: UIColor? {
        didSet { applyInk() }
    }

    private let rules = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.addSublayer(rules)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: NotePaperView, _) in
            view.applyInk()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("NotePaperView is built in code")
    }

    /// `band` and `ruleOffsets` are in the editor's content coordinates; every rule is pixel-snapped there and two device pixels wide.
    func show(band: CGRect, ruleOffsets: [CGFloat], scale: CGFloat) {
        let stroke = NotePaperRules.strokeWidth(scale: scale)
        let rulePath = CGMutablePath()
        for y in ruleOffsets {
            let snapped = NotePaperRules.snapped(y, scale: scale)
            rulePath.addRect(
                CGRect(x: 0, y: snapped - stroke / 2 - band.minY, width: band.width, height: stroke))
        }
        // The keyboard's inset change lays the editor out inside an animation block; the page must not glide after it.
        UIView.performWithoutAnimation { frame = band }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rules.frame = bounds
        rules.path = rulePath
        CATransaction.commit()
    }

    private func applyInk() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rules.fillColor = ruleColor?.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }
}
