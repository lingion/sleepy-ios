import SwiftUI
import UIKit

/// A compact picker dialog with a bounded, naturally sized list.
struct CenteredPickerDialog<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    var titleIdentifier: String? = nil
    var maxContentHeight: CGFloat = 360
    /// 只有标题和按钮的弹窗传 false: 空正文测不出高度, 会按最大高度留出一块空白。
    var showsContent = true
    let onDismiss: () -> Void
    var footer: AnyView? = nil
    @ViewBuilder let content: () -> Content
    @State private var measuredHeight: CGFloat = 0
    @State private var titleHeight: CGFloat = 32
    @State private var footerHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let desiredContentHeight = showsContent
                ? min(measuredHeight > 0 ? measuredHeight : maxContentHeight, maxContentHeight)
                : 0
            let minimumContentHeight = min(desiredContentHeight, 56)
            let gapCount: CGFloat = (showsContent ? 1 : 0) + (footer == nil ? 0 : 1)
            // The keyboard can leave less height than the regular outer margin,
            // padding and gaps alone. Give those spaces up before clipping a
            // complete field; the title and fixed actions keep their own height.
            let regularSurroundingHeight: CGFloat = 96 + gapCount * 16
            let availableContentHeight = max(0, geometry.size.height - titleHeight - footerHeight)
            let availableSurroundingHeight = max(0, availableContentHeight - minimumContentHeight)
            let surroundingScale = min(1, availableSurroundingHeight / regularSurroundingHeight)
            let verticalPadding = 24 * surroundingScale
            let spacing = 16 * surroundingScale
            let outerMargin = 48 * surroundingScale
            let contentHeight = min(desiredContentHeight,
                                    max(min(minimumContentHeight, availableContentHeight), availableContentHeight
                                        - verticalPadding * 2 - gapCount * spacing - outerMargin))
            ZStack {
                SleepyScrim().ignoresSafeArea()
                    .contentShape(Rectangle()).onTapGesture(perform: onDismiss)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: spacing) {
                    Text(title).font(SleepyTypography.titleLarge).foregroundColor(colors.onSurface)
                        .accessibilityIdentifier(titleIdentifier ?? "")
                        .fixedSize(horizontal: false, vertical: true)
                        .background(GeometryReader { proxy in
                            Color.clear
                                .onAppear { updateMeasured(&titleHeight, to: proxy.size.height) }
                                .onChange(of: proxy.size.height) { updateMeasured(&titleHeight, to: $0) }
                        })
                    if showsContent {
                        ScrollView {
                            content().frame(maxWidth: .infinity)
                                .fixedSize(horizontal: false, vertical: true)
                                .background(GeometryReader { proxy in
                                    Color.clear
                                        .onAppear { updateMeasured(&measuredHeight, to: proxy.size.height) }
                                        .onChange(of: proxy.size.height) { updateMeasured(&measuredHeight, to: $0) }
                                })
                        }
                        .scrollDismissesKeyboardImmediatelyCompat()
                        .frame(height: contentHeight)
                    }
                    if let footer {
                        footer.fixedSize(horizontal: false, vertical: true)
                            .background(GeometryReader { proxy in
                                Color.clear
                                    .onAppear { updateMeasured(&footerHeight, to: proxy.size.height) }
                                    .onChange(of: proxy.size.height) { updateMeasured(&footerHeight, to: $0) }
                            })
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, verticalPadding)
                .frame(width: min(360, max(0, geometry.size.width - 48)), alignment: .leading)
                .sleepyDialogCard(colors)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("centered_picker_dialog")
                .accessibilityAction(.escape, onDismiss)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea(.container)
    }

    private func updateMeasured(_ target: inout CGFloat, to newValue: CGFloat) {
        guard newValue.isFinite, newValue >= 0, abs(newValue - target) > 0.5 else { return }
        target = newValue
    }
}

extension View {
    /// Present relative to the owning window, including layouts with a sidebar or bottom bar.
    func centeredDialog<Dialog: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Dialog) -> some View {
        modifier(CenteredDialogModifier(isPresented: isPresented, dialog: content))
    }
}

