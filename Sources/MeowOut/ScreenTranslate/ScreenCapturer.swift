// 移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import ScreenCaptureKit
import CoreGraphics
import AppKit

enum ScreenCaptureError: LocalizedError {
    case noDisplayFound
    case cropFailed

    var errorDescription: String? {
        switch self {
        case .noDisplayFound: return "找不到对应的显示器"
        case .cropFailed: return "截图裁剪失败"
        }
    }
}

/// 用 ScreenCaptureKit 截取指定屏幕的指定区域。
final class ScreenCapturer {
    /// - Parameters:
    ///   - rect: 屏幕本地坐标（左上角原点，单位 pt），来自框选浮层
    ///   - screen: 框选时所在的屏幕
    func capture(rect: CGRect, on targetScreen: NSScreen) async throws -> CGImage {
        let scaleFactor = targetScreen.backingScaleFactor

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        // 用 displayID 匹配，避免 frame 比较在缩放/多屏重排时失配
        let screenID = targetScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == screenID })
            ?? content.displays.first else {
            throw ScreenCaptureError.noDisplayFound
        }

        // 排除本应用自己的窗口（浮层、弹窗），避免截图里混进 UI 被 OCR 读进去
        let ownApps = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.width = Int(CGFloat(display.width) * scaleFactor)
        config.height = Int(CGFloat(display.height) * scaleFactor)
        config.scalesToFit = false
        config.capturesAudio = false
        config.showsCursor = false

        let screenshot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        // 坐标换算：pt（左上角原点） → 截图像素
        let croppingRect = CGRect(
            x: rect.origin.x * scaleFactor,
            y: rect.origin.y * scaleFactor,
            width: rect.width * scaleFactor,
            height: rect.height * scaleFactor
        )

        guard let cropped = screenshot.cropping(to: croppingRect) else {
            throw ScreenCaptureError.cropFailed
        }
        return cropped
    }
}

/// 屏幕录制权限（框选翻译必需）
enum ScreenRecordingPermission {
    static var isGranted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// 触发系统授权弹窗（首次会弹）
    @discardableResult
    static func request() -> Bool {
        CGRequestScreenCaptureAccess()
    }
}
