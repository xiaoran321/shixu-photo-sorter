import SwiftUI

struct WelcomeView: View {
    let isTargeted: Bool
    let onChoose: () -> Void

    var body: some View {
        VStack(spacing: 15) {
            Spacer(minLength: 12)

            heroIcon

            Text("把文件夹拖到这里")
                .font(.system(size: 30, weight: .bold, design: .rounded))

            Text("递归扫描所有子目录；优先用文件名时间，找不到时再读图片 EXIF。日期文件夹超过 15 个时自动按月/年分层。")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button(action: onChoose) {
                Label("选择文件夹…", systemImage: "folder")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 3)

            HStack(spacing: 9) {
                feature(icon: "folder.badge.plus", text: "递归扫描")
                feature(icon: "doc.on.doc", text: "文件名优先")
                feature(icon: "camera", text: "EXIF 回退")
                feature(icon: "checkmark.shield", text: "不覆盖同名文件")
            }
            .padding(.top, 7)

            Spacer(minLength: 12)

            Text("支持 1 小时、6 小时、12 小时、1 天，以及 1–1440 分钟的自定义间隔")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.80))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.brandOrange : Color.primary.opacity(0.15),
                    style: StrokeStyle(
                        lineWidth: isTargeted ? 2.6 : 1.5,
                        lineCap: .round,
                        dash: [9, 7]
                    )
                )
        )
        .shadow(color: Color.black.opacity(0.035), radius: 18, x: 0, y: 9)
    }

    private var heroIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.brandOrange.opacity(0.10))
                .frame(width: 120, height: 120)
                .rotationEffect(.degrees(-9))
                .offset(x: -10, y: 2)

            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient.brand)
                .frame(width: 108, height: 108)
                .rotationEffect(.degrees(3))
                .shadow(color: Color.brandOrange.opacity(0.28), radius: 14, x: 0, y: 8)

            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.white)

            Image(systemName: "clock.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.brandOrange)
                .padding(8)
                .background(Circle().fill(Color.white))
                .shadow(color: Color.black.opacity(0.14), radius: 4, x: 0, y: 2)
                .offset(x: 40, y: 37)
        }
        .frame(width: 170, height: 140)
        .accessibilityHidden(true)
    }

    private func feature(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
    }
}
