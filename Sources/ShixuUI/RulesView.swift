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
                        title: "先看文件名，再看 EXIF"
                    ) {
                        Text("优先检查文件名（不看扩展名），当前支持这些写法：")
                        example("IMG_20240501_123456.ARW")
                        example("DSC_2024-05-01_12-34-56.jpg")
                        example("Screenshot 2024-05-01 at 12.34.56.png")
                        Text("文件名必须同时有日期和精确到秒的时间；年份范围为 1900–2099，不存在的日期不会通过。")
                        Text("文件名里没有有效时间时，再读取图片 EXIF，按以下顺序选第一个有效值：")
                        example("DateTimeOriginal → DateTimeDigitized → DateTime")
                        Text("它们分别是拍摄时间、数字化时间和修改时间。EXIF 时间按相机记录的字面时间理解，不换算时区；缺失或无效的标签会被跳过。")
                    }

                    ruleSection(
                        icon: "clock.arrow.circlepath",
                        title: "时间窗口怎样切分"
                    ) {
                        Text("默认以每天 00:00 为起点，按所选间隔切分。窗口是左闭右开区间 [开始, 结束)，正好落在边界上的文件归入后一个窗口。")
                        example("2024-05-01 10.00 - 2024-05-01 11.00")
                        Text("选择“1 天”时，点击小时或分钟数字，在滚轮弹层中滚动鼠标滚轮（也可用 ↑↓ 键）选择一天开始时间。例如设为 02:00，窗口就是当天 02:00 到次日 02:00；01:59 仍属于前一天开始的窗口。1 小时、6 小时、12 小时和自定义分钟间隔仍从每天 00:00 对齐。")
                        example("2024-05-01 02.00 - 2024-05-02 02.00")
                        Text("可选 1 小时、6 小时、12 小时、1 天，或 1–1440 分钟的自定义间隔。文件夹名使用本地时间，分钟前以点号分隔。")
                    }

                    ruleSection(
                        icon: "calendar",
                        title: "日期文件夹太多时怎样分层"
                    ) {
                        Text("首次建立层级时，本次计划要生成的日期时间文件夹超过 15 个，才会按月份放入“01月”至“12月”。如果这些月份跨不同年份，或月份文件夹超过 6 个，再在月份外增加年份目录，例如 2024/01月/…。如果根目录已有应用生成的月份或年份层级，则继续沿用该层级，不受本次日期文件夹数量影响。")
                        example("2024/01月/2024-01-01 00.00 - 2024-01-02 00.00")
                        Text("日期文件夹按时间窗口的开始日期决定所属月份和年份。没有既有层级时，刚好 15 个日期文件夹或刚好 6 个月份不会触发；已经存在并被跳过的日期文件夹不参与本次阈值计算。")
                        Text("旧版本生成的“一月”至“十二月”目录仍会被识别并跳过，但不会自动改名；对应月份的新照片会继续放入这个旧名称目录。")
                    }

                    ruleSection(
                        icon: "folder.badge.gearshape",
                        title: "哪些文件会被移动"
                    ) {
                        Text("递归扫描所选文件夹及其所有子目录中的普通文件。根目录中名称形如“YYYY-MM-DD HH.mm - YYYY-MM-DD HH.mm”的文件夹会被视为已整理的时间文件夹并整体跳过；应用生成的年/月层级也会整体跳过，避免重复分类；更深层的同名普通目录仍会扫描。")
                        Text("以点开头的隐藏文件、软件包和符号链接不会进入；文件名与 EXIF 都没有有效时间的文件留在原处。EXIF 通过 macOS ImageIO 读取，能否识别取决于系统是否支持该图片或 RAW 格式。")
                        Text("只移动，不复制、不覆盖。来自不同子目录的同名文件会自动尝试“文件名 (2).扩展名”“文件名 (3).扩展名”；原位置被清空的子文件夹会保留。")
                        Text("开启“同时移动同名 XMP”后，同目录、同主文件名的 .xmp 会随原片一起移动，并在原片因重名改为 (2) 时同步改名。关闭时 .xmp 不参与整理、留在原处。没有唯一可移动同名原片的 XMP 会留在原处，其中孤立或归属不明确的 XMP 会在“留在原处”列出；本版本不处理 .acr 或 .lrcat-data。")
                    }

                    ruleSection(
                        icon: "exclamationmark.shield",
                        title: "开始之前"
                    ) {
                        Text("整理完成后，可在完成页点击“撤回本次整理”，把文件移回原路径，并移除本次新建且已空的文件夹；原位置被占用或目标文件缺失时会停止，不覆盖任何文件。")
                        Text("完成页的撤回对应最近一次成功整理；顶部的“历史整理”会保存最近 50 次成功整理，退出重进后仍可撤回。历史记录只保存在这台 Mac 上，包含原路径和目标路径。被删空的原片子目录会在撤回时按原路径重建；整个大文件夹不存在或原位置出现同名文件/符号链接时仍会停止。建议先备份原片，核对预览后再开始整理。")
                    }
                }
                .padding(24)
            }
        }
        .frame(width: 610, height: 680)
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
