import SwiftUI
import WidgetKit

@main
struct MiApp: App {
    // Este identificador conecta la app con el widget
    @AppStorage("mensaje", store: UserDefaults(suiteName: "group.com.miapp.personal"))
    var mensaje: String = "Hola desde mi app"

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 20) {
                Text("Panel de Control")
                    .font(.title.bold())
                
                TextField("Texto para el widget", text: $mensaje)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                
                Button("Actualizar Widget") {
                    // Fuerza al widget a refrescarse al instante
                    WidgetCenter.shared.reloadAllTimelines()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }
}