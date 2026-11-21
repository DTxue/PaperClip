import SwiftUI
import PencilKit
import UIKit

struct VocabularyTestPencilAction: Identifiable {
    let title: String
    let systemImage: String
    let action: () -> Void

    var id: String { title }
}

struct VocabularyTestPencilConfirmationOverlay: View {
    let title: String
    let message: String
    let actions: [VocabularyTestPencilAction]

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.title2.bold())
                Text(message).font(.body).foregroundStyle(.secondary)
                ForEach(actions) { action in
                    VocabularyPencilOnlyActionButton(
                        title: action.title,
                        systemImage: action.systemImage,
                        action: action.action
                    )
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }
}

struct VocabularyTestDefinitionCard: View {
    let definition: String

    var body: some View {
        Text(definition)
            .font(.title2.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct VocabularyPencilOnlyActionButton: UIViewRepresentable {
    let title: String
    let systemImage: String
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> VocabularyPencilOnlyButton {
        let button = VocabularyPencilOnlyButton(type: .system)
        button.addTarget(
            context.coordinator,
            action: #selector(Coordinator.activate),
            for: .touchUpInside
        )
        return button
    }

    func updateUIView(_ button: VocabularyPencilOnlyButton, context: Context) {
        context.coordinator.action = action
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = UIImage(systemName: systemImage)
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 6
        button.configuration = configuration
        button.accessibilityLabel = title
        button.accessibilityHint = "使用 Apple Pencil 点击"
    }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func activate() {
            action()
        }
    }
}

final class VocabularyPencilOnlyButton: UIButton {
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard touch.type == .pencil else { return false }
        return super.beginTracking(touch, with: event)
    }

    override func accessibilityActivate() -> Bool {
        sendActions(for: .touchUpInside)
        return true
    }
}

struct VocabularyAnswerAdvanceUndoBanner: View {
    let canUndo: Bool
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label(
                canUndo ? "已进入下一题" : "新题已开始作答",
                systemImage: canUndo ? "arrow.right.circle" : "pencil.line"
            )
            Divider()
                .frame(height: 20)
            VocabularyPencilOnlyActionButton(title: "撤销", systemImage: "arrow.uturn.backward", action: undo)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(!canUndo)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(radius: 8, y: 3)
        .accessibilityElement(children: .contain)
    }
}

struct VocabularyAnswerCanvas: View {
    @Binding var drawing: PKDrawing
    let session: VocabularyAnswerCanvasSession
    let usesChineseCharacterByCharacterRecognition: Bool
    let reloadToken: Int
    @State private var logicalCanvasSize = CGSize.zero

    var body: some View {
        GeometryReader { viewport in
            ScrollView([.horizontal, .vertical]) {
                canvasContent
                    .frame(
                        width: max(viewport.size.width, logicalCanvasSize.width),
                        height: max(viewport.size.height, logicalCanvasSize.height)
                    )
            }
            .onAppear {
                session.updateCanvasSize(viewport.size)
                logicalCanvasSize = session.canvasSize
            }
            .onChange(of: viewport.size) { _, size in
                session.updateCanvasSize(size)
                logicalCanvasSize = session.canvasSize
            }
            .onChange(of: reloadToken) { _, _ in
                session.updateCanvasSize(viewport.size)
                logicalCanvasSize = session.canvasSize
            }
        }
        .frame(minHeight: 200)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(.quaternary) }
    }

    private var canvasContent: some View {
        ZStack {
            if usesChineseCharacterByCharacterRecognition {
                VocabularyChineseGridPaper()
            }
            VocabularyHandwritingCanvas(
                drawing: $drawing,
                session: session,
                isEnabled: true,
                usesChineseGridRecognition: usesChineseCharacterByCharacterRecognition,
                reloadToken: reloadToken
            )
            if !usesChineseCharacterByCharacterRecognition {
                GeometryReader { geo in
                    let lineColor = Color(.label).opacity(0.25)
                    Rectangle()
                        .fill(lineColor)
                        .frame(height: 1)
                        .offset(y: geo.size.height * 0.36)
                    Rectangle()
                        .fill(lineColor)
                        .frame(height: 1)
                        .offset(y: geo.size.height * 0.76)
                }
            }
        }
    }
}

enum VocabularyChineseGridLayout {
    static let cellSide: CGFloat = 96
}

private struct VocabularyChineseGridPaper: View {
    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for x in stride(from: CGFloat.zero, through: size.width, by: VocabularyChineseGridLayout.cellSide) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat.zero, through: size.height, by: VocabularyChineseGridLayout.cellSide) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(Color.accentColor.opacity(0.28)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}
