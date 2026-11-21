enum VocabularyTestSessionCommitBoundary {
    @discardableResult
    static func commit(
        sessionAlreadySaved: () throws -> Bool,
        persistSessionAndHandwriting: () throws -> Bool,
        deleteDraft: () throws -> Void,
        save: () throws -> Void,
        rollback: () -> Void
    ) throws -> Bool {
        // Fetch before mutating the context. A query failure leaves pending state untouched.
        let alreadySaved = try sessionAlreadySaved()
        do {
            if !alreadySaved {
                guard try persistSessionAndHandwriting() else { return false }
            }
            try deleteDraft()
            try save()
            return true
        } catch {
            rollback()
            throw error
        }
    }
}
