import SwiftUI

struct ReaderSettingsView: View {
    @Binding var fontSize: Double
    @Binding var fontStyleRawValue: String
    @Binding var textColorHex: String
    @Binding var backgroundColorHex: String
    @Binding var turnStyleRawValue: String
    @Binding var brightness: Double
    @Binding var eyeProtection: Bool
    @Binding var themeRawValue: String
    @Binding var autoAdvanceInterval: Double
    @Binding var isAutoReading: Bool
    @Binding var textLineSpacing: Double
    @Binding var paragraphSpacing: Double
    @Binding var pageInset: Double
    @Binding var keepScreenOn: Bool
    @Binding var singleHandMode: Bool
    @Binding var showReadingStatus: Bool
    @Binding var pullToAddBookmark: Bool
    @Binding var nightTextColorHex: String
    @Binding var progressDisplayRawValue: String
    @Binding var showPhoneStatusBar: Bool

    let showContents: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isShowingFontPicker = false
    @State private var isShowingMoreSettings = false

    private var selectedFontStyle: ReaderFontStyle {
        ReaderFontStyle(rawValue: fontStyleRawValue) ?? .serif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 25) {
                    brightnessSettings
                    fontSettings
                    textColorSettings(selection: themeRawValue == ReaderTheme.dark.rawValue ? $nightTextColorHex : $textColorHex)
                    backgroundSettings
                    pageTurningSettings
                    autoReadingSettings
                }
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 28)
            }
            .background(Color(red: 0.92, green: 0.91, blue: 0.85))
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar
            }
        }
        .tint(Color(red: 0.74, green: 0.47, blue: 0.18))
        .preferredColorScheme(.light)
        .sheet(isPresented: $isShowingFontPicker) {
            NavigationStack {
                List {
                    ForEach(ReaderFontStyle.allCases) { style in
                        Button {
                            fontStyleRawValue = style.rawValue
                            isShowingFontPicker = false
                        } label: {
                            HStack {
                                Text(style.title)
                                    .font(Font(style.uiFont(size: 18)))
                                Spacer()
                                if style == selectedFontStyle {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
                .navigationTitle("字体")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { isShowingFontPicker = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $isShowingMoreSettings) {
            NavigationStack {
                Form {
                    Section("排版") {
                        settingSlider(
                            "行间距",
                            value: $textLineSpacing,
                            range: 0.2...0.9,
                            step: 0.05,
                            valueText: "\(Int((textLineSpacing * 100).rounded()))% 字号"
                        )
                        settingSlider(
                            "段间距",
                            value: $paragraphSpacing,
                            range: 0...40,
                            valueText: "\(Int(paragraphSpacing)) pt"
                        )
                        settingSlider(
                            "页边距",
                            value: $pageInset,
                            range: 12...48,
                            valueText: "\(Int(pageInset)) pt"
                        )
                    }

                    Section("阅读") {
                        Toggle("阅读时保持屏幕常亮", isOn: $keepScreenOn)
                        Toggle(isOn: $singleHandMode) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("单手模式")
                                Text("点击屏幕两侧翻页，中央显示工具栏")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle("显示进度、时间和电量", isOn: $showReadingStatus)
                        Picker("阅读进度", selection: $progressDisplayRawValue) {
                            ForEach(ReadingProgressDisplay.allCases) { display in
                                Text(display.title).tag(display.rawValue)
                            }
                        }
                        Toggle("下拉快速添加书签", isOn: $pullToAddBookmark)
                        Toggle("显示手机状态栏", isOn: $showPhoneStatusBar)
                    }
                }
                .navigationTitle("更多设置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { isShowingMoreSettings = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var brightnessSettings: some View {
        HStack(spacing: 13) {
            Text("亮度")
                .font(.subheadline)
            Slider(value: $brightness, in: 0.15...1)
                .accessibilityLabel("屏幕亮度")
            Toggle(isOn: $eyeProtection) {
                Label("护眼模式", systemImage: "eye")
            }
            .labelsHidden()
            .accessibilityLabel("护眼模式")
            .fixedSize()
        }
        .foregroundStyle(.primary)
        .padding(.top, 8)
    }

    private var fontSettings: some View {
        HStack(spacing: 10) {
            Text("字体")
                .font(.subheadline)
                .frame(width: 42, alignment: .leading)

            Button {
                fontSize = max(14, fontSize - 1)
            } label: {
                Image(systemName: "textformat.size.smaller")
                    .font(.system(size: 17))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(settingControlBackground)
                    .clipShape(Capsule())
            }
            .accessibilityLabel("减小字号")

            Text("\(Int(fontSize))")
                .font(.body.monospacedDigit())
                .frame(width: 30)
                .accessibilityLabel("字号 \(Int(fontSize))")

            Button {
                fontSize = min(34, fontSize + 1)
            } label: {
                Image(systemName: "textformat.size.larger")
                    .font(.system(size: 17))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(settingControlBackground)
                    .clipShape(Capsule())
            }
            .accessibilityLabel("增大字号")

            Button {
                isShowingFontPicker = true
            } label: {
                HStack(spacing: 5) {
                    Text(selectedFontStyle.title)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .frame(width: 94)
                .frame(height: 46)
                .background(settingControlBackground)
                .clipShape(Capsule())
            }
            .accessibilityLabel("选择字体，当前\(selectedFontStyle.title)")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    private func textColorSettings(selection: Binding<String>) -> some View {
        HStack(spacing: 14) {
            Text("颜色")
                .font(.subheadline)
                .frame(width: 42, alignment: .leading)
            colorSwatches(
                themeRawValue == ReaderTheme.dark.rawValue
                    ? ReaderColors.nightForegroundChoices
                    : ReaderColors.foregroundChoices,
                selection: selection
            )
        }
    }

    private var backgroundSettings: some View {
        HStack(alignment: .center, spacing: 14) {
            Text("背景")
                .font(.subheadline)
                .frame(width: 42, alignment: .leading)

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(ReaderColors.backgroundChoices) { option in
                        Button {
                            selectBackground(option)
                        } label: {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(ReaderColors.color(hex: option.hex))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9)
                                        .strokeBorder(
                                            backgroundColorHex == option.hex ? Color.primary : Color.primary.opacity(0.1),
                                            lineWidth: backgroundColorHex == option.hex ? 2 : 1
                                        )
                                }
                                .frame(width: 66, height: 46)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(option.title)背景")
                    }

                    ColorPicker(selection: customBackgroundBinding, supportsOpacity: false) {
                        VStack(spacing: 2) {
                            Image(systemName: "plus")
                            Text("自定义")
                                .font(.caption2)
                        }
                        .frame(width: 66, height: 46)
                        .background(settingControlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .labelsHidden()
                    .accessibilityLabel("自定义阅读背景颜色")
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var pageTurningSettings: some View {
        HStack(spacing: 14) {
            Text("翻页")
                .font(.subheadline)
                .frame(width: 42, alignment: .leading)

            HStack(spacing: 3) {
                ForEach(ReaderTurnStyle.allCases) { style in
                    let isSelected = style.rawValue == turnStyleRawValue
                    Button {
                        turnStyleRawValue = style.rawValue
                    } label: {
                        Text(style.title)
                            .font(.caption.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background {
                                Capsule()
                                    .fill(isSelected ? Color(red: 0.98, green: 0.97, blue: 0.92) : .clear)
                            }
                            .foregroundStyle(isSelected ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(settingControlBackground)
            .clipShape(Capsule())
        }
    }

    private var autoReadingSettings: some View {
        HStack(spacing: 0) {
            Button {
                isAutoReading.toggle()
            } label: {
                Label(
                    isAutoReading ? "暂停自动阅读" : "开启自动阅读",
                    systemImage: isAutoReading ? "pause.fill" : "play.fill"
                )
                .font(.subheadline)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .accessibilityLabel(isAutoReading ? "暂停自动阅读" : "开启自动阅读")

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 25)

            Menu {
                ForEach([3, 5, 8, 12, 20], id: \.self) { seconds in
                    Button(turnStyleRawValue == ReaderTurnStyle.vertical.rawValue
                           ? "每 \(seconds) 秒滚动约一屏"
                           : "每 \(seconds) 秒翻页") {
                        autoAdvanceInterval = Double(seconds)
                    }
                }
            } label: {
                Label(turnStyleRawValue == ReaderTurnStyle.vertical.rawValue ? "滚动速度" : "翻页间隔", systemImage: "timer")
                    .font(.subheadline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(
                turnStyleRawValue == ReaderTurnStyle.vertical.rawValue
                    ? "自动阅读每 \(Int(autoAdvanceInterval)) 秒滚动约 85% 屏高"
                    : "自动翻页间隔，当前每 \(Int(autoAdvanceInterval)) 秒"
            )

            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: 1, height: 25)

            Button {
                isShowingMoreSettings = true
            } label: {
                Text("更多设置")
                    .font(.subheadline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .accessibilityLabel("打开更多阅读设置")
        }
        .foregroundStyle(.primary)
        .background(settingControlBackground)
        .clipShape(Capsule())
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            bottomBarButton("目录", systemImage: "list.bullet") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: showContents)
            }

            bottomBarButton("夜间", systemImage: "moon") {
                let turnOnNightMode = themeRawValue != ReaderTheme.dark.rawValue
                themeRawValue = turnOnNightMode ? ReaderTheme.dark.rawValue : ReaderTheme.paper.rawValue
                backgroundColorHex = turnOnNightMode ? ReaderTheme.dark.backgroundHex : ReaderTheme.paper.backgroundHex
            }

            bottomBarButton("设置", systemImage: "gearshape.fill") {
                isShowingMoreSettings = true
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Color(red: 0.92, green: 0.91, blue: 0.85))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)
        }
    }

    private var settingControlBackground: Color {
        Color.primary.opacity(0.07)
    }

    private var customBackgroundBinding: Binding<Color> {
        Binding(
            get: {
                ReaderColors.color(hex: backgroundColorHex.isEmpty ? ReaderTheme.paper.backgroundHex : backgroundColorHex)
            },
            set: { newColor in
                backgroundColorHex = ReaderColors.hex(color: newColor)
                themeRawValue = ReaderTheme.custom.rawValue
            }
        )
    }

    private func colorSwatches(
        _ choices: [ReaderColorChoice],
        selection: Binding<String>
    ) -> some View {
        HStack(spacing: 0) {
            ForEach(choices) { choice in
                let isSelected = selection.wrappedValue == choice.hex
                Button {
                    selection.wrappedValue = choice.hex
                } label: {
                    Circle()
                        .fill(ReaderColors.color(hex: choice.hex))
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    isSelected ? Color.primary : Color.primary.opacity(0.12),
                                    lineWidth: isSelected ? 2 : 1
                                )
                        }
                        .frame(width: 29, height: 29)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(choice.title)文字颜色")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func settingSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double = 1,
        valueText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
        }
        .padding(.vertical, 3)
    }

    private func bottomBarButton(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(title)
                    .font(.caption)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func selectBackground(_ choice: ReaderColorChoice) {
        backgroundColorHex = choice.hex
        switch choice.id {
        case "white":
            themeRawValue = ReaderTheme.paper.rawValue
        case "cream":
            themeRawValue = ReaderTheme.sepia.rawValue
        case "night":
            themeRawValue = ReaderTheme.dark.rawValue
        case "sage":
            themeRawValue = ReaderTheme.sage.rawValue
        case "blue":
            themeRawValue = ReaderTheme.blue.rawValue
        case "rose":
            themeRawValue = ReaderTheme.rose.rawValue
        default:
            themeRawValue = ReaderTheme.paper.rawValue
        }
    }
}
