// 移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import AppKit
import SwiftUI

enum ScreenTranslationState: Equatable {
    case recognizing
    case translating(source: String)
    case done(source: String, translated: String)
    case failed(String)
}

private struct TranslationPopupView: View {
    let state: ScreenTranslationState
    let onCopy: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content

            HStack(spacing: 8) {
                Spacer()
                if case .done(_, let translated) = state {
                    Button("复制") { onCopy(translated) }
                        .buttonStyle(.bordered)
                }
                Button("关闭") { onClose() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .recognizing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("识别文字…").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        case .translating(let source):
            VStack(alignment: .leading, spacing: 6) {
                Text(source)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("翻译中…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        case .done(let source, let translated):
            VStack(alignment: .leading, spacing: 8) {
                Text(translated)
                    .font(.system(size: 14, weight: .medium))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text(source)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
        case .failed(let message):
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 翻译结果浮窗：贴在选区旁边，可拖动、可 ESC 关闭。
final class TranslationPopupWindow: NSPanel {
    private var hostingView: NSHostingView<TranslationPopupView>?
    private var selectionRect: CGRect = .zero
    private var anchorScreen: NSScreen?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {   // ESC
            close()
        } else {
            super.keyDown(with: event)
        }
    }

    /// 首次显示：根据选区定位
    func show(state: ScreenTranslationState, selection: CGRect, on screen: NSScreen) {
        selectionRect = selection
        anchorScreen = screen
        apply(state: state, reposition: true)
        makeKeyAndOrderFront(nil)
    }

    /// 状态更新：保留当前位置（用户可能已经拖动过）
    func update(state: ScreenTranslationState) {
        apply(state: state, reposition: false)
    }

    private func apply(state: ScreenTranslationState, reposition: Bool) {
        let view = TranslationPopupView(
            state: state,
            onCopy: { [weak self] text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                self?.close()
            },
            onClose: { [weak self] in
                self?.close()
            }
        )

        let size = measure(view)
        if let hostingView {
            hostingView.rootView = view
            hostingView.frame = NSRect(origin: .zero, size: size)
        } else {
            let hv = NSHostingView(rootView: view)
            hv.frame = NSRect(origin: .zero, size: size)
            contentView = hv
            hostingView = hv
        }

        let currentOrigin = frame.origin
        let origin = reposition ? popupOrigin(size: size) : currentOrigin
        setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func measure(_ view: TranslationPopupView) -> NSSize {
        let probe = NSHostingView(rootView: view)
        let size = probe.fittingSize
        if size.width > 1 && size.height > 1 {
            return NSSize(width: ceil(size.width), height: ceil(size.height))
        }
        return NSSize(width: 320, height: 120)
    }

    private func popupOrigin(size: NSSize) -> NSPoint {
        let screenFrame = (anchorScreen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = selectionRect.minX
        x = min(max(x, screenFrame.minX + 8), screenFrame.maxX - size.width - 8)

        // 优先放在选区下方；空间不够就放到上方
        var y = selectionRect.minY - size.height - 8
        if y < screenFrame.minY + 8 {
            y = selectionRect.maxY + 8
        }
        y = min(max(y, screenFrame.minY + 8), screenFrame.maxY - size.height - 8)
        return NSPoint(x: x, y: y)
    }
}
