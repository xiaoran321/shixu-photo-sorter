import AppKit
import PhotoSorterCore
import SwiftUI

struct ReadyView: View {
    @ObservedObject var model: AppModel
    let plan: SortPlan
    @StateObject private var confirmationState = ViewState(false)

    var body: some View {
        VStack(spacing: 14) {
            if let folder = model.folderURL {
                FolderBanner(
                    url: folder,
                    onChange: { model.chooseFolder() }
                )
            }

            SettingsCard(model: model, plan: plan)

            PreviewCard(
                model: model,
                plan: plan,
                showingConfirmation: $confirmationState.value
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .alert("开始移动文件？", isPresented: $confirmationState.value) {
            Button("取消", role: .cancel) {}
            Button("移动 \(model.plan?.movableCount ?? plan.movableCount) 个文件") {
                model.startSorting()
            }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var confirmationMessage: String {
        let current = model.plan ?? plan
        let hierarchyNote = current.usesMonthOrYearFolders
            ? "本次日期文件夹超过 15 个，已按月份或年份分层。"
            : ""
        let xmpNote = current.xmpCount > 0
            ? "\(current.xmpCount) 个 XMP 附属文件会随原片一起移动。"
            : ""
        return """
        将把 \(current.movableCount) 个文件移动到 \(current.groups.count) 个时间文件夹中。\(hierarchyNote)\(xmpNote)这是移动，不是复制；来自根目录和各个子目录的文件都会出现在对应的时间文件夹内。

        不会覆盖已有文件；重名文件会自动加序号。无法识别的文件留在原处。整理完成后可在完成页撤回这一次整理，但撤回只对当前完成页有效，请确认预览后再继续。
        """
    }
}

private struct SettingsCard: View {
    @ObservedObject var model: AppModel
    let plan: SortPlan

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("分类间隔")
                        .font(.system(size: 13, weight: .semibold))
                    Text(model.intervalDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(model.intervalSummary)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.brandOrange)
            }

            HStack(spacing: 12) {
                IntervalSegmentedControl(model: model)

                if model.choice == .custom {
                    CustomMinutesEditor(model: model)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.16), value: model.choice)

            if model.choice == .oneDay {
                DayStartTimeControl(model: model)
                    .transition(.opacity)
            }

            XMPCompanionToggleRow(
                enabled: model.moveXMPCompanions,
                xmpCount: plan.xmpCount
            ) {
                model.setMoveXMPCompanions(!model.moveXMPCompanions)
            }

            Divider()

            HStack(spacing: 10) {
                StatItem(
                    title: "可整理文件",
                    value: plan.movableCount,
                    tint: .brandOrange
                )
                Divider().frame(height: 26)
                StatItem(
                    title: "EXIF 回退",
                    value: plan.exifCount,
                    tint: .brandBlue
                )
                Divider().frame(height: 26)
                StatItem(
                    title: "将创建文件夹",
                    value: plan.groups.count,
                    tint: .brandTeal
                )
                Divider().frame(height: 26)
                StatItem(
                    title: "留在原处",
                    value: plan.unclassifiedCount,
                    tint: .secondary
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .shixuCard(cornerRadius: 16)
    }

}

private struct DayStartTimeControl: View {
    @ObservedObject var model: AppModel
    @StateObject private var hourPopoverState = ViewState(false)
    @StateObject private var minutePopoverState = ViewState(false)

    private var hour: Int { model.dayStartMinutes / 60 }
    private var minute: Int { model.dayStartMinutes % 60 }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sunrise.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.brandOrange)
                .frame(width: 20)

            Text("每天从")
                .font(.system(size: 12.5, weight: .medium))

            Button {
                hourPopoverState.value.toggle()
            } label: {
                timeChip(hour)
            }
            .buttonStyle(PlainPressButtonStyle())
            .accessibilityLabel("一天窗口开始时间的小时")
            .accessibilityValue(String(format: "%02d 时", hour))
            .popover(isPresented: $hourPopoverState.value) {
                WheelTimePopover(
                    title: "滚动选择开始小时",
                    values: Array(0...23),
                    selected: hour,
                    onSelect: { value in
                        model.setDayStartMinutes(value * 60 + minute, debounce: true)
                    },
                    onDone: {
                        hourPopoverState.value = false
                    }
                )
            }

            Text(":")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            Button {
                minutePopoverState.value.toggle()
            } label: {
                timeChip(minute)
            }
            .buttonStyle(PlainPressButtonStyle())
            .accessibilityLabel("一天窗口开始时间的分钟")
            .accessibilityValue(String(format: "%02d 分", minute))
            .popover(isPresented: $minutePopoverState.value) {
                WheelTimePopover(
                    title: "滚动选择开始分钟",
                    values: Array(0...59),
                    selected: minute,
                    onSelect: { value in
                        model.setDayStartMinutes(hour * 60 + value, debounce: true)
                    },
                    onDone: {
                        minutePopoverState.value = false
                    }
                )
            }

            Text("开始，到次日同一时间")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.brandOrange.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.brandOrange.opacity(0.15), lineWidth: 1)
        )
        .help("只对“1 天”间隔生效。例如设为 02:00，窗口就是当天 02:00 到次日 02:00；正好在 02:00 的文件归入后一个窗口。月份和年份按窗口开始日期判断。")
    }

