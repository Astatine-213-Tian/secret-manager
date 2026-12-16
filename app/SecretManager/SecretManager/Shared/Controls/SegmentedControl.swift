import SwiftUI

/// The app's own choice among a few options, all in view.
struct SegmentedControl<Value: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    init(_ title: String, selection: Binding<Value>, options: [Value], label: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.options = options
        self.label = label
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button(label(option)) { selection = option }
                    .buttonStyle(SegmentStyle(isSelected: option == selection, namespace: namespace))
            }
        }
        .padding(Layout.segmentInset)
        .background(Palette.controlFill, in: .rect(cornerRadius: Layout.controlRadius))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: selection)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                // A choice not made yet is none of the options.
                if !options.contains(selection) {
                    Text("Not Set").tag(selection)
                }
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
        }
    }
}
