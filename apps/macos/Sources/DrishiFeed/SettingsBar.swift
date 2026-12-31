import SwiftUI

enum BasketSettingsTab: String, CaseIterable, Identifiable {
    case connection, appearance, reading, ai, storage, diagnostics

    var id: Self { self }
    var title: String { self == .ai ? "AI" : rawValue.capitalized }
    var icon: String {
        switch self {
        case .connection: "network"
        case .appearance: "paintpalette"
        case .reading: "book"
        case .ai: "sparkles"
        case .storage: "internaldrive"
        case .diagnostics: "list.bullet.rectangle"
        }
    }
}

struct BasketSettingsBar: View {
    @Environment(\.basketStyle) private var style
    @Binding var selection: BasketSettingsTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(BasketSettingsTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon).font(.system(size: 17)).frame(height: 20)
                        Text(tab.title).font(.system(size: BasketTokens.labelSize))
                    }
                    .foregroundStyle(selected ? style.accent : style.color(BasketTokens.text))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(selected ? style.accent.opacity(0.14) : .clear,
                                in: .rect(cornerRadius: BasketTokens.radius))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .basketChrome(.toolbar, fallback: style.color(style.palette.surface))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings tabs")
    }
}
