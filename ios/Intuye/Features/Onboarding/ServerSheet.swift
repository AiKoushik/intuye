import IntuyeKit
import SwiftUI

/// Point the app at another backend: the one on your computer while testing, or your own server.
/// The address is checked before it's saved, and takes effect the next time Intuye opens.
struct ServerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ServerConfig.isCustom ? ServerConfig.label(ServerConfig.current) : ""
    @State private var checking = false
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("192.168.1.20:8000", text: $typed)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.done).onSubmit { Task { await save() } }
                } header: {
                    Text("Server")
                } footer: {
                    Text("Now \(ServerConfig.label(ServerConfig.current))\(ServerConfig.isCustom ? "" : ", the built-in one").")
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(LC.Color.danger) }
                }
                if saved {
                    Section { Label("Saved. Close Intuye and open it again to connect.", systemImage: "checkmark.circle") }
                }
                if ServerConfig.isCustom && !saved {
                    Section { Button("Use the built-in server") { reset() } }
                }
            }
            .lcGroupedBackground()
            .navigationTitle("Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(saved ? "Done" : "Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if checking { ProgressView() } else if !saved { Button("Save") { Task { await save() } }.disabled(typed.isEmpty) }
                }
            }
        }
    }

    private func save() async {
        error = nil
        guard let url = ServerConfig.parse(typed) else {
            error = "Use an address like 192.168.1.20:8000. Addresses outside your own network need https."
            return
        }
        checking = true; defer { checking = false }
        guard await APIClient.about(at: url) != nil else {
            error = "Couldn't reach \(ServerConfig.label(url)). Check the backend is running and on the same Wi-Fi."
            return
        }
        if ServerConfig.set(url) { await changed() } else { dismiss() }
    }

    private func reset() {
        if ServerConfig.set(nil) { Task { await changed() } }
    }

    /// Sign-ins belong to one server, so switching signs you out before it takes effect.
    private func changed() async {
        if model.phase == .signedIn { await model.signOut() }
        saved = true
    }
}
