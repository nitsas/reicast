import AppKit

/// Borderless, non-activating HUD panel that appears instantaneously over any desktop Space or full-screen app.
public final class LauncherPanel: NSPanel {
    public var onResignKeyPanel: (() -> Void)?

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.appearance = NSAppearance(named: .darkAqua)
        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle
        ]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { true }

    override public func resignKey() {
        super.resignKey()
        onResignKeyPanel?()
    }

    /// Positions the panel horizontally centered in the upper third of the screen containing the mouse pointer.
    public func positionForLaunch(height: CGFloat) {
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        let screenFrame = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = 680
        let x = round(screenFrame.midX - width / 2.0)
        // Anchor top edge ~18% below the top of the active screen so resizing height grows downward cleanly
        let topY = round(screenFrame.maxY - min(180, screenFrame.height * 0.18))
        let y = topY - height

        self.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    /// Keeps the top edge anchored in place as results change height while typing.
    public func resizeKeepingTopAnchor(newHeight: CGFloat) {
        var frame = self.frame
        guard abs(frame.height - newHeight) > 0.5 else { return }
        let topY = frame.maxY
        frame.size.height = newHeight
        frame.origin.y = topY - newHeight
        self.setFrame(frame, display: true)
    }
}
