@main
struct VocabularyTestExitSaveFlowTests {
    static func main() {
        var didExit = false
        let failedSaveDidExit = VocabularyTestExitSaveFlow.saveThenExit(save: { false }) { didExit = true }
        expect(!failedSaveDidExit && !didExit)

        let successfulSaveDidExit = VocabularyTestExitSaveFlow.saveThenExit(save: { true }) { didExit = true }
        expect(successfulSaveDidExit && didExit)
        print("VocabularyTestExitSaveFlowTests: 2 passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        if !condition() { fatalError("expectation failed") }
    }
}
