import SwiftUI

struct JoinFamilyView: View {
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

    @State private var link = ""
    @State private var isJoining = false
    @State private var errorMessage: String?

    private var url: URL? {
        guard let url = URL(string: link.trimmed), url.scheme == "https" else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Sur l'appareil du parent administrateur, ouvrez Réglages puis « Inviter un appareil ».", systemImage: "1.circle.fill")
                    Label("Envoyez le lien à cet appareil (Messages, AirDrop, courriel…).", systemImage: "2.circle.fill")
                    Label("Touchez le lien reçu ici : l'app s'ouvre et rejoint la famille.", systemImage: "3.circle.fill")
                } header: {
                    Text("Comment rejoindre")
                }

                Section {
                    TextField("https://www.icloud.com/share/…", text: $link)
                        .autocorrectionDisabled()
#if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
#endif
                    Button {
                        join()
                    } label: {
                        if isJoining {
                            ProgressView()
                        } else {
                            Text("Rejoindre")
                        }
                    }
                    .disabled(url == nil || isJoining)
                } header: {
                    Text("Ou collez le lien d'invitation")
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    } else {
                        Text("Cet appareil doit être connecté à iCloud.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Rejoindre une famille")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", role: .cancel) { dismiss() }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
#endif
    }

    private func join() {
        guard let url else { return }
        isJoining = true
        errorMessage = nil
        Task {
            do {
                try await sync.acceptShare(from: url)
                dismiss()
            } catch {
                errorMessage = "Impossible de rejoindre : \(error.localizedDescription)"
            }
            isJoining = false
        }
    }
}
