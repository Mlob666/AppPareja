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
            // Fondo principal (#0d0a12)
            Color(red: 13/255, green: 10/255, blue: 18/255)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 16) {
                    // 1. Carrusel "JUNTOS POR"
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
                    
                    // Puntos indicadores (Dots)
                    HStack(spacing: 8) {
                        Circle()
                            .fill(paginaActual == 0 ? Color.white : Color.white.opacity(0.2))
                            .frame(width: 6, height: 6)
                        Circle()
                            .fill(paginaActual == 1 ? Color.white : Color.white.opacity(0.2))
                            .frame(width: 6, height: 6)
                    }
                    .animation(.easeInOut(duration: 0.25), value: paginaActual)
                    
                    // 2. Tarjeta "Nuestras horas 🕛"
                    TarjetaNuestrasHoras(ahora: ahora)
                        .padding(.top, 4)
                    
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

// MARK: - TARJETA 2: Nuestras horas 🕛 (Chile / Valencia)
struct TarjetaNuestrasHoras: View {
    let ahora: Date
    
    private static let tzChile = TimeZone(identifier: "America/Santiago") ?? .current
    private static let tzValencia = TimeZone(identifier: "Europe/Madrid") ?? .current
    
    private static let formatterChile: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        df.timeZone = tzChile
        return df
    }()
    
    private static let formatterValencia: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        df.timeZone = tzValencia
        return df
    }()
    
    private var textoDiferencia: String {
        let secChile = Self.tzChile.secondsFromGMT(for: ahora)
        let secValencia = Self.tzValencia.secondsFromGMT(for: ahora)
        let deltaMinutos = abs(secValencia - secChile) / 60
        let horas = deltaMinutos / 60
        let minutos = deltaMinutos % 60
        
        let textoHoras = "\(horas) \(horas == 1 ? "hora" : "horas")"
        if minutos > 0 {
            return "\(textoHoras) y \(minutos) min\nde diferencia"
        }
        return "\(textoHoras)\nde diferencia"
    }
    
    var body: some View {
        VStack(spacing: 18) {
            Text("Nuestras horas 🕛")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
            
            HStack(spacing: 6) {
                // Extremo izquierdo: Chile
                CajaZonaHoraria(
                    banderaLugar: "🇨🇱 Chile",
                    hora: Self.formatterChile.string(from: ahora)
                )
                
                // Puente central con líneas discontinuas y prioridad para el texto
                HStack(spacing: 4) {
                    LineaDiscontinua()
                        .frame(minWidth: 6)
                    
                    Text(textoDiferencia)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: true, vertical: true)
                        .layoutPriority(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .background(Color(red: 30/255, green: 19/255, blue: 38/255))
                        .cornerRadius(13)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13)
                                .stroke(Color.white.opacity(0.15), lineWidth: 1)
                        )
                    
                    LineaDiscontinua()
                        .frame(minWidth: 6)
                }
                
                // Extremo derecho: Valencia
                CajaZonaHoraria(
                    banderaLugar: "🇪🇸 Valencia",
                    hora: Self.formatterValencia.string(from: ahora)
                )
            }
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

struct CajaZonaHoraria: View {
    let banderaLugar: String
    let hora: String
    
    var body: some View {
        VStack(spacing: 8) {
            Text(banderaLugar)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            
            Text(hora)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(width: 96)
        .padding(.vertical, 16)
        .padding(.horizontal, 4)
        .background(Color(red: 30/255, green: 19/255, blue: 38/255))
        .cornerRadius(18)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.13), lineWidth: 1)
        )
    }
}

struct LineaDiscontinua: View {
    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
            }
            .stroke(
                Color.white.opacity(0.25),
                style: StrokeStyle(lineWidth: 2, dash: [4, 4])
            )
        }
        .frame(height: 2)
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