// 移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import AppKit
import SwiftUI

/// NSHostingView 默认的箭头光标会盖掉十字光标，这里把两条光标管理路径都拦截。
private final class CrosshairHostingView: NSHostingView<SelectionOverlayView> {
    deinit {}

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.crosshair.set()
    }
}

/// 覆盖整块屏幕的透明浮层：拖拽选框后回调选区（SwiftUI 坐标系，左上角原点，单位 pt）。
final class SelectionOverlayWindow: NSWindow {
    private var completion: ((CGRect?) -> Void)?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        ignoresMouseEvents = false
    }

    func show(on screen: NSScreen, completion: @escaping (CGRect?) -> Void) {
        self.completion = completion
        setFrame(screen.frame, display: true)

        let overlayView = SelectionOverlayView(
            onComplete: { [weak self] rect in
                guard let self else { return }
                let handler = self.completion
                self.completion = nil
                self.close()
                handler?(rect)
            },
            onCancel: { [weak self] in
                guard let self else { return }
                let handler = self.completion
                self.completion = nil
                self.close()
                handler?(nil)
            }
        )

        contentView = CrosshairHostingView(rootView: overlayView)
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    // ESC 取消（SwiftUI onKeyPress 需要焦点，这里直接在 AppKit 层处理）
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            let handler = completion
            completion = nil
            close()
            handler?(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
