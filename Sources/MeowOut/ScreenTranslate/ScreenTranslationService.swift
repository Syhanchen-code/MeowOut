// 框选翻译调度：框选 → 截屏 → OCR → Apple 翻译 → 结果浮窗
// 截屏 / OCR / 翻译桥接部分移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import AppKit
import SwiftUI

@MainActor
final class ScreenTranslationService {
    static let shared = ScreenTranslationService()

    private var overlayWindow: SelectionOverlayWindow?
    private var popupWindow: TranslationPopupWindow?
    private var bridgeHostWindow: NSWindow?
    private let capturer = ScreenCapturer()
    private let ocr = VisionOCR()
    private var currentTask: Task<Void, Never>?

    private init() {}

    /// 菜单里点「翻译」时调用的入口
    func beginScreenSelection() {
        guard overlayWindow == nil else { return }

        // 屏幕录制权限：没有就请求并提示去系统设置开启
        guard ScreenRecordingPermission.isGranted else {
            ScreenRecordingPermission.request()
            showPermissionAlert()
            return
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first else { return }

        let window = SelectionOverlayWindow()
        overlayWindow = window
        window.show(on: screen) { [weak self] rect in
            Task { @MainActor in
                guard let self else { return }
                self.overlayWindow = nil
                guard let rect, rect.width > 4, rect.height > 4 else { return }
                self.process(rect: rect, on: screen)
            }
        }
    }

    // MARK: - 流水线

    private func process(rect: CGRect, on screen: NSScreen) {
        ensureBridgeHost()
        closePopup()

        // 选区坐标（屏幕本地、左上角原点）→ 屏幕全局 AppKit 坐标（左下角原点）
        let selectionInAppKit = CGRect(
            x: screen.frame.minX + rect.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )

        let popup = TranslationPopupWindow()
        popupWindow = popup
        popup.show(state: .recognizing, selection: selectionInAppKit, on: screen)

        currentTask?.cancel()
        currentTask = Task { [weak self] in
            guard let self else { return }
            do {
                let image = try await self.capturer.capture(rect: rect, on: screen)
                try Task.checkCancellation()

                let result = try await self.ocr.recognize(image: image)
                try Task.checkCancellation()

                let sourceText = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !sourceText.isEmpty else {
                    throw OCRError.noTextFound
                }

                popup.update(state: .translating(source: sourceText))

                let translated = try await TranslationBridge.shared.translate(
                    text: sourceText,
                    from: nil,
                    to: self.targetLanguage
                )
                try Task.checkCancellation()

                popup.update(state: .done(source: sourceText, translated: translated))
            } catch is CancellationError {
                popup.close()
            } catch {
                popup.update(state: .failed(error.localizedDescription))
            }
        }
    }

    private func closePopup() {
        currentTask?.cancel()
        currentTask = nil
        popupWindow?.close()
        popupWindow = nil
    }

    /// 目标语言跟随系统首选语言（中文系统 → 简体中文）
    private var targetLanguage: Locale.Language {
        let preferred = Locale.preferredLanguages.first ?? "zh-Hans"
        return Locale.Language(identifier: preferred)
    }

    // MARK: - 承载 .translationTask 的隐藏窗口

    private func ensureBridgeHost() {
        guard bridgeHostWindow == nil else { return }
        let host = NSHostingView(rootView: TranslationBridgeView())
        let window = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: 8, height: 8),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces]
        window.orderFrontRegardless()
        bridgeHostWindow = window
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "需要「屏幕录制」权限"
        alert.informativeText = "框选翻译要读取屏幕内容。请在「系统设置 → 隐私与安全性 → 屏幕录制」里勾选 MeowOut，然后回来再点一次「翻译」。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
