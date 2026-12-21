import SwiftUI
import UIKit

extension UITextView {
    var isScrollInProgress: Bool { isTracking || isDragging || isDecelerating }
}

struct ReaderContinuousTextView: UIViewRepresentable {
    let paragraphs: [String]
    let chapter: Int
    let font: UIFont
    let textColor: UIColor
    let lineSpacing: CGFloat
    let paragraphSpacing: CGFloat
    let pageInset: CGFloat
    let highlightedPosition: ReadingPosition?
    let highlightedLength: Int?
    let initialPosition: ReadingPosition
    let onPositionChange: (ReadingPosition) -> Void
    let onViewReady: (UITextView) -> Void
    let onManualScroll: () -> Void
    let documentGeneration: Int
    let scrollGeneration: Int
    let renderKey: ReaderTextRenderKey

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView(usingTextLayoutManager: false)
        textView.delegate = context.coordinator
        textView.isEditable = false
        textView.isSelectable = false
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(
            top: pageInset, left: pageInset, bottom: pageInset, right: pageInset
        )
        textView.textContainer.lineFragmentPadding = 0
        textView.contentInsetAdjustmentBehavior = .never
        textView.alwaysBounceVertical = false
        textView.keyboardDismissMode = .none
        textView.accessibilityLabel = "章节正文"
        DispatchQueue.main.async { onViewReady(textView) }
        update(textView, context: context.coordinator, shouldRestorePosition: true)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        let documentChanged = context.coordinator.lastDocumentGeneration != documentGeneration
        let needsPositionRestore = documentChanged || context.coordinator.lastScrollGeneration != scrollGeneration
        if needsPositionRestore { context.coordinator.resetReportedPosition(to: initialPosition) }
        if documentChanged { context.coordinator.invalidateOffsetIndex() }
        context.coordinator.lastDocumentGeneration = documentGeneration
        context.coordinator.lastScrollGeneration = scrollGeneration
        update(textView, context: context.coordinator, shouldRestorePosition: needsPositionRestore)
        if documentChanged {
            DispatchQueue.main.async { onViewReady(textView) }
        }
    }

    private func update(_ textView: UITextView, context: Coordinator, shouldRestorePosition: Bool) {
        let textNeedsUpdate = context.lastRenderKey != renderKey
        var attributedText: NSAttributedString?
        if textNeedsUpdate {
            let documentText = ReaderTextPositionMap.documentText(paragraphs: paragraphs)
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineSpacing = lineSpacing
            paragraphStyle.paragraphSpacing = paragraphSpacing
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor,
                .paragraphStyle: paragraphStyle
            ]
            let renderedText = NSMutableAttributedString(string: documentText, attributes: attributes)
            if let highlightedPosition,
               highlightedPosition.chapter == chapter,
               let highlightedLength, highlightedLength > 0 {
                let start = min(
                    ReaderTextPositionMap.utf16Offset(for: highlightedPosition, paragraphs: paragraphs),
                    renderedText.length
                )
                let length = min(highlightedLength, max(renderedText.length - start, 0))
                if length > 0 {
                    renderedText.addAttributes([
                        .backgroundColor: UIColor.systemYellow.withAlphaComponent(0.52),
                        .foregroundColor: textColor
                    ], range: NSRange(location: start, length: length))
                }
            }
            attributedText = renderedText
        }

        let inset = UIEdgeInsets(top: pageInset, left: pageInset, bottom: pageInset, right: pageInset)
        if textNeedsUpdate || textView.textContainerInset != inset {
            let offset = textView.contentOffset
            UIView.performWithoutAnimation {
                if textView.textContainerInset != inset { textView.textContainerInset = inset }
                if let attributedText { textView.attributedText = attributedText }
                textView.layoutIfNeeded()
                if textView.contentOffset != offset { textView.setContentOffset(offset, animated: false) }
            }
        }
        context.lastRenderKey = renderKey
        guard shouldRestorePosition else { return }
        DispatchQueue.main.async { [weak textView, weak context] in
            guard let textView, let context,
                  context.lastDocumentGeneration == documentGeneration,
                  context.lastScrollGeneration == scrollGeneration else { return }
            Self.scroll(textView, to: initialPosition, paragraphs: paragraphs)
        }
    }

    static func scroll(_ textView: UITextView, to position: ReadingPosition, paragraphs: [String]) {
        guard !paragraphs.isEmpty else { return }
        textView.layoutIfNeeded()
        let offset = ReaderTextPositionMap.utf16Offset(for: position, paragraphs: paragraphs)
        let boundedOffset = min(max(offset, 0), max(textView.textStorage.length - 1, 0))
        guard textView.textStorage.length > 0 else { return }
        let glyph = textView.layoutManager.glyphIndexForCharacter(at: boundedOffset)
        let glyphRect = textView.layoutManager.boundingRect(
            forGlyphRange: NSRange(location: glyph, length: 1),
            in: textView.textContainer
        )
        let contentTop = -textView.adjustedContentInset.top
        let contentBottom = max(contentTop, textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
        let glyphY = offset == 0 ? contentTop : glyphRect.minY + textView.textContainerInset.top
        let targetY = min(max(glyphY, contentTop), contentBottom)
        textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: targetY), animated: false)
    }

    @MainActor
    final class AutoScrollController {
        private weak var textView: UITextView?
        private var displayLink: CADisplayLink?
        private var displayLinkProxy: DisplayLinkProxy?
        private var interval: Double = 0
        private var motion = ReaderScrollMotion()
        private var onChapterEnd: (() -> Void)?

        func attach(to textView: UITextView) {
            if self.textView !== textView, displayLink != nil { stop() }
            self.textView = textView
        }

        func start(interval: Double, onChapterEnd: @escaping () -> Void) {
            stop()
            guard interval.isFinite, interval > 0, let textView else { return }
            self.interval = interval
            self.onChapterEnd = onChapterEnd
            let proxy = DisplayLinkProxy(controller: self)
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.step(_:)))
            let screen = textView.window?.screen ?? UIScreen.main
            let maximum = Float(screen.maximumFramesPerSecond)
            if maximum > 60 {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
            }
            link.add(to: .main, forMode: .common)
            displayLinkProxy = proxy
            displayLink = link
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            displayLinkProxy = nil
            interval = 0
            resetMotion()
            onChapterEnd = nil
        }

        private func resetMotion() {
            motion = ReaderScrollMotion()
            if let layer = textView?.layer, !CATransform3DIsIdentity(layer.sublayerTransform) {
                UIView.performWithoutAnimation { layer.sublayerTransform = CATransform3DIdentity }
            }
        }

        fileprivate func advance(_ link: CADisplayLink) {
            guard link === displayLink else { return }
            advance(timestamp: link.timestamp, targetTimestamp: link.targetTimestamp)
        }

        func advance(timestamp: TimeInterval, targetTimestamp: TimeInterval) {
            guard interval > 0 else { return }
            guard let textView else { stop(); return }
            // 手指按下时立即交还原生滚动，不把图层偏移带入拖动或惯性。
            guard !textView.isScrollInProgress else { resetMotion(); return }
            let height = textView.bounds.height
            let contentHeight = textView.contentSize.height
            switch motion.advance(
                visibleOffset: Double(textView.contentOffset.y),
                viewportHeight: Double(height), contentHeight: Double(contentHeight),
                timestamp: timestamp, targetTimestamp: targetTimestamp, interval: interval
            ) {
            case .scroll(let y):
                render(CGFloat(y), in: textView, bottom: contentHeight - height)
            case .chapterEnd:
                let onChapterEnd = self.onChapterEnd
                stop()
                onChapterEnd?()
            case .none:
                return
            }
        }

        private func render(_ y: CGFloat, in textView: UITextView, bottom: CGFloat) {
            // 原生视口按像素移动，余量由同一帧的图层合成补齐。不要对每帧叠加滚动动画。
            let scale = max(textView.contentScaleFactor, 1)
            let aligned = min((y * scale).rounded() / scale, bottom)
            if textView.contentOffset.y != aligned {
                textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: aligned), animated: false)
            }
            let remainder = textView.contentOffset.y - y
            // 重排或外部跳转导致视口突变时，不把整段距离当成小数余量。
            let translation = abs(remainder) <= 0.5 ? remainder : 0
            UIView.performWithoutAnimation {
                textView.layer.sublayerTransform = CATransform3DMakeTranslation(0, translation, 0)
            }
        }

        private final class DisplayLinkProxy: NSObject {
            weak var controller: AutoScrollController?

            init(controller: AutoScrollController) {
                self.controller = controller
            }

            @MainActor
            @objc func step(_ link: CADisplayLink) {
                controller?.advance(link)
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ReaderContinuousTextView
        var lastDocumentGeneration: Int
        var lastScrollGeneration: Int
        var lastRenderKey: ReaderTextRenderKey?
        private var scrollPositionCoalescer: ReaderScrollPositionCoalescer
        private var offsetIndex: ReaderChapterOffsetIndex?
        private var indexedChapter: Int?
        private var lastPositionReportTime: TimeInterval = 0

        init(_ parent: ReaderContinuousTextView) {
            self.parent = parent
            lastDocumentGeneration = parent.documentGeneration
            lastScrollGeneration = parent.scrollGeneration
            lastRenderKey = nil
            scrollPositionCoalescer = ReaderScrollPositionCoalescer(initialPosition: parent.initialPosition)
        }

        func resetReportedPosition(to position: ReadingPosition) {
            scrollPositionCoalescer.reset(to: position)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let textView = scrollView as? UITextView,
                  !textView.isScrollInProgress else { return }
            // 原生手势/减速路径不做 TextKit 命中查询；自动滚动只低频同步阅读位置。
            let now = CACurrentMediaTime()
            guard now - lastPositionReportTime >= 0.4 else { return }
            lastPositionReportTime = now
            reportPosition(in: textView)
        }

        private func reportPosition(in textView: UITextView) {
            guard !parent.paragraphs.isEmpty, textView.textStorage.length > 0 else { return }
            if indexedChapter != parent.chapter || offsetIndex == nil {
                offsetIndex = ReaderChapterOffsetIndex(paragraphs: parent.paragraphs)
                indexedChapter = parent.chapter
            }
            let layout = textView.layoutManager
            let point = CGPoint(
                x: 1,
                y: max(textView.contentOffset.y - textView.textContainerInset.top + 1, 0)
            )
            let glyph = layout.glyphIndex(for: point, in: textView.textContainer)
            guard glyph < layout.numberOfGlyphs,
                  let position = offsetIndex?.position(
                      forUTF16Offset: layout.characterIndexForGlyph(at: glyph),
                      chapter: parent.chapter
                  ) else { return }
            scrollPositionCoalescer.enqueue(position)
            if let latest = scrollPositionCoalescer.takePending() { parent.onPositionChange(latest) }
        }

        func invalidateOffsetIndex() {
            indexedChapter = nil
            offsetIndex = nil
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            parent.onManualScroll()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { flushPosition(in: scrollView) }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            flushPosition(in: scrollView)
        }

        func flushPosition(in scrollView: UIScrollView) {
            if let textView = scrollView as? UITextView { reportPosition(in: textView) }
        }
    }
}
