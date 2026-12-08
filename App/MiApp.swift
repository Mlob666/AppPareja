import SwiftUI
import Combine

@main
struct MiApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @State private var paginaActual: Int = 0
    @State private var ahora: Date = Date()
    
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    // 8 de marzo de 2023 a las 23:04 en España (CET = UTC+1)
    private static let startDate: Date = {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: "2023-03-08T23:04:00+01:00") ?? Date()
    }()
    
    var body: some View {
        ZStack {
            Color(red: 13/255, green: 10/255, blue: 18/255)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 16) {
                    TabView(selection: $paginaActual) {
                        TarjetaVista1(desde: Self.startDate, hasta: ahora)
                            .padding(.horizontal, 4)
                            .tag(0)
                        
                        TarjetaVista2(desde: Self.startDate, hasta: ahora)
                            .padding(.horizontal, 4)
                            .tag(1)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(height: 155)
                    
                    HStack(spacing: 8) {
                        Circle()
                            .fill(paginaActual == 0 ? Color.white : Color.white.opacity(0.2))
                            .frame(width: 6, height: 6)
                        Circle()
                            .fill(paginaActual == 1 ? Color.white : Color.white.opacity(0.2))
                            .frame(width: 6, height: 6)
                    }
                    .animation(.easeInOut(duration: 0.25), value: paginaActual)
                    
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 30)
            }
        }
        .onReceive(timer) { fecha in
            self.ahora = fecha
        }
    }
}

// MARK: - VISTA 1: Días, Horas, Minutos, Segundos totales
struct TarjetaVista1: View {
    let desde: Date
    let hasta: Date
    
    private var desglose: (dias: Int, horas: Int, minutos: Int, segundos: Int) {
        let diff = max(0, Int(hasta.timeIntervalSince(desde)))
        let dias = diff / 86400
        let horas = (diff % 86400) / 3600
        let minutos = (diff % 3600) / 60
        let segundos = diff % 60
        return (dias, horas, minutos, segundos)
    }
    
    var body: some View {
        TarjetaEstiloPareja(titulo: "JUNTOS POR") {
            let t = desglose
            HStack(spacing: 0) {
                CeldaTiempo(valor: "\(t.dias)", etiqueta: "días", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", t.horas), etiqueta: "horas", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", t.minutos), etiqueta: "minutos", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", t.segundos), etiqueta: "segundos", mostrarSeparador: false)
            }
        }
    }
}

// MARK: - VISTA 2: Años, Meses, Días, Horas, Minutos (referencia 23:04 España)
struct TarjetaVista2: View {
    let desde: Date
    let hasta: Date
    
    private static let calendarioEspana: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        return cal
    }()
    
    private var componentes: DateComponents {
        Self.calendarioEspana.dateComponents([.year, .month, .day, .hour, .minute], from: desde, to: hasta)
    }
    
    var body: some View {
        TarjetaEstiloPareja(titulo: "JUNTOS POR") {
            let c = componentes
            HStack(spacing: 0) {
                CeldaTiempo(valor: "\(max(0, c.year ?? 0))", etiqueta: "años", mostrarSeparador: true)
                CeldaTiempo(valor: "\(max(0, c.month ?? 0))", etiqueta: "meses", mostrarSeparador: true)
                CeldaTiempo(valor: "\(max(0, c.day ?? 0))", etiqueta: "días", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", max(0, c.hour ?? 0)), etiqueta: "horas", mostrarSeparador: true)
                CeldaTiempo(valor: String(format: "%02d", max(0, c.minute ?? 0)), etiqueta: "minutos", mostrarSeparador: false)
            }
        }
    }
}

// MARK: - Componentes Reutilizables
struct TarjetaEstiloPareja<Content: View>: View {
    let titulo: String
    @ViewBuilder let contenido: Content
    
    var body: some View {
        VStack(spacing: 18) {
            Text(titulo)
                .font(.system(size: 13, weight: .bold))
                .tracking(1.5)
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
            
            contenido
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 42/255, green: 22/255, blue: 54/255),
                    Color(red: 26/255, green: 16/255, blue: 36/255)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(24)
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.4), radius: 12, x: 0, y: 6)
    }
}

struct CeldaTiempo: View {
    let valor: String
    let etiqueta: String
    let mostrarSeparador: Bool
    
    var body: some View {
        ZStack(alignment: .trailing) {
            VStack(spacing: 6) {
                Text(valor)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                    .monospacedDigit()
                
                Text(etiqueta)
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 160/255, green: 149/255, blue: 168/255))
            }
            .frame(maxWidth: .infinity)
            
            if mostrarSeparador {
                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 1, height: 32)
            }
        }
    }
}