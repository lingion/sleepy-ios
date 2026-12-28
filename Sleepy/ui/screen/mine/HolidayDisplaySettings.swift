import SwiftUI

/// Holiday presentation belongs to schedule settings; mappings and shared dates have their own page.
struct HolidayDisplaySettings: View {
    @Environment(\.localWakeUpColors) private var colors
    @State private var holidayGrey = AppPrefs.shared.isHolidayGreyHoliday()
    @State private var weekendGrey = AppPrefs.shared.isHolidayGreyWeekend()
    @State private var ignoreWorkday = AppPrefs.shared.isHolidayIgnoreWorkday()
    @State private var style = AppPrefs.shared.getHolidayStyle()
    private let prefs = AppPrefs.shared

    // 不自带卡壳 — 外层折叠卡(SettingsCard)已经供面, 这里再套一层会卡中卡;
    // 行距改 0, 开关行各自带内距, 样式选择块改用 DisplayBlock 自带内距(对齐安卓)。
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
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
            DisplayBlock {
                DisplayChoiceBlock(title: L10n.format("settings_holiday_style")) {
                    SettingsChoiceControl(options: [("grey", L10n.format("settings_holiday_style_grey")),
                                                    ("strikethrough", L10n.format("settings_holiday_style_strikethrough"))],
                                          selected: style, onSelect: {
                                              style = $0; prefs.setHolidayStyle($0)
                                          })
                }
            }
        }
        .accessibilityIdentifier("holiday_display_settings")
    }
}
