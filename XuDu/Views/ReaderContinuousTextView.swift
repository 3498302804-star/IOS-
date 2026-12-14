import SwiftUI
import UIKit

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
        update(
            textView,
            context: context.coordinator,
            shouldRestorePosition: needsPositionRestore
        )
        if documentChanged { context.coordinator.resetReportedPosition(to: initialPosition) }
        context.coordinator.lastDocumentGeneration = documentGeneration
        if context.coordinator.lastScrollGeneration != scrollGeneration {
            context.coordinator.resetReportedPosition(to: initialPosition)
        }
        context.coordinator.lastScrollGeneration = scrollGeneration
        context.coordinator.lastRenderKey = renderKey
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
        let layoutChanged = textNeedsUpdate || textView.textContainerInset != inset
        textView.backgroundColor = .clear
        textView.textContainerInset = inset
        if layoutChanged {
            let offset = textView.contentOffset
            UIView.performWithoutAnimation {
                if let attributedText { textView.attributedText = attributedText }
                textView.layoutIfNeeded()
                textView.setContentOffset(offset, animated: false)
            }
        }
        context.lastRenderKey = renderKey
        guard shouldRestorePosition else { return }
        DispatchQueue.main.async {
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
        let targetY = max(glyphRect.minY + contentTop, 0)
        textView.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ReaderContinuousTextView
        var lastDocumentGeneration: Int
        var lastScrollGeneration: Int
        var lastRenderKey: ReaderTextRenderKey?
        private var scrollPositionCoalescer: ReaderScrollPositionCoalescer
        private var positionFlushTask: Task<Void, Never>?

        init(_ parent: ReaderContinuousTextView) {
            self.parent = parent
            lastDocumentGeneration = parent.documentGeneration
            lastScrollGeneration = parent.scrollGeneration
            lastRenderKey = nil
            scrollPositionCoalescer = ReaderScrollPositionCoalescer(initialPosition: parent.initialPosition)
        }

        deinit {
            positionFlushTask?.cancel()
        }

        func resetReportedPosition(to position: ReadingPosition) {
            positionFlushTask?.cancel()
            positionFlushTask = nil
            scrollPositionCoalescer.reset(to: position)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let textView = scrollView as? UITextView,
                  !parent.paragraphs.isEmpty,
                  textView.textStorage.length > 0 else { return }
            if lastDocumentGeneration != parent.documentGeneration {
                lastDocumentGeneration = parent.documentGeneration
                resetReportedPosition(to: parent.initialPosition)
            }
            let point = CGPoint(
                x: 1,
                y: max(textView.contentOffset.y - textView.textContainerInset.top + 1, 0)
            )
            let glyph = textView.layoutManager.glyphIndex(for: point, in: textView.textContainer)
            let character = textView.layoutManager.characterIndexForGlyph(at: glyph)
            let position = ReaderTextPositionMap.position(
                forUTF16Offset: character,
                paragraphs: parent.paragraphs,
                chapter: parent.chapter
            )
            scrollPositionCoalescer.enqueue(position)
            guard positionFlushTask == nil else { return }
            positionFlushTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, !Task.isCancelled else { return }
                let latestPosition = self.scrollPositionCoalescer.takePending()
                self.positionFlushTask = nil
                if let latestPosition { self.parent.onPositionChange(latestPosition) }
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard !decelerate else { return }
            flushPendingPosition()
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            flushPendingPosition()
        }

        private func flushPendingPosition() {
            positionFlushTask?.cancel()
            positionFlushTask = nil
            guard let latestPosition = scrollPositionCoalescer.takePending() else { return }
            parent.onPositionChange(latestPosition)
        }
    }
}