    private func timeChip(_ value: Int) -> some View {
        Text(String(format: "%02d", value))
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color.brandOrange)
            .frame(width: 30)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.brandOrange.opacity(0.26), lineWidth: 1)
            )
    }
}

private struct WheelTimePopover: View {
    let title: String
    let values: [Int]
    let selected: Int
    let onSelect: (Int) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            WheelValuePicker(values: values, value: selected, onChange: onSelect)
                .frame(width: 112, height: 150)
            Text("滚动鼠标滚轮或按 ↑ ↓ 选择")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("完成") {
                onDone()
            }
            .buttonStyle(SoftButtonStyle(minHeight: 28))
            .keyboardShortcut(.defaultAction)
        }
        .padding(14)
    }
}

/// Turns scroll deltas into wheel-picker steps. A positive vertical delta
/// (scrolling up) moves to the previous, smaller value; scrolling down moves
/// to the next, larger value.
struct WheelScrollAccumulator {
    private let preciseStep: CGFloat = 18
    private var remainder: CGFloat = 0

    init() {}

    mutating func steps(for deltaY: CGFloat, precise: Bool) -> Int {
        guard deltaY != 0 else { return 0 }
        if precise {
            remainder += deltaY
            var steps = 0
            while remainder >= preciseStep {
                remainder -= preciseStep
                steps -= 1
            }
            while remainder <= -preciseStep {
                remainder += preciseStep
                steps += 1
            }
            return steps
        }
        let magnitude = max(1, Int(abs(deltaY).rounded(.up)))
        return deltaY > 0 ? -magnitude : magnitude
    }

    mutating func reset() {
        remainder = 0
    }
}

private struct WheelValuePicker: NSViewRepresentable {
    let values: [Int]
    let value: Int
    let onChange: (Int) -> Void

    func makeNSView(context: Context) -> WheelPickerNSView {
        let picker = WheelPickerNSView(values: values, selected: value)
        picker.onSelect = onChange
        return picker
    }

    func updateNSView(_ nsView: WheelPickerNSView, context: Context) {
        nsView.onSelect = onChange
        nsView.update(values: values, selected: value)
    }
}

final class WheelPickerNSView: NSView {
    private var values: [Int]
    private var selectedIndex: Int
    private var accumulator = WheelScrollAccumulator()
    private let rowHeight: CGFloat = 30
    var onSelect: ((Int) -> Void)?

