import SwiftUI
import UIKit

@MainActor
final class ScreenBrightnessController: ObservableObject {
    private(set) var session = ScreenBrightnessSession()
    private var displayLink: CADisplayLink?
    private var displayLinkProxy: DisplayLinkProxy?
    private var transitionStart = 0.0
    private var transitionTarget = 0.0
    private var transitionStartTime = 0.0
    private var transitionDuration = 0.24
    private let durationScale = 1.0
    private var isRestoringOriginalBrightness = false

    func activate(target: Double) {
        let screen = UIScreen.main
        _ = session.activate(currentBrightness: Double(screen.brightness), target: target)
        isRestoringOriginalBrightness = false
        transition(to: min(max(target, 0), 1))
    }

    func updateTarget(_ target: Double) {
        guard session.originalBrightness != nil else { return }
        isRestoringOriginalBrightness = false
        transition(to: min(max(target, 0), 1))
    }

    func deactivate() {
        guard let originalBrightness = session.originalBrightness else {
            stopTransition()
            return
        }
        isRestoringOriginalBrightness = true
        transition(to: originalBrightness)
    }

    private func transition(to target: Double) {
        let current = Double(UIScreen.main.brightness)
        stopTransition()
        guard abs(current - target) > 0.001 else {
            UIScreen.main.brightness = CGFloat(target)
            finishTransition()
            return
        }
        transitionStart = current
        transitionTarget = target
        transitionStartTime = CACurrentMediaTime()
        let distance = abs(target - current)
        transitionDuration = min(max(Double(distance) * 0.55, 0.12), 0.28) * durationScale
        let proxy = DisplayLinkProxy { [weak self] link in self?.step(link) }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.step(_:)))
        link.add(to: .main, forMode: .common)
        displayLinkProxy = proxy
        displayLink = link
    }

    private func step(_ link: CADisplayLink) {
        let progress = (CACurrentMediaTime() - transitionStartTime) / transitionDuration
        if progress >= 1 {
            UIScreen.main.brightness = CGFloat(transitionTarget)
            stopTransition()
            finishTransition()
            return
        }
        UIScreen.main.brightness = CGFloat(
            ScreenBrightnessPolicy.interpolate(
                from: transitionStart,
                to: transitionTarget,
                progress: progress
            )
        )
    }

    private func finishTransition() {
        guard isRestoringOriginalBrightness else { return }
        _ = session.deactivate()
        isRestoringOriginalBrightness = false
    }

    private func stopTransition() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
    }

    private final class DisplayLinkProxy: NSObject {
        private let callback: (CADisplayLink) -> Void

        init(callback: @escaping (CADisplayLink) -> Void) {
            self.callback = callback
        }

        @objc func step(_ link: CADisplayLink) {
            callback(link)
        }
    }
}
