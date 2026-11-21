enum VocabularyTestExitSaveFlow {
    @discardableResult
    static func saveThenExit(save: () -> Bool, exit: () -> Void) -> Bool {
        guard save() else { return false }
        exit()
        return true
    }
}
