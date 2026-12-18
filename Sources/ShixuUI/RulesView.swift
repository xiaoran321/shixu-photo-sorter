import SwiftUI

struct RulesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("识别与分组规则")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("先看清规则，再放心整理。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)

            Divider()

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 21) {
                    ruleSection(
                        icon: "text.magnifyingglass",
                        title: "从文件名里找时间"
                    ) {
                        Text("只检查文件名（不看扩展名），当前支持这些写法：")
                        example("IMG_20240501_123456.ARW")
                        example("DSC_2024-05-01_12-34-56.jpg")
                        example("Screenshot 2024-05-01 at 12.34.56.png")
                        Text("必须同时有日期和精确到秒的时间；年份范围为 1900–2099。不存在的日期（如 2 月 30 日）不会通过。")
                    }

                    ruleSection(
                        icon: "clock.arrow.circlepath",
                        title: "时间窗口怎样切分"
                    ) {
                        Text("以每天 00:00 为起点，按所选间隔切分。窗口是左闭右开区间 [开始, 结束)，正好落在边界上的文件归入后一个窗口。")
                        example("2024-05-01 10.00 - 2024-05-01 11.00")
                        Text("可选 1 小时、6 小时、12 小时、1 天，或 1–1440 分钟的自定义间隔。文件夹名使用本地时间，分钟前以点号分隔。")
                    }

                    ruleSection(
                        icon: "folder.badge.gearshape",
                        title: "哪些文件会被移动"
                    ) {
                        Text("只处理所选文件夹根目录中的普通文件。已有子文件夹不会被进入；以点开头的隐藏文件会被忽略；符号链接和无法识别的文件留在原处。")
                        Text("只移动，不复制、不覆盖。如果目标位置已有同名文件，会依次尝试“文件名 (2).扩展名”“文件名 (3).扩展名”。")
                    }

                    ruleSection(
                        icon: "exclamationmark.shield",
                        title: "开始之前"
                    ) {
                        Text("当前版本不读取 EXIF，也不上传任何文件。它没有内置撤销功能；建议先备份原片，核对预览后再开始整理。")
                    }
                }
                .padding(24)
            }
        }
        .frame(width: 610, height: 590)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func ruleSection<Content: View>(
        icon: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.brandOrange)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 7) {
                content()
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .padding(.leading, 28)
        }
    }

    private func example(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .textSelection(.enabled)
    }
}
