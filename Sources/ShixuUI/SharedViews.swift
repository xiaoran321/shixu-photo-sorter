import SwiftUI

struct HeaderView: View {
    let onShowRules: () -> Void
    let onShowHistory: () -> Void
    let historyCount: Int
    let canShowHistory: Bool

    var body: some View {
        HStack(spacing: 12) {
            BrandMark()

            VStack(alignment: .leading, spacing: 1) {
                Text("时序")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("把相机原片，按拍摄时刻归位")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            TinyBadge(icon: "lock.shield.fill", text: "仅在本机处理")

            Button(action: onShowHistory) {
                HStack(spacing: 5) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("历史整理")
                    if historyCount > 0 {
                        Text("\(historyCount)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.brandOrange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.brandOrange.opacity(0.13))
                            )
                    }
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            }
            .buttonStyle(PlainPressButtonStyle())
            .disabled(!canShowHistory)
            .help("查看已保存的整理记录；退出重进后仍可撤回")

            Button(action: onShowRules) {
                Label("识别规则", systemImage: "questionmark.circle")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
            }
            .buttonStyle(PlainPressButtonStyle())
            .help("查看支持的文件名格式与分组规则")
        }
        .frame(height: 44)
    }
}

struct FolderBanner: View {
    let url: URL
    let onChange: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.brandOrange.opacity(0.13))
                Image(systemName: "folder.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.brandOrange)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(url.shixuAbbreviatedPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(url.path)
            }

            Spacer(minLength: 12)

            if let onChange {
                Button(action: onChange) {
                    Label("更换文件夹…", systemImage: "folder")
                }
                .buttonStyle(SoftButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .shixuCard(cornerRadius: 14)
    }
}

struct LoadingView: View {
    var body: some View {
        VStack(spacing: 13) {
            ProgressView()
                .controlSize(.large)
            Text("正在读取文件夹…")
                .font(.headline)
            Text("只读取文件名和文件信息，不会修改任何内容。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shixuCard(cornerRadius: 20)
    }
}

struct PreviewUnavailableView: View {
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Color.brandOrange)
            Text("暂时无法显示预览")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Text("请检查这个文件夹是否仍然存在、是否可以读取，然后重试。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: onRetry) {
                Label("重试", systemImage: "arrow.clockwise")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 4)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shixuCard(cornerRadius: 20)
    }
}

struct SortingOverlay: View {
    let isUndoing: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
            VStack(spacing: 13) {
                ProgressView()
                    .controlSize(.large)
                Text(isUndoing ? "正在撤回整理…" : "正在移动文件…")
                    .font(.headline)
                Text(
                    isUndoing
                        ? "正在把文件移回原位置，请不要关闭窗口。"
                        : "完成后会显示整理结果，请不要关闭窗口。"
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 25)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 24, x: 0, y: 12)
        }
    }
}

struct DropTargetOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.12)
                .ignoresSafeArea()
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    Color.brandOrange,
                    style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [12, 8])
                )
                .padding(14)

            VStack(spacing: 10) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(Color.brandOrange)
                Text("松开以载入文件夹")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                Text("一次一个文件夹")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 22, x: 0, y: 10)
        }
    }
}
