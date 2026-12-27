import SwiftUI

/// Rounded-rectangle macOS pop-up dropdown matching Inlet's settings controls.
/// Keep outside grouped `Form` containers so macOS does not revert it to a borderless chevron.
struct SettingsDropdownPicker<SelectionValue: Hashable, Content: View>: View {
    private let title: LocalizedStringKey
    @Binding private var selection: SelectionValue
    private let content: () -> Content

    init(
        _ title: LocalizedStringKey,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        _selection = selection
        self.content = content
    }

    var body: some View {
        Picker(title, selection: $selection) {
            content()
        }
        .labelsHidden()
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.regular)
        .fixedSize()
    }
}

struct SettingsPageContainer<Content: View>: View {
    var onContentHeightChange: ((CGFloat) -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                onContentHeightChange?(height + 1)
            }
        }
    }
}

struct SettingsSectionCard<Content: View>: View {
    private let title: LocalizedStringKey?
    private let footer: LocalizedStringKey?
    private let content: () -> Content

    init(
        _ title: LocalizedStringKey? = nil,
        footer: LocalizedStringKey? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 10)
            }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(nsColor: .quaternarySystemFill),
                in: RoundedRectangle(cornerRadius: 12)
            )

            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            }
        }
    }
}
