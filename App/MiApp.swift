import SwiftUI
import WidgetKit

@main
struct MiApp: App {
    @State private var mensaje: String = ""
    
    private var sharedDefaults: UserDefaults? {
        let groupID = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? "group.com.miapp.personal"
        return UserDefaults(suiteName: groupID)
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
                    sharedDefaults?.set(mensaje, forKey: "mensaje")
                    WidgetCenter.shared.reloadAllTimelines()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .onAppear {
                mensaje = sharedDefaults?.string(forKey: "mensaje") ?? ""
            }
        }
    }
}