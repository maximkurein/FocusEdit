import AppKit

/// A short notice at the bottom of the window ("Focus: Sentence", "Copied as HTML").
/// It fades by itself, never takes a click or the keyboard, and VoiceOver reads it.
/// Windows shows such notices in place of the word count (`notify` in `main.ts`).
final class Toast: NSVisualEffectView {

    private let label = NSTextField(labelWithString: "")
    private var hideTimer: Timer?
    private static let duration: TimeInterval = 1.4

    init() {
        super.init(frame: .zero)
        material = .popover
        state = .active
        blendingMode = .withinWindow
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ text: String, over host: NSView, dark: Bool) {
        appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        layer?.borderColor = (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.12).cgColor
        label.stringValue = text
        if superview !== host {
            removeFromSuperview()
            host.addSubview(self)
            NSLayoutConstraint.activate([
                centerXAnchor.constraint(equalTo: host.centerXAnchor),
                bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -28),
                widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor, constant: -40),
            ])
        }
        fade(to: 1, duration: 0.12)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: Self.duration, repeats: false) { [weak self] _ in
            self?.hide()
        }
    }

    private func hide() {
        hideTimer = nil
        fade(to: 0, duration: 0.25) { [weak self] in
            // Shown again while fading: stay.
            guard let self, self.hideTimer == nil else { return }
            self.removeFromSuperview()
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, then done: (() -> Void)? = nil) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = still ? 0 : duration
            animator().alphaValue = alpha
        }, completionHandler: done)
    }
}
