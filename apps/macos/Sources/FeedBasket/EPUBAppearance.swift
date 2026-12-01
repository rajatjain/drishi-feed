import SwiftUI

struct EPUBAppearance: View {
    @Binding var font: String
    @Binding var size: Int
    @Binding var alignment: String

    static let fonts = ["publisher", "system", "Georgia", "Palatino", "Charter"]

    static func supportedFont(_ saved: String) -> String {
        fonts.contains(saved) ? saved : "publisher"
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Text("Font")
                Picker("Font", selection: $font) {
                    ForEach(Self.fonts, id: \.self) { choice in
                        Text(choice == "publisher" ? "Publisher Font" : choice == "system" ? "Default System Font" : choice)
                            .tag(choice)
                    }
                }.labelsHidden()
            }
            GridRow {
                Text("Size")
                Stepper("\(size)", value: $size, in: 13...36)
                    .monospacedDigit().accessibilityLabel("Font size")
            }
            GridRow {
                Text("Alignment")
                Picker("Alignment", selection: $alignment) {
                    Text("Publisher").tag("publisher")
                    ForEach(["left", "center", "right", "justify"], id: \.self) { value in
                        Image(systemName: value == "justify" ? "text.justify" : "text.align" + value)
                            .accessibilityLabel(value.capitalized).tag(value)
                    }
                }.labelsHidden().pickerStyle(.segmented)
            }
        }.padding().fixedSize()
    }
}

struct EPUBLocationEntry: View {
    let total: Int
    let go: (Int) -> Void
    @BasketState private var entry: String
    @FocusState private var editing: Bool

    init(current: Int, total: Int, go: @escaping (Int) -> Void) {
        self.total = total
        self.go = go
        _entry = BasketState(initialValue: String(current))
    }

    private var target: Int? {
        guard let n = Int(entry.trimmingCharacters(in: .whitespaces)), (1...total).contains(n) else { return nil }
        return n
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Go to location").font(.headline)
            HStack {
                TextField("1–\(total)", text: $entry)
                    .accessibilityLabel("Location from 1 to \(total)")
                    .frame(width: 90).focused($editing).onSubmit { if let target { go(target) } }
                Button("Go") { if let target { go(target) } }.disabled(target == nil)
            }
        }.padding().onAppear { editing = true }
    }
}
