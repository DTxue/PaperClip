// Adapted from the local Redo project collection workflow.
import Foundation

enum RedoCollectionConfigStore {
    static func load(_ provider: RedoCollectionAIProvider) -> RedoCollectionAIConfiguration {
        RedoCollectionAIConfiguration(apiKey: KeychainService.load(for: provider == .doubao ? .doubaoAPIKey : .deepSeekAPIKey) ?? "",
                        baseURL: provider == .doubao ? "https://ark.cn-beijing.volces.com/api/v3" : "https://api.deepseek.com",
                        model: provider == .doubao ? ((try? AIService.resolvedDoubaoInferenceID()) ?? AIService.defaultDoubaoInferenceID) : "deepseek-flash")
    }
}
