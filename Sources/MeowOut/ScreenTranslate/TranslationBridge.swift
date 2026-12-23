// 移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import SwiftUI
import Translation

enum TranslationError: LocalizedError {
    case superseded
    case autoDetectFailed(String)
    case translationFailed(String)

    var errorDescription: String? {
        switch self {
        case .superseded: return "已被新的翻译请求取代"
        case .autoDetectFailed(let detail): return "无法自动识别语言：\(detail)"
        case .translationFailed(let detail): return "翻译失败：\(detail)"
        }
    }
}

/// Apple Translation 框架只能通过 SwiftUI 的 `.translationTask` 拿到 TranslationSession。
/// 这个桥接器负责：把异步请求挂到一个常驻的透明视图上，等 SwiftUI 回调会话，再把结果送回 await。
///
/// 并发规则：
/// - 同时只处理一个请求，新请求到来时旧请求以 superseded 结束
/// - 调用方 Task 被取消时立即以 CancellationError 结束
/// - 超时未拿到会话或会话无响应，按失败结束
/// - 所有完成路径都汇聚到 finish，同一个请求只会 resume 一次
@MainActor @Observable
final class TranslationBridge {
    static let shared = TranslationBridge()

    var pendingText: String?
    var translatedText: String?
    var errorMessage: String?
    var isTranslating = false
    var configuration: TranslationSession.Configuration?

    let timeout: Duration

    @ObservationIgnored private var continuation: CheckedContinuation<String, Error>?
    @ObservationIgnored private var requestID = UUID()
    @ObservationIgnored private var sessionRequestID: UUID?
    @ObservationIgnored private var sessionTask: Task<Void, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?

    init(timeout: Duration = .seconds(30)) {
        self.timeout = timeout
    }

    func translate(text: String, from source: Locale.Language?, to target: Locale.Language) async throws -> String {
        finish(requestID, with: .failure(TranslationError.superseded))

        let id = UUID()
        requestID = id

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                self.pendingText = text
                self.isTranslating = true
                self.translatedText = nil
                self.errorMessage = nil

                if var config = self.configuration {
                    if config.source != source || config.target != target {
                        self.configuration = TranslationSession.Configuration(source: source, target: target)
                    } else {
                        config.invalidate()
                        self.configuration = config
                    }
                } else {
                    self.configuration = TranslationSession.Configuration(source: source, target: target)
                }

                self.timeoutTask = Task { [weak self, timeout] in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled else { return }
                    self?.finish(id, with: .failure(TranslationError.translationFailed("翻译超时")))
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.finish(id, with: .failure(CancellationError()))
            }
        }
    }

    /// `.translationTask` 的回调
    func handleSession(_ session: TranslationSession) {
        guard continuation != nil else { return }
        let id = requestID
        guard let text = pendingText else {
            finish(id, with: .failure(TranslationError.translationFailed("没有要翻译的文本")))
            return
        }
        guard sessionRequestID != id else { return }
        sessionRequestID = id

        sessionTask = Task { [weak self] in
            do {
                let response = try await session.translate(text)
                self?.finish(id, with: .success(response.targetText))
            } catch {
                guard let self else { return }
                if self.configuration?.source == nil {
                    self.finish(id, with: .failure(TranslationError.autoDetectFailed(error.localizedDescription)))
                } else {
                    self.finish(id, with: .failure(TranslationError.translationFailed(error.localizedDescription)))
                }
            }
        }
    }

    private func finish(_ id: UUID, with result: Result<String, Error>) {
        guard id == requestID, let active = continuation else { return }
        continuation = nil
        pendingText = nil
        isTranslating = false
        timeoutTask?.cancel()
        timeoutTask = nil
        if sessionRequestID == id {
            sessionTask?.cancel()
            sessionTask = nil
            sessionRequestID = nil
        }

        switch result {
        case .success(let text):
            translatedText = text
            active.resume(returning: text)
        case .failure(let error):
            errorMessage = error.localizedDescription
            active.resume(throwing: error)
        }
    }
}

/// 挂到隐藏窗口上的 0×0 透明视图，用来承载 `.translationTask`。
struct TranslationBridgeView: View {
    @State private var bridge = TranslationBridge.shared

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .translationTask(bridge.configuration) { session in
                bridge.handleSession(session)
            }
    }
}
