import PhotoSorterCore
import SwiftUI

public struct HistoryView: View {
    @ObservedObject var model: AppModel
    let onClose: () -> Void
    let onRequestUndo: (SortHistoryEntry) -> Void

    @StateObject private var pendingUndo = ViewState<SortHistoryEntry?>(nil)

    public init(
        model: AppModel,
        onClose: @escaping () -> Void,
        onRequestUndo: @escaping (SortHistoryEntry) -> Void
    ) {
        self._model = ObservedObject(wrappedValue: model)
        self.onClose = onClose
        self.onRequestUndo = onRequestUndo
    }

    public var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 14) {
                header

                if let warning = model.historyStorageWarning {
                    warningBanner(warning)
                }

                if model.history.isEmpty {
                    emptyState
                } else {
                    historyList
                    Text("如果较新的整理又移动了同一批文件，需要先撤回较新的记录，再撤回更早的记录。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(22)
        }
        .frame(width: 760, height: 590)
        .alert("撤回这次整理？", isPresented: pendingUndoBinding) {
            Button("取消", role: .cancel) {
                pendingUndo.value = nil
            }
            Button("确认撤回", role: .destructive) {
                let entry = pendingUndo.value
                pendingUndo.value = nil
                if let entry {
                    onRequestUndo(entry)
                }
            }
        } message: {
            Text(undoConfirmationMessage)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.brandOrange.opacity(0.13))
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.brandOrange)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text("历史整理记录")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                Text("保存最近 \(AppModel.historyLimit) 次成功整理；记录在这台 Mac 上，退出重进后仍可撤回。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Button("关闭") {
                onClose()
            }
            .buttonStyle(SoftButtonStyle(minHeight: 30))
            .keyboardShortcut(.cancelAction)
        }
    }

    private var historyList: some View {
        ShixuScrollView {
            LazyVStack(spacing: 10) {
                ForEach(model.history) { entry in
                    HistoryEntryRow(
                        entry: entry,
                        isBusy: model.isBusy || model.isScanning
                    ) {
                        pendingUndo.value = entry
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary.opacity(0.68))
            Text("还没有整理记录")
                .font(.headline)
            Text("完成一次整理后，记录会保存在这台 Mac 上。\n退出应用再回来，仍可在这里撤回。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shixuCard(cornerRadius: 18)
    }

    private func warningBanner(_ warning: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.brandOrange)
            Text(warning)
                .font(.caption)
                .foregroundStyle(.primary.opacity(0.78))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.brandOrange.opacity(0.09))
        )
    }

    private var pendingUndoBinding: Binding<Bool> {
        Binding(
            get: { pendingUndo.value != nil },
            set: { isPresented in
                if !isPresented {
                    pendingUndo.value = nil
                }
            }
        )
    }

    private var undoConfirmationMessage: String {
        guard let entry = pendingUndo.value else { return "" }
        let folderName = entry.result.rootURL.lastPathComponent
        let fileText = "\(entry.result.movedCount) 个文件"
        let xmpText = entry.result.xmpCount > 0
            ? "和 \(entry.result.xmpCount) 个随行 XMP"
            : ""
        return """
        将把“\(folderName)”里的 \(fileText)\(xmpText)移回原路径，并移除这次整理新建且已空的文件夹。

        撤回前会检查每一个文件；如果它已被后续操作移动、原位置被占用或文件缺失，撤回会停止，不会覆盖任何文件。被删空的原片子目录会按原路径重建。
        """
    }
}

private struct HistoryEntryRow: View {
    let entry: SortHistoryEntry
    let isBusy: Bool
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(entry.isUndone ? Color.primary.opacity(0.055) : Color.brandTeal.opacity(0.11))
                Image(systemName: entry.isUndone ? "arrow.uturn.backward.circle" : "folder.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(entry.isUndone ? Color.secondary : Color.brandTeal)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(entry.result.rootURL.lastPathComponent)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text(entry.isUndone ? "已撤回" : "可撤回")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(entry.isUndone ? Color.secondary : Color.brandOrange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(
                                    (entry.isUndone ? Color.secondary : Color.brandOrange)
                                        .opacity(0.11)
                                )
                        )
                }

                Text(entry.result.rootURL.shixuAbbreviatedPath)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(entry.result.rootURL.path)

                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if entry.isUndone {
                Text(undoneText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            } else {
                Button {
                    onUndo()
                } label: {
                    Label("撤回", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(SoftButtonStyle(minHeight: 31))
                .disabled(isBusy)
                .help("按记录中的原始路径撤回这次整理")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private var detailText: String {
        var parts: [String] = [
            "\(HistoryDateFormatter.string(from: entry.completedAt)) 完成",
            "\(entry.result.movedCount) 个文件",
            "\(entry.result.createdDirectoryURLs.count) 个时间文件夹"
        ]
        if entry.result.renamedCount > 0 {
            parts.append("\(entry.result.renamedCount) 个重名改名")
        }
        if entry.result.xmpCount > 0 {
            parts.append("\(entry.result.xmpCount) 个 XMP 随行")
        }
        return parts.joined(separator: " · ")
    }

    private var undoneText: String {
        guard let undoneAt = entry.undoneAt else { return "" }
        return "\(HistoryDateFormatter.string(from: undoneAt))\n撤回"
    }
}

private let HistoryDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter
}()
