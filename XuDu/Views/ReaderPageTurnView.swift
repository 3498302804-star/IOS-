import SwiftUI
import UIKit

struct ReaderPageTurnView: UIViewRepresentable {
    let text: NSAttributedString
    let backgroundColor: UIColor
    let pageInset: CGFloat
    let turnSequence: Int
    let style: ReaderTurnStyle
    let isForward: Bool

    func makeUIView(context: Context) -> PageTurnContainer {
        let container = PageTurnContainer(frame: .zero)
        container.display(self)
        return container
    }

    func updateUIView(_ container: PageTurnContainer, context: Context) {
        container.display(self)
    }

    static func dismantleUIView(_ container: PageTurnContainer, coordinator: Void) {
        container.settleTurn()
    }

    final class PageTurnContainer: UIView {
        private var currentPage: UITextView?
        private var outgoingPage: UITextView?
        private var displayedSequence: Int?
        private var displayedStyle: ReaderTurnStyle?
        private var displayedInset: CGFloat = 0
        private var laidOutSize: CGSize = .zero
        private var animator: UIViewPropertyAnimator?
        private var animationGeneration = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            clipsToBounds = true
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            isAccessibilityElement = true
            accessibilityTraits = .staticText
        }

        required init?(coder: NSCoder) {
            return nil
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard laidOutSize != bounds.size else { return }
            laidOutSize = bounds.size
            settleTurn()
            if let currentPage, bounds.width > 0, bounds.height > 0 {
                currentPage.layoutManager.ensureLayout(for: currentPage.textContainer)
            }
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // 将点击和拖动交给外层阅读器。
            nil
        }

        func display(_ input: ReaderPageTurnView) {
            let sequenceChanged = displayedSequence.map { $0 != input.turnSequence } ?? false
            let textChanged = currentPage?.attributedText?.isEqual(to: input.text) != true
            let colorChanged = backgroundColor?.isEqual(input.backgroundColor) != true
            let inset = max(0, input.pageInset)
            let styleChanged = displayedStyle != input.style
            guard sequenceChanged || textChanged || colorChanged || inset != displayedInset || styleChanged else { return }

            settleTurn()
            displayedSequence = input.turnSequence
            displayedStyle = input.style
            displayedInset = inset
            backgroundColor = input.backgroundColor
            accessibilityLabel = input.text.string

            if sequenceChanged, textChanged, input.style != .none, input.style != .vertical,
               !UIAccessibility.isReduceMotionEnabled, bounds.width > 1, bounds.height > 1,
               let oldPage = currentPage {
                let newPage = makePage()
                prepare(newPage, text: input.text, color: input.backgroundColor)
                addSubview(newPage)
                currentPage = newPage
                animateTurn(from: oldPage, to: newPage, style: input.style, isForward: input.isForward)
            } else {
                let page = currentPage ?? makePage()
                prepare(page, text: input.text, color: input.backgroundColor)
                if currentPage == nil { addSubview(page) }
                currentPage = page
            }
        }

        private func makePage() -> UITextView {
            let page = UITextView(usingTextLayoutManager: false)
            page.isEditable = false
            page.isSelectable = false
            page.isScrollEnabled = false
            page.isUserInteractionEnabled = false
            page.accessibilityElementsHidden = true
            page.contentInsetAdjustmentBehavior = .never
            page.textContainer.lineFragmentPadding = 0
            page.layoutManager.usesFontLeading = true
            return page
        }

        private func prepare(_ page: UITextView, text: NSAttributedString, color: UIColor) {
            page.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            page.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            page.frame = bounds
            page.backgroundColor = color
            page.textContainerInset = UIEdgeInsets(
                top: displayedInset, left: displayedInset, bottom: displayedInset, right: displayedInset
            )
            if page.attributedText?.isEqual(to: text) != true { page.attributedText = text }
            page.setContentOffset(.zero, animated: false)
            if bounds.width > 0, bounds.height > 0 {
                page.layoutIfNeeded()
                page.layoutManager.ensureLayout(for: page.textContainer)
            }
        }

        private func animateTurn(from oldPage: UITextView, to newPage: UITextView, style: ReaderTurnStyle, isForward: Bool) {
            outgoingPage = oldPage
            let direction: CGFloat = isForward ? 1 : -1
            let distance = bounds.width * direction
            let duration: TimeInterval = style == .pageCurl ? 0.46 : 0.32
            let pageAnimator = UIViewPropertyAnimator(duration: duration, curve: .easeInOut)

            switch style {
            case .pageCurl:
                // 新页先铺在下方，再转动旧页，转动期间始终有正文承接。
                sendSubviewToBack(newPage)
                oldPage.layer.anchorPoint = CGPoint(x: isForward ? 0 : 1, y: 0.5)
                oldPage.layer.position = CGPoint(x: isForward ? bounds.minX : bounds.maxX, y: bounds.midY)
                oldPage.layer.isDoubleSided = false
                var perspective = CATransform3DIdentity
                perspective.m34 = -1 / max(bounds.width * 3, 1)
                let rotation: CGFloat = isForward ? -.pi / 2 : .pi / 2
                let folded = CATransform3DRotate(perspective, rotation, 0, 1, 0)
                pageAnimator.addAnimations { oldPage.layer.transform = folded }
            case .cover:
                newPage.transform = CGAffineTransform(translationX: distance, y: 0)
                pageAnimator.addAnimations { newPage.transform = .identity }
            case .slide:
                newPage.transform = CGAffineTransform(translationX: distance, y: 0)
                pageAnimator.addAnimations {
                    oldPage.transform = CGAffineTransform(translationX: -distance, y: 0)
                    newPage.transform = .identity
                }
            case .vertical, .none:
                settleTurn()
                return
            }

            let generation = animationGeneration
            pageAnimator.addCompletion { [weak self] _ in
                guard let self, self.animationGeneration == generation else { return }
                self.animator = nil
                self.settleTurn()
            }
            animator = pageAnimator
            pageAnimator.startAnimation()
        }

        func settleTurn() {
            animationGeneration &+= 1
            animator?.stopAnimation(true)
            animator = nil
            UIView.performWithoutAnimation {
                currentPage?.transform = .identity
                currentPage?.layer.transform = CATransform3DIdentity
                currentPage?.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                currentPage?.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
                currentPage?.layer.isDoubleSided = true
                currentPage?.frame = bounds
                if let outgoingPage {
                    outgoingPage.transform = .identity
                    outgoingPage.layer.transform = CATransform3DIdentity
                    outgoingPage.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                    outgoingPage.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
                    outgoingPage.layer.isDoubleSided = true
                    outgoingPage.removeFromSuperview()
                }
            }
            outgoingPage = nil
        }
    }
}
