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
        // UITextView 会规范化文字属性；判断重复渲染时应比较两次输入，而非读回排版结果。
        private var displayedText: NSAttributedString?
        private var displayedSequence: Int?
        private var displayedStyle: ReaderTurnStyle?
        private var displayedInset: CGFloat = 0
        private var laidOutSize: CGSize = .zero
        private var animationGeneration = 0
        private let turnAnimationKey = "readerTurn.transform"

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
            updatePageGeometry()
        }

        private func updatePageGeometry() {
            guard laidOutSize != bounds.size else { return }
            let widthChanged = laidOutSize.width != bounds.width
            laidOutSize = bounds.size
            // 工具栏显隐只改变高度，不应打断正在播放的翻页。
            if widthChanged, outgoingPage != nil { settleTurn() }
            UIView.performWithoutAnimation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for page in [currentPage, outgoingPage].compactMap({ $0 }) {
                    page.bounds.size = bounds.size
                    let anchor = page.layer.anchorPoint
                    page.layer.position = CGPoint(
                        x: bounds.minX + bounds.width * anchor.x,
                        y: bounds.minY + bounds.height * anchor.y
                    )
                    if page.layer.shadowOpacity > 0 {
                        page.layer.shadowPath = UIBezierPath(rect: page.bounds).cgPath
                    }
                }
                CATransaction.commit()
            }
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // 将点击和拖动交给外层阅读器。
            nil
        }

        func display(_ input: ReaderPageTurnView, reduceMotion: Bool? = nil) {
            updatePageGeometry()
            let sequenceChanged = displayedSequence.map { $0 != input.turnSequence } ?? false
            let textChanged = displayedText?.isEqual(to: input.text) != true
            let colorChanged = backgroundColor?.isEqual(input.backgroundColor) != true
            let inset = max(0, input.pageInset)
            let styleChanged = displayedStyle != input.style
            let reduced = reduceMotion ?? UIAccessibility.isReduceMotionEnabled
            if reduced, outgoingPage != nil { settleTurn() }
            guard sequenceChanged || textChanged || colorChanged || inset != displayedInset || styleChanged else { return }

            // 翻页期间，SwiftUI 可能再次提交同一页。只刷新新页的样式，不要移除正在播放的图层。
            if outgoingPage != nil, !sequenceChanged, !styleChanged, inset == displayedInset,
               displayedText?.string == input.text.string, let page = currentPage {
                if colorChanged {
                    backgroundColor = input.backgroundColor
                    page.backgroundColor = input.backgroundColor
                }
                if textChanged {
                    displayedText = NSAttributedString(attributedString: input.text)
                    page.attributedText = input.text
                }
                return
            }

            settleTurn()
            displayedText = NSAttributedString(attributedString: input.text)
            displayedSequence = input.turnSequence
            displayedStyle = input.style
            displayedInset = inset
            backgroundColor = input.backgroundColor
            accessibilityLabel = input.text.string

            let animation = input.style.animation(
                isForward: input.isForward,
                reduceMotion: reduced
            )
            if sequenceChanged, animation.kind != .none,
               bounds.width > 1, bounds.height > 1,
               let oldPage = currentPage {
                let newPage = makePage()
                prepare(newPage, text: input.text, color: input.backgroundColor)
                addSubview(newPage)
                currentPage = newPage
                animateTurn(from: oldPage, to: newPage, animation: animation)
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

        private func animateTurn(from oldPage: UITextView, to newPage: UITextView, animation: ReaderTurnAnimation) {
            outgoingPage = oldPage
            let direction: CGFloat = animation.direction == .forward ? 1 : -1
            let distance = bounds.width * direction
            let generation = animationGeneration
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.animationGeneration == generation else { return }
                    self.settleTurn()
                }
            }

            switch animation.kind {
            case .pageCurl:
                // 下一页始终铺在下方，旧页绕页边立起，而不是横移。
                sendSubviewToBack(newPage)
                oldPage.layer.anchorPoint = CGPoint(x: direction > 0 ? 0 : 1, y: 0.5)
                oldPage.layer.position = CGPoint(x: direction > 0 ? bounds.minX : bounds.maxX, y: bounds.midY)
                setTurnShadow(on: oldPage, offset: 8 * direction)
                let curl = CAKeyframeAnimation(keyPath: "transform")
                curl.values = [0.0, 0.38, 0.82, 1.0].map { fraction in
                    var perspective = CATransform3DIdentity
                    perspective.m34 = -1 / max(bounds.width * 2.2, 1)
                    let rotation = -direction * .pi * 0.498 * CGFloat(fraction)
                    return NSValue(caTransform3D: CATransform3DRotate(perspective, rotation, 0, 1, 0))
                }
                addTurnAnimation(curl, to: oldPage, duration: animation.duration)
            case .cover:
                setTurnShadow(on: newPage, offset: -8 * direction)
                addTranslation(to: newPage, from: distance, to: 0, duration: animation.duration)
            case .slide:
                addTranslation(to: newPage, from: distance, to: 0, duration: animation.duration)
                addTranslation(to: oldPage, from: 0, to: -distance, duration: animation.duration)
            case .none:
                break
            }
            CATransaction.commit()
        }

        private func setTurnShadow(on page: UITextView, offset: CGFloat) {
            page.layer.masksToBounds = false
            page.layer.shadowPath = UIBezierPath(rect: page.bounds).cgPath
            page.layer.shadowColor = UIColor.black.cgColor
            page.layer.shadowOpacity = 0.32
            page.layer.shadowRadius = 14
            page.layer.shadowOffset = CGSize(width: offset, height: 0)
        }

        private func addTranslation(to page: UITextView, from start: CGFloat, to end: CGFloat, duration: TimeInterval) {
            let translation = CABasicAnimation(keyPath: "transform")
            translation.fromValue = NSValue(caTransform3D: CATransform3DMakeTranslation(start, 0, 0))
            translation.toValue = NSValue(caTransform3D: CATransform3DMakeTranslation(end, 0, 0))
            addTurnAnimation(translation, to: page, duration: duration)
        }

        private func addTurnAnimation(_ animation: CAPropertyAnimation, to page: UITextView, duration: TimeInterval) {
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            page.layer.add(animation, forKey: turnAnimationKey)
        }

        func settleTurn() {
            animationGeneration &+= 1
            UIView.performWithoutAnimation {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                outgoingPage?.layer.removeAnimation(forKey: turnAnimationKey)
                outgoingPage?.removeFromSuperview()
                currentPage?.layer.removeAnimation(forKey: turnAnimationKey)
                currentPage?.layer.shadowOpacity = 0
                currentPage?.layer.shadowPath = nil
                currentPage?.layer.masksToBounds = true
                currentPage?.layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                currentPage?.frame = bounds
                CATransaction.commit()
            }
            outgoingPage = nil
        }
    }
}