    init(values: [Int], selected: Int) {
        self.values = values
        self.selectedIndex = values.firstIndex(of: selected) ?? 0
        super.init(frame: .zero)
        setAccessibilityRole(.list)
        setAccessibilityLabel("滚动选择数值")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 112, height: 150)
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    func update(values newValues: [Int], selected: Int) {
        if values != newValues {
            values = newValues
            selectedIndex = newValues.firstIndex(of: selected) ?? 0
            needsDisplay = true
            return
        }
        if let index = newValues.firstIndex(of: selected), index != selectedIndex {
            selectedIndex = index
            needsDisplay = true
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let steps = accumulator.steps(
            for: event.scrollingDeltaY,
            precise: event.hasPreciseScrollingDeltas
        )
        if steps != 0 {
            move(by: steps)
        }
        if event.phase == .ended || event.phase == .cancelled
            || event.momentumPhase == .ended || event.momentumPhase == .cancelled {
            accumulator.reset()
        }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126:
            move(by: -1)
        case 125:
            move(by: 1)
        default:
            super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    func move(by steps: Int) {
        guard !values.isEmpty else { return }
        let nextIndex = min(max(selectedIndex + steps, 0), values.count - 1)
        guard nextIndex != selectedIndex else { return }
        selectedIndex = nextIndex
        needsDisplay = true
        NSHapticFeedbackManager.defaultPerformer.perform(
            .alignment,
            performanceTime: .now
        )
        onSelect?(values[selectedIndex])
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty,
              let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        let brandColor = NSColor(
            srgbRed: 0.92,
            green: 0.34,
            blue: 0.16,
            alpha: 1
        )
        let centerY = bounds.midY
        let highlightRect = NSRect(
            x: 4,
            y: centerY - rowHeight / 2,
            width: bounds.width - 8,
            height: rowHeight
        )
        context.setFillColor(brandColor.withAlphaComponent(0.10).cgColor)
        context.addPath(
            CGPath(
                roundedRect: highlightRect,
                cornerWidth: 8,
                cornerHeight: 8,
                transform: nil
            )
        )
        context.fillPath()

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        for offset in -2...2 {
            let index = selectedIndex + offset
            guard values.indices.contains(index) else { continue }
            let distance = abs(offset)
            let alpha: CGFloat = distance == 0 ? 1 : (distance == 1 ? 0.52 : 0.24)
            let font = NSFont.monospacedDigitSystemFont(
                ofSize: distance == 0 ? 16 : 13,
                weight: distance == 0 ? .semibold : .regular
            )
            let color = distance == 0
                ? brandColor
                : NSColor.labelColor.withAlphaComponent(alpha)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
            let text = String(format: "%02d", values[index]) as NSString
            let textHeight = text.size(withAttributes: attributes).height
            let rowY = centerY - rowHeight / 2 - CGFloat(offset) * rowHeight
            text.draw(
                in: NSRect(
                    x: 0,
                    y: rowY + (rowHeight - textHeight) / 2,
                    width: bounds.width,
                    height: textHeight
                ),
                withAttributes: attributes
            )
        }
    }
}

private struct XMPCompanionToggleRow: View {
    let enabled: Bool
    let xmpCount: Int
    let onToggle: () -> Void

    private var detailText: String {
        if enabled {
            return xmpCount > 0
                ? "将随原片移动 \(xmpCount) 个 .xmp，并同步改名"
                : "已开启；本次预览没有找到可配对的同名 .xmp"
        }
        return "关闭时 .xmp 留在原处，不参与整理"
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "paperclip")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(enabled ? Color.brandBlue : Color.secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text("同时移动同名 XMP")
                    .font(.system(size: 12.5, weight: .medium))
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 8)

            Button(action: onToggle) {
                Capsule(style: .continuous)
                    .fill(enabled ? Color.brandOrange : Color.primary.opacity(0.18))
                    .frame(width: 38, height: 22)
                    .overlay(alignment: enabled ? .trailing : .leading) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 18, height: 18)
                            .padding(2)
                            .shadow(color: Color.black.opacity(0.18), radius: 2, x: 0, y: 1)
                    }
            }
            .buttonStyle(PlainPressButtonStyle())
            .animation(.easeInOut(duration: 0.16), value: enabled)
            .accessibilityLabel("同时移动同名 XMP 附属文件")
            .accessibilityValue(enabled ? "开启" : "关闭")
            .help("开启后，与原片同目录、同主文件名的 .xmp 会一起移动并在重名时同步改名；不会移动 .acr 文件。")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(enabled ? 0.045 : 0.025))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct IntervalSegmentedControl: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(IntervalChoice.allCases) { option in
                let isSelected = model.choice == option
                Button {
                    model.setChoice(option)
                } label: {
                    Text(option.title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.76))
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.brandOrange : Color.clear)
                        )
                        .shadow(
                            color: isSelected ? Color.brandOrange.opacity(0.22) : Color.clear,
                            radius: 4,
                            x: 0,
                            y: 2
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainPressButtonStyle())
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.075), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.15), value: model.choice)
    }
}