extension View {
    /// 删除与确认类弹窗的统一入口: 居中对话框加共享按钮行。点遮罩等同取消。
    func sleepyConfirmDialog(isPresented: Binding<Bool>,
                             title: String,
                             titleIdentifier: String,
                             message: String?,
                             confirmText: String,
                             cancelText: String? = nil,
                             confirmIdentifier: String = "confirm_dialog_confirm",
                             dismissIdentifier: String = "confirm_dialog_cancel",
                             destructive: Bool = false,
                             confirmEnabled: Bool = true,
                             thirdText: String? = nil,
                             thirdDestructive: Bool = false,
                             onThird: @escaping () -> Void = {},
                             onCancel: @escaping () -> Void = {},
                             onConfirm: @escaping () -> Void) -> some View {
        centeredDialog(isPresented: isPresented) {
            let cancel: () -> Void = {
                isPresented.wrappedValue = false
                onCancel()
            }
            CenteredPickerDialog(title: title, titleIdentifier: titleIdentifier,
                                 showsContent: message != nil, onDismiss: cancel, footer: AnyView(
                DialogActionButtons(
                    confirmText: confirmText,
                    onConfirm: {
                        isPresented.wrappedValue = false
                        onConfirm()
                    },
                    dismissText: cancelText ?? L10n.t("cancel"),
                    onDismiss: cancel,
                    thirdText: thirdText,
                    onThird: {
                        isPresented.wrappedValue = false
                        onThird()
                    },
                    destructive: destructive,
                    thirdDestructive: thirdDestructive,
                    confirmEnabled: confirmEnabled,
                    confirmIdentifier: confirmIdentifier,
                    dismissIdentifier: dismissIdentifier)
            )) {
                if let message {
                    ConfirmDialogMessage(text: message)
                }
            }
        }
    }
}

private struct ConfirmDialogMessage: View {
    @Environment(\.localWakeUpColors) private var colors
    let text: String

    var body: some View {
        Text(text)
            .font(SleepyTypography.bodyMedium)
            .foregroundColor(colors.onSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CenteredDialogModifier<Dialog: View>: ViewModifier {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var direction
    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Binding var isPresented: Bool
    let dialog: () -> Dialog

    func body(content: Content) -> some View {
        content.background(CenteredDialogPresenter(isPresented: isPresented, content: AnyView(
            dialog()
                .environment(\.localWakeUpColors, colors)
                .environment(\.sleepyUIStyle, style)
                .tint(colors.primary)
                .environment(\.layoutDirection, direction)
                .environment(\.sizeCategory, sizeCategory)
                .environment(\.locale, locale)
                .environment(\.calendar, calendar)
                .environment(\.timeZone, timeZone)
                .preferredColorScheme(colorScheme)
        )))
    }
}

private struct CenteredDialogPresenter: UIViewControllerRepresentable {
    let isPresented: Bool
    let content: AnyView

    func makeUIViewController(context: Context) -> DialogPresenterController { DialogPresenterController() }
    func updateUIViewController(_ controller: DialogPresenterController, context: Context) {
        controller.wanted = isPresented
        controller.dialog = content
        controller.reconcile()
    }
    static func dismantleUIViewController(_ controller: DialogPresenterController, coordinator: ()) {
        controller.tearDown()
    }
}

private final class DialogPresenterController: UIViewController {
    var wanted = false {
        didSet { if wanted != oldValue { retries = 0 } }
    }
    var dialog = AnyView(EmptyView())
    private var host: UIHostingController<AnyView>?
    private var scheduled = false
    private var retryScheduled = false
    private var transitioning = false
    private var tornDown = false
    private var retries = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        retries = 0
        reconcile()
    }
    func reconcile() {
        guard !tornDown, !scheduled, !transitioning else { return }
        guard wanted || host != nil else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduled = false
            guard !self.tornDown else { return }
            if self.wanted {
                if let host = self.host {
                    host.rootView = self.dialog
                    return
                }
                var presenter: UIViewController = self
                while let parent = presenter.parent { presenter = parent }
                guard self.view.window != nil, presenter.presentedViewController == nil,
                      !presenter.isBeingPresented, !presenter.isBeingDismissed else {
                    self.retryPresentation()
                    return
                }
                let host = UIHostingController(rootView: self.dialog)
                host.view.backgroundColor = .clear
                host.view.accessibilityViewIsModal = true
                host.modalPresentationStyle = .overFullScreen
                host.modalTransitionStyle = .crossDissolve
                self.host = host
                self.transitioning = true
                presenter.present(host, animated: true) { [weak self, weak host] in
                    guard let self, !self.tornDown else {
                        host?.dismiss(animated: false)
                        return
                    }
                    self.transitioning = false
                    if host?.presentingViewController == nil { self.host = nil }
                    self.reconcile()
                }
            } else if let host = self.host {
                self.transitioning = true
                host.dismiss(animated: true) { [weak self, weak host] in
                    guard let self else { return }
                    if self.host === host { self.host = nil }
                    self.transitioning = false
                    self.reconcile()
                }
            }
        }
    }

    func tearDown() {
        tornDown = true
        wanted = false
        host?.dismiss(animated: false)
        host = nil
    }

    private func retryPresentation() {
        guard wanted, !tornDown, !retryScheduled else { return }
        retries += 1
        retryScheduled = true
        // Native document/permission controllers can outlive their completion
        // callback. Keep waiting without stealing their presentation delegate.
        let delay: TimeInterval = retries < 10 ? 0.05 : 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            self.reconcile()
        }
    }
}

