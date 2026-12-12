import SwiftUI

/// Holiday presentation belongs to schedule settings; mappings and shared dates have their own page.
struct HolidayDisplaySettings: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @State private var holidayGrey = AppPrefs.shared.isHolidayGreyHoliday()
    @State private var weekendGrey = AppPrefs.shared.isHolidayGreyWeekend()
    @State private var ignoreWorkday = AppPrefs.shared.isHolidayIgnoreWorkday()
    @State private var style = AppPrefs.shared.getHolidayStyle()
    private let prefs = AppPrefs.shared

    // ← v1.1.0 HolidayDisplaySettings 是 DisplaySettingsGroup(richContent=true) 内容体,
    //   不自带卡壳(外层折叠卡/分组供面); 读写语义与控件逐项不变。
    var body: some View {
        DisplaySettingsGroup(richContent: true) {
            SettingToggleRow(label: L10n.format("settings_holiday_holiday"),
                             subtitle: L10n.format("settings_holiday_holiday_sub"), checked: holidayGrey,
                             showTopSeparator: false) {
                holidayGrey = $0; prefs.setHolidayGreyHoliday($0)
            }
            .accessibilityIdentifier("holiday_display_holiday")
            SettingToggleRow(label: L10n.format("settings_holiday_weekend"),
                             subtitle: L10n.format("settings_holiday_weekend_sub"), checked: weekendGrey) {
                weekendGrey = $0; prefs.setHolidayGreyWeekend($0)
            }
            .accessibilityIdentifier("holiday_display_weekend")
            if weekendGrey {
                SettingToggleRow(label: L10n.format("settings_appearance_workday_visible"),
                                 subtitle: L10n.format("settings_holiday_workday_sub"), checked: ignoreWorkday) {
                    ignoreWorkday = $0; prefs.setHolidayIgnoreWorkday($0)
                }
                .accessibilityIdentifier("holiday_display_workday")
            }
            if uiStyle == .liquidGlass {
                SettingsFooter(L10n.format("settings_holiday_style"))
            } else {
                Text(L10n.format("settings_holiday_style"))
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
            }
            SegmentedSwitcher(options: [("grey", L10n.format("settings_holiday_style_grey")),
                                        ("strikethrough", L10n.format("settings_holiday_style_strikethrough"))],
                              selected: style, onSelect: {
                                  style = $0; prefs.setHolidayStyle($0)
                              }, containerColor: colors.surfaceContainerHighest)
                // ← v1.1.0 ScheduleDisplayGroups.kt: Modifier.fillMaxWidth().padding(vertical = 12.dp)
                .padding(.vertical, 12)
        }
        .accessibilityIdentifier("holiday_display_settings")
    }
}
