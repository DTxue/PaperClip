import Foundation
import UIKit

struct RedoCollectionOCRResult {
    let markdown: String
    let raw: String
}

@MainActor
enum RedoCollectionOCRService {
    static func recognize(image: UIImage, type: RedoCollectionQuestionType, provider: RedoCollectionAIProvider,
                          config: RedoCollectionAIConfiguration, prompt: String,
                          progress: (String) -> Void = { _ in }) async throws -> RedoCollectionOCRResult {
        guard !config.apiKey.isEmpty else { throw RedoCollectionServiceError.message("请先在设置中填写 API Key。") }
        guard let imageData = image.jpegData(compressionQuality: 0.9) else { throw RedoCollectionServiceError.message("图片处理失败。") }
        let root = config.baseURL.isEmpty ? (provider == .doubao ? "https://ark.cn-beijing.volces.com/api/v3" : "https://api.deepseek.com") : config.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: root.hasSuffix("/chat/completions") ? root : root + "/chat/completions") else { throw RedoCollectionServiceError.message("Base URL 无效。") }
        let model = config.model.isEmpty ? (provider == .doubao ? "doubao-seed-2-1-pro-260628" : "deepseek-flash") : config.model
        let instruction = "你是题目文字转录工具。题型：\(type.rawValue)。\(prompt)\n忠实转录可见题干、选项、小问和公式，不补写原图没有的内容。图形中的点名、轴刻度和尺寸标签保留在原图中，不要识别、分类、描述、定位或重建图形，不要输出图片占位符。只返回 JSON：{\"markdown\":\"...\"}。\n\(RedoCollectionQuestionMarkup.formatInstruction(for: type))"
        let payload: [String: Any] = ["model": model, "temperature": 0, "thinking": ["type": "disabled"], "max_completion_tokens": 3000,
            "messages": [["role": "user", "content": [["type": "text", "text": instruction], ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(imageData.base64EncodedString())", "detail": "high"]]]]]]
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 100
        sessionConfiguration.timeoutIntervalForResource = 100
        let session = URLSession(configuration: sessionConfiguration)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 100
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        progress("正在识别题目文字…")
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let error as URLError where error.code == .timedOut { throw RedoCollectionServiceError.message("识别等待超过 100 秒，请检查网络、模型配置和 API 用量后重试。") }
        guard let http = response as? HTTPURLResponse else { throw RedoCollectionServiceError.message("未收到有效响应。") }
        guard (200..<300).contains(http.statusCode) else {
            throw RedoCollectionServiceError.message("识别请求失败（\(http.statusCode)）：\((String(data: data, encoding: .utf8) ?? "").prefix(300))")
        }
        let raw = String(data: data, encoding: .utf8) ?? ""
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = object["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { throw RedoCollectionServiceError.message("无法解析 AI 返回结果。") }
        let markdown: String
        if let json = firstJSONObject(in: content), let bytes = json.data(using: .utf8),
           let result = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any], let text = result["markdown"] as? String {
            markdown = cleanedQuestionMarkup(text)
        } else {
            markdown = cleanedQuestionMarkup(content)
        }
        guard !markdown.isEmpty else { throw RedoCollectionServiceError.message("模型没有返回可用的题目文字。") }
        return RedoCollectionOCRResult(markdown: RedoCollectionQuestionMarkup.wrappingPlainRecognition(markdown, type: type), raw: raw)
    }

    private static func firstJSONObject(in text: String) -> String? {
        let chars = Array(text)
        guard let start = chars.firstIndex(of: "{") else { return nil }
        var depth = 0, inString = false, escaped = false
        for index in start..<chars.count {
            let character = chars[index]
            if inString {
                if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
                continue
            }
            if character == "\"" { inString = true }
            else if character == "{" { depth += 1 }
            else if character == "}" { depth -= 1; if depth == 0 { return String(chars[start...index]) } }
        }
        return nil
    }

    private static func cleanedQuestionMarkup(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```"), let newline = result.firstIndex(of: "\n") { result = String(result[result.index(after: newline)...]) }
        if result.hasSuffix("```"), let fence = result.range(of: "```", options: .backwards) { result = String(result[..<fence.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let header = result.range(of: ":::redo-question") { result = String(result[header.lowerBound...]) }
        if result.contains("{{visual:") {
            result = result.replacingOccurrences(of: #"\{\{visual:[A-Za-z0-9_-]+\}\}"#, with: "", options: .regularExpression)
        }
        return result
    }
}

enum RedoCollectionServiceError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}
