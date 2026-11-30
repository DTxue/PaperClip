import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LearningReportFolderPicker: UIViewControllerRepresentable {
    let expectedState: LearningReportFolderAuthorizationState
    let onComplete: (Result<LearningReportFolderAuthorizationState, Error>?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(expectedState: expectedState, onComplete: onComplete)
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let expectedState: LearningReportFolderAuthorizationState
        private let onComplete: (Result<LearningReportFolderAuthorizationState, Error>?) -> Void

        init(
            expectedState: LearningReportFolderAuthorizationState,
            onComplete: @escaping (Result<LearningReportFolderAuthorizationState, Error>?) -> Void
        ) {
            self.expectedState = expectedState
            self.onComplete = onComplete
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onComplete(.failure(LearningReportFolderAuthorizationError.securityScopeUnavailable))
                return
            }
            do {
                onComplete(.success(try LearningReportFolderAccess.shared.selectDirectory(url, expectedState: expectedState)))
            } catch {
                onComplete(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onComplete(nil)
        }
    }
}
