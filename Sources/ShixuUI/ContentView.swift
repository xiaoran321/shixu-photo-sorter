import SwiftUI
import UniformTypeIdentifiers

public struct ContentView: View {
    @ObservedObject private var model: AppModel
    @StateObject private var rulesState = ViewState(false)
    @StateObject private var historyState = ViewState(false)

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 16) {
                HeaderView(
                    onShowRules: { rulesState.value = true },
                    onShowHistory: { historyState.value = true },
                    historyCount: model.history.count,
                    canShowHistory: !model.isBusy
                )
                content
            }
            .padding(.horizontal, 26)
            .padding(.top, 14)
            .padding(.bottom, 22)
            .alert("已撤回所选整理", isPresented: undoCompletionBinding) {
                Button("好") {
                    model.clearUndoCompletion()
                }
            } message: {
                Text(model.undoCompletionMessage ?? "")
            }

            if model.isBusy {
                SortingOverlay(isUndoing: model.isUndoing)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 900, minHeight: 690)
        .onDrop(
            of: [UTType.fileURL],
            isTargeted: $model.isDropTargeted
        ) { providers in
            model.acceptDrop(providers: providers)
        }
        .overlay {
            if model.isDropTargeted {
                DropTargetOverlay()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.16), value: model.isDropTargeted)
        .animation(.easeInOut(duration: 0.16), value: model.isSorting)
        .animation(.easeInOut(duration: 0.16), value: model.isUndoing)
        .sheet(isPresented: $rulesState.value) {
            RulesView()
        }
        .sheet(isPresented: $historyState.value) {
            HistoryView(
                model: model,
                onClose: { historyState.value = false },
                onRequestUndo: { entry in
                    historyState.value = false
                    DispatchQueue.main.async {
                        model.undoHistoryEntry(entry)
                    }
                }
            )
        }
        .alert("操作未完成", isPresented: errorAlertBinding) {
            Button("好") {
                model.clearError()
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        if let folder = model.folderURL {
            if let result = model.result {
                CompletionView(model: model, result: result)
            } else if let plan = model.plan {
                ReadyView(model: model, plan: plan)
            } else if model.isScanning {
                VStack(spacing: 14) {
                    FolderBanner(
                        url: folder,
                        onChange: { model.chooseFolder() }
                    )
                    LoadingView()
                }
            } else {
                VStack(spacing: 14) {
                    FolderBanner(
                        url: folder,
                        onChange: { model.chooseFolder() }
                    )
                    PreviewUnavailableView {
                        model.reloadCurrentFolder()
                    }
                }
            }
        } else {
            WelcomeView(
                isTargeted: model.isDropTargeted,
                onChoose: { model.chooseFolder() }
            )
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    model.clearError()
                }
            }
        )
    }

    private var undoCompletionBinding: Binding<Bool> {
        Binding(
            get: { model.undoCompletionMessage != nil },
            set: { isPresented in
                if !isPresented {
                    model.clearUndoCompletion()
                }
            }
        )
    }
}