private struct StatItem: View {
    let title: String
    let value: Int
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(value)")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CustomMinutesEditor: View {
    @ObservedObject var model: AppModel
    @StateObject private var textState = ViewState("")
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField("分钟", text: $textState.value)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
                .focused($isFocused)
                .onSubmit {
                    commit()
                }

            Text("分钟")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize()

            Stepper(
                "自定义分钟",
                value: customMinutesBinding,
                in: GroupingSchedule.allowedMinutes,
                step: 5
            )
            .labelsHidden()
        }
        .onAppear {
            textState.value = String(model.customMinutes)
        }
        .onChange(of: model.customMinutes) { newValue in
            if !isFocused {
                textState.value = String(newValue)
            }
        }
        .onChange(of: isFocused) { focused in
            if !focused {
                commit()
            }
        }
    }

    private var customMinutesBinding: Binding<Int> {
        Binding(
            get: { model.customMinutes },
            set: { newValue in
                commit(newValue)
                textState.value = String(model.customMinutes)
            }
        )
    }

    private func commit(_ proposed: Int? = nil) {
        let trimmed = textState.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = proposed ?? Int(trimmed) ?? model.customMinutes
        model.setCustomMinutes(value)
        textState.value = String(model.customMinutes)
    }
}

private struct PreviewCard: View {
    @ObservedObject var model: AppModel
    let plan: SortPlan
    @Binding var showingConfirmation: Bool

