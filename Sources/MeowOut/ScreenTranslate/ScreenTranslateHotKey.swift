// 全局快捷键：Option + S 触发框选翻译。
// 用全局快捷键而不是只能点菜单栏，是因为点菜单会让当前 App 失去焦点，
// 一些"点了才弹出"的下拉框会立刻收起，截不到。

import AppKit
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// 框选翻译：⌥S
    static let screenTranslate = Self(
        "screenTranslate",
        default: .init(.s, modifiers: [.option])
    )
}

enum ScreenTranslateHotKey {
    private static var isRegistered = false

    /// 在应用启动时调用一次
    @MainActor
    static func register() {
        guard !isRegistered else { return }
        isRegistered = true

        KeyboardShortcuts.onKeyDown(for: .screenTranslate) {
            Task { @MainActor in
                ScreenTranslationService.shared.beginScreenSelection()
            }
        }
        KeyboardShortcuts.enable(.screenTranslate)
    }
}
