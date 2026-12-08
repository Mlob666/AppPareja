import SwiftUI
import WidgetKit

@main
struct MiApp: App {
    @State private var mensaje: String = ""
    
    // Busca automáticamente el contenedor compartido real firmado por SideStore
    private var sharedContainerURL: URL? {
        // Primero intenta el estándar
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.miapp.personal") {
            return url
        }
        // Si SideStore le cambió el nombre, busca la carpeta del grupo en el sistema
        let libraryURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        let groupContainers = libraryURL?.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Shared/AppGroup")
        if let folders = try? FileManager.default.contentsOfDirectory(at: groupContainers!, includingPropertiesForKeys: nil) {
            return folders.first
        }
        return nil
    }

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 20) {
                Text("Panel de Control")
                    .font(.title.bold())
                
                TextField("Texto para el widget", text: $mensaje)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                
                Button("Actualizar Widget") {
                    guardarDato(mensaje)
                    WidgetCenter.shared.reloadAllTimelines()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .onAppear {
                mensaje = leerDato()
            }
        }
    }
    
    private func guardarDato(_ texto: String) {
        guard let url = sharedContainerURL?.appendingPathComponent("dato.txt") else { return }
        try? texto.write(to: url, atomically: true, encoding: .utf8)
    }
    
    private func leerDato() -> String {
        guard let url = sharedContainerURL?.appendingPathComponent("dato.txt"),
              let texto = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return texto
    }
}