    var body: some View {
        VStack(spacing: 0) {
            previewHeader

            Divider()

            ShixuScrollView {
                Group {
                    if plan.groups.count > 80 {
                        LazyVStack(spacing: 8) {
                            previewRows
                        }
                    } else {
                        VStack(spacing: 8) {
                            previewRows
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shixuCard(cornerRadius: 18)
    }

    private var previewHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("整理预览")
                    .font(.system(size: 14, weight: .semibold))
                Text(previewSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }

            Spacer()

            if model.isScanning {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在更新…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Button {
                    model.rescan()
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                }
                .buttonStyle(PlainPressButtonStyle())
                .help("重新扫描当前文件夹及其所有子目录")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var previewSubtitle: String {
        let hierarchy = plan.usesMonthOrYearFolders ? " · 已按月份/年份分层" : ""
        let xmp = plan.xmpCount > 0 ? " · XMP 随行 \(plan.xmpCount)" : ""
        return "\(plan.groups.count) 个时间文件夹 · \(plan.movableCount) 个文件 · 已扫描子目录\(hierarchy)\(xmp)"
    }

    @ViewBuilder
    private var previewRows: some View {
        if plan.groups.isEmpty {
            EmptyPreview()
        } else {
            ForEach(plan.groups) { group in
                GroupRow(
                    group: group,
                    isExpanded: model.expandedGroupIDs.contains(group.id),
                    onToggle: { model.toggleGroup(group.id) }
                )
            }
        }

        if !plan.unclassified.isEmpty {
            UnclassifiedPanel(files: plan.unclassified)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Image(systemName: plan.renamedCount > 0 ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(plan.renamedCount > 0 ? Color.orange : Color.secondary)

            Text(footerNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 12)

            Button {
                showingConfirmation = true
            } label: {
                Label("整理 \(plan.movableCount) 个文件", systemImage: "folder.badge.plus")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(plan.isEmpty || model.isScanning || model.isSorting)
            .help(plan.isEmpty ? "没有可移动的文件" : "先确认，再将文件移动到对应的日期时间文件夹")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var footerNote: String {
        if plan.isEmpty {
            return "没有可移动的文件。无法识别或不符合规则的文件会留在原处。"
        }
        var parts: [String] = []
        if plan.exifCount > 0 {
            parts.append("\(plan.exifCount) 个文件回退使用 EXIF 时间")
        }
        if plan.xmpCount > 0 {
            parts.append("\(plan.xmpCount) 个 XMP 附属文件随原片移动")
        }
        if plan.renamedCount > 0 {
            parts.append("\(plan.renamedCount) 个重名文件自动加序号")
        }
        let prefix = parts.isEmpty ? "" : parts.joined(separator: "；") + "；"
        return prefix + "只移动，不复制；无法识别的文件留在原处。完成后可在完成页撤回本次整理。"
    }
}

private struct GroupRow: View {
    let group: SortGroup
    let isExpanded: Bool
    let onToggle: () -> Void

    private var exifCount: Int {
        group.moves.filter { $0.timeSource.isEXIF }.count
    }

    private var xmpCount: Int {
        group.moves.reduce(0) { $0 + $1.companions.filter { $0.kind == .xmp }.count }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.brandOrange.opacity(0.11))
                        Image(systemName: "folder.fill")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.brandOrange)
                    }
                    .frame(width: 34, height: 34)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.relativeDirectoryPath)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        HStack(spacing: 5) {
                            Text("\(group.moves.count) 个文件")
                            if exifCount > 0 {
                                Text("· 含 \(exifCount) 个 EXIF 时间")
                                    .foregroundStyle(Color.brandBlue)
                            }
                            if xmpCount > 0 {
                                Text("· 含 \(xmpCount) 个 XMP")
                                    .foregroundStyle(Color.brandBlue)
                            }
                            if group.moves.contains(where: \.wasRenamed) {
                                Text("· 含重名改名")
                                    .foregroundStyle(Color.orange)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainPressButtonStyle())
            .accessibilityLabel("\(group.relativeDirectoryPath)，\(group.moves.count) 个文件")
            .accessibilityHint(isExpanded ? "收起这个文件夹的文件列表" : "展开查看这个文件夹的文件列表")

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(Array(group.moves.enumerated()), id: \.offset) { index, move in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 41)
                                .padding(.trailing, 12)
                        }
                        PlannedFileRow(move: move)
                    }
                }
                .padding(.bottom, 7)
                .transition(.opacity)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.16), value: isExpanded)
    }
}

private struct PlannedFileRow: View {
    let move: PlannedMove

    private var timeLabel: String {
        move.timeSource.isEXIF
            ? "\(move.timeSource.displayName) · \(move.matchedText)"
            : move.matchedText
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "photo")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.brandOrange.opacity(0.82))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(move.destinationFilename)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if move.wasRenamed {
                    Text(renameDetail)
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !move.companions.isEmpty {
                    Label(companionDetail, systemImage: "paperclip")
                        .font(.caption2)
                        .foregroundStyle(Color.brandBlue)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            Text(timeLabel)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(
                    move.timeSource.isEXIF
                        ? Color.brandBlue
                        : Color.secondary.opacity(0.75)
                )
                .lineLimit(1)
                .truncationMode(.middle)
                .help("时间来源：\(move.timeSource.displayName)；原始值：\(move.matchedText)")
        }
        .padding(.leading, 41)
        .padding(.trailing, 13)
        .padding(.vertical, 7)
        .help(move.source.path)
    }

    private var renameDetail: String {
        if let path = move.sourceRelativePath, path.contains("/") {
            return "来自 \(path)"
        }
        return "原名：\(move.filename)"
    }

    private var companionDetail: String {
        "随行 " + move.companions
            .filter { $0.kind == .xmp }
            .map(\.destinationFilename)
            .joined(separator: "、")
    }
}

private struct UnclassifiedPanel: View {
    let files: [UnclassifiedFile]
    @StateObject private var expansionState = ViewState(false)

    var body: some View {
        VStack(spacing: 0) {
            Button {
                expansionState.value.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.orange)
                    Text("\(files.count) 个文件留在原处")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text(expansionState.value ? "收起" : "查看原因")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainPressButtonStyle())
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if expansionState.value {
                VStack(spacing: 0) {
                    ForEach(Array(files.enumerated()), id: \.offset) { index, file in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 29)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "doc")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.displayPath)
                                    .font(.system(size: 12))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(file.reason.message)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 10)
                        .help(file.url.path)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.15), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.16), value: expansionState.value)
    }
}

private struct EmptyPreview: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(.secondary)
            Text("没有可整理的文件")
                .font(.headline)
            Text("请确认文件名或图片 EXIF 中包含有效的日期和时间，且精确到秒。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
