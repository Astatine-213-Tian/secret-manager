import SecretManagerCore
import SwiftUI

/// Takes a service address, and says why one cannot be used.
struct AddressField: View {
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.labelSpacing) {
            InputField("Address", text: $text, prompt: "https://secrets.example.com", isMonospaced: true)
                .autocorrectionDisabled()
                .onSubmit(submit)
            FieldNote(problem: ServiceAddress.problem(with: text))
        }
    }
}
