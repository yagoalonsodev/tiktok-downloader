import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var baseURL = APIConfiguration.baseURLString
    @State private var connectionStatus = "Sin comprobar"
    @State private var isChecking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://192.168.x.x:8000", text: $baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("Servidor backend")
                } footer: {
                    Text("En iPhone físico usa la IP local de tu Mac, no localhost. El backend debe arrancarse con --host 0.0.0.0 --port 8000.")
                }

                Section("Conexión") {
                    HStack {
                        Text("Estado")
                        Spacer()
                        Text(connectionStatus)
                            .foregroundStyle(.secondary)
                    }

                    Button(isChecking ? "Comprobando..." : "Probar conexión") {
                        Task { await testConnection() }
                    }
                    .disabled(isChecking)
                }
            }
            .navigationTitle("Ajustes")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        APIConfiguration.baseURLString = baseURL
                        dismiss()
                    }
                }

                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }

    private func testConnection() async {
        isChecking = true
        defer { isChecking = false }

        APIConfiguration.baseURLString = baseURL

        do {
            try await TikTokAPIService.shared.healthCheck()
            connectionStatus = "Conectado"
        } catch {
            connectionStatus = error.localizedDescription
        }
    }
}

#Preview {
    SettingsView()
}
