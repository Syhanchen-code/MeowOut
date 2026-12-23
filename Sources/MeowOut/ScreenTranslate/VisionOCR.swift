// 移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import Vision
import CoreGraphics
import Foundation

struct OCRResult: Sendable {
    let text: String
    let confidence: Float
}

enum OCRError: LocalizedError {
    case noTextFound
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noTextFound: return "没有识别到文字"
        case .recognitionFailed(let reason): return "文字识别失败：\(reason)"
        }
    }
}

/// 用 Apple Vision 在本地做 OCR（macOS 15 的 async 新接口）。
final class VisionOCR {
    func recognize(image: CGImage) async throws -> OCRResult {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        let observations = try await request.perform(on: image)

        let textsWithConfidence: [(String, Float)] = observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return (candidate.string, candidate.confidence)
        }

        guard !textsWithConfidence.isEmpty else {
            throw OCRError.noTextFound
        }

        let text = textsWithConfidence.map(\.0).joined(separator: "\n")
        let avgConfidence = textsWithConfidence.map(\.1).reduce(0, +) / Float(textsWithConfidence.count)

        return OCRResult(text: text, confidence: avgConfidence)
    }
}
