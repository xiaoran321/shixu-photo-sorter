import PhotoSorterCore
import SwiftUI

private struct CompletedFolder: Identifiable {
    let name: String
    let count: Int
    let renamedCount: Int
    let exifCount: Int
    let xmpCount: Int
    var id: String { name }

    var detailText: String {
        var details = ["\(count) 个文件"]
        if exifCount > 0 {
            details.append("含 \(exifCount) 个 EXIF 时间")
        }
        if xmpCount > 0 {
            details.append("含 \(xmpCount) 个 XMP")
        }
        if renamedCount > 0 {
            details.append("\(renamedCount) 个重名改名")
        }
        return details.joined(separator: " · ")
    }
}

struct CompletionView: View {
    @ObservedObject var model: AppModel
    let result: MoveResult
    @StateObject private var undoConfirmationState = ViewState(false)

    var body: some View {
        VStack(spacing: 14) {
            if let folder = model.folderURL {
                FolderBanner(url: folder, onChange: nil)
            }

            VStack(spacing: 0) {
                successHeader

                Divider()

                ShixuScrollView {
                    Group {
                        if folders.count > 80 {
                            LazyVStack(spacing: 8) {
                                folderRows
                            }
                        } else {
                            VStack(spacing: 8) {
                                folderRows
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                actionBar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .shixuCard(cornerRadius: 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .alert("撤回刚才的整理？", isPresented: $undoConfirmationState.value) {
            Button("取消", role: .cancel) {}
            Button("确认撤回", role: .destructive) {
                model.undoLastSort()
            }
        } message: {
            Text(undoConfirmationMessage)
        }
    }

    private var successHeader: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.12))
                    .frame(width: 68, height: 68)
                Circle()
                    .strokeBorder(Color.green.opacity(0.24), lineWidth: 1.5)
                    .frame(width: 54, height: 54)
                Image(systemName: "checkmark")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.green)
            }

            Text("整理完成")
                .font(.system(size: 26, weight: .bold, design: .rounded))

            Text("已将 \(result.movedCount) 个文件归入 \(folders.count) 个时间文件夹")
                .font(.callout)
                .foregroundStyle(.secondary)

            if result.exifCount > 0 || result.xmpCount > 0 || result.renamedCount > 0 {
                Text(completionDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 22)
        .padding(.bottom, 17)
        .padding(.horizontal, 20)
    }

    private var completionDetail: String {
        var parts: [String] = []
        if result.exifCount > 0 {
            parts.append("其中 \(result.exifCount) 个文件使用 EXIF 时间")
        }
        if result.xmpCount > 0 {
            parts.append("\(result.xmpCount) 个 XMP 附属文件随原片一起移动")
        }
        if result.renamedCount > 0 {
            parts.append("\(result.renamedCount) 个重名文件已自动加序号，未覆盖已有文件")
        }
        return parts.joined(separator: "；") + "。"
    }

    private var undoConfirmationMessage: String {
        """
        将把 \(result.movedCount) 个文件及随行的 XMP 附属文件移回原来的位置，并移除本次新建且已经变空的文件夹。

        如果整理后的文件已不在或原位置被占用，撤回会停止，不会覆盖任何文件。被删空的原片子目录会按原路径重建。
        """
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                undoConfirmationState.value = true
            } label: {
                Label("撤回本次整理", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(SoftButtonStyle(minHeight: 38))
            .disabled(!model.canUndo)
            .help("把文件移回原路径，并移除本次新建的空文件夹；只对当前完成页的这一次整理有效")

            Button {
                model.chooseFolder()
            } label: {
                Label("整理其他文件夹…", systemImage: "folder")
            }
            .buttonStyle(SoftButtonStyle(minHeight: 38))

            Spacer()

            Button {
                model.revealInFinder()
            } label: {
                Label("在访达中查看", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(PrimaryButtonStyle())
            .help("在访达中打开刚刚整理的文件夹")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var folderRows: some View {
        ForEach(folders) { folder in
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.brandTeal.opacity(0.11))
                    Image(systemName: "folder.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.brandTeal)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.name)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(folder.detailText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.green.opacity(0.82))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
            )
        }
    }

    private var folders: [CompletedFolder] {
        let grouped = Dictionary(
            grouping: result.moved,
            by: { relativeDirectoryPath(for: $0) }
        )
        return grouped.map { name, records in
            CompletedFolder(
                name: name,
                count: records.count,
                renamedCount: records.filter(\.wasRenamed).count,
                exifCount: records.filter { $0.timeSource.isEXIF }.count,
                xmpCount: records.reduce(0) {
                    $0 + $1.companions.filter { $0.kind == .xmp }.count
                }
            )
        }
        .sorted { lhs, rhs in
            lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// The destination folder's path relative to the selected root, including
    /// optional `年/月/` components.
    private func relativeDirectoryPath(for record: MoveRecord) -> String {
        let rootPath = result.rootURL.standardizedFileURL.path
        let folderPath = record.destination
            .deletingLastPathComponent()
            .standardizedFileURL
            .path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if folderPath.hasPrefix(prefix) {
            return String(folderPath.dropFirst(prefix.count))
        }
        return record.directoryName
    }
}