/// 居中对话框与弹层共用的遮罩: 取主题 scrim 色, 深色下加深以拉开层次。
struct SleepyScrim: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        colors.scrim.opacity(colorScheme == .dark ? 0.5 : 0.32)
    }
}

extension View {
    /// 居中对话框卡片的统一底色、圆角与阴影。
    func sleepyDialogCard(_ colors: WakeUpColorScheme) -> some View {
        background(colors.surfaceContainerHigh)
            .cornerRadius(SleepyShapes.extraLarge)
            .shadow(color: colors.scrim.opacity(0.2), radius: 8, y: 4)
    }
}

/// 复制命名弹窗: 课表与节次表复制共用。输入状态留在弹窗内,
/// 打字时不触发父级页面重算。
struct CopyNameDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    var titleIdentifier: String? = nil
    let fieldLabel: String
    /// 控件标识前缀: _name / _confirm / _cancel / _name_error / _save_error。
    let identifierPrefix: String
    let duplicateMessage: String
    let isNameTaken: (String) -> Bool
    /// 返回 true 表示已保存并关闭弹窗; 失败原因经回调给出。
    let onSave: (String, @escaping (String) -> Void) -> Bool
    let onDismiss: () -> Void
    @State private var copyName: String
    @State private var copying = false
    @State private var saveError: String? = nil

    init(title: String, titleIdentifier: String? = nil, fieldLabel: String,
         identifierPrefix: String, duplicateMessage: String, initialName: String,
         isNameTaken: @escaping (String) -> Bool,
         onSave: @escaping (String, @escaping (String) -> Void) -> Bool,
         onDismiss: @escaping () -> Void) {
        self.title = title
        self.titleIdentifier = titleIdentifier
        self.fieldLabel = fieldLabel
        self.identifierPrefix = identifierPrefix
        self.duplicateMessage = duplicateMessage
        self.isNameTaken = isNameTaken
        self.onSave = onSave
        self.onDismiss = onDismiss
        _copyName = State(initialValue: initialName)
    }

    var body: some View {
        let candidate = copyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = !candidate.isEmpty && !isNameTaken(candidate)
        let dismissIfIdle: () -> Void = {
            guard !copying else { return }
            onDismiss()
        }
        let actions = DialogActionButtons(confirmText: L10n.t("ok"), onConfirm: {
            guard valid, !copying else { return }
            copying = true
            if onSave(candidate, { saveError = $0 }) {
                onDismiss()
            }
            copying = false
        }, dismissText: L10n.t("cancel"), onDismiss: dismissIfIdle, confirmEnabled: valid && !copying,
            confirmIdentifier: "\(identifierPrefix)_confirm", dismissIdentifier: "\(identifierPrefix)_cancel")
        return CenteredPickerDialog(title: title, titleIdentifier: titleIdentifier,
                                    onDismiss: dismissIfIdle, footer: AnyView(actions)) {
            VStack(alignment: .leading, spacing: SettingsLayout.cardInset) {
                FieldTextField(text: $copyName, label: fieldLabel,
                               identifier: "\(identifierPrefix)_name", isError: !valid)
                    .disableAutocorrection(true)
                    .textInputAutocapitalization(.never)
                    .disabled(copying)
                if !candidate.isEmpty && !valid {
                    Text(duplicateMessage)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.error)
                        .accessibilityIdentifier("\(identifierPrefix)_name_error")
                }
                if let saveError {
                    Text(saveError)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.error)
                        .accessibilityIdentifier("\(identifierPrefix)_save_error")
                }
            }
        }
        .foregroundColor(colors.onSurface)
    }
}
