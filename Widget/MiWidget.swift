import WidgetKit
import SwiftUI

struct JuntosEntry: TimelineEntry {
    let date: Date
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> JuntosEntry {
        JuntosEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (JuntosEntry) -> ()) {
        completion(JuntosEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<JuntosEntry>) -> ()) {
        let ahora = Date()
        let entry = JuntosEntry(date: ahora)
        // Programa la próxima actualización automática justo a la medianoche siguiente
        let manana = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: ahora) ?? ahora)
        let timeline = Timeline(entries: [entry], policy: .after(manana))
        completion(timeline)
    }
}

struct MiWidgetEntryView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) var family
    
    private var fechaInicio: Date {
        var components = DateComponents()
        components.year = 2023
        components.month = 3
        components.day = 8
        return Calendar.current.date(from: components) ?? Date()
    }
    
    private var diasTotales: Int {
        max(0, Int(entry.date.timeIntervalSince(fechaInicio)) / 86400)
    }
    
    private var desgloseAnosMeses: DateComponents {
        Calendar.current.dateComponents([.year, .month, .day], from: fechaInicio, to: entry.date)
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("JUNTOS POR")
                .font(.system(size: 11, weight: .bold))
                .tracking(1.5)
                .foregroundColor(Color(red: 255/255, green: 158/255, blue: 187/255))
            
            if family == .systemSmall {
                // Widget cuadrado pequeño: Días totales
                VStack(spacing: 2) {
                    Text("\(diasTotales)")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(.white)
                    Text("días 🧡")
                        .font(.system(size: 12))
                        .foregroundColor(Color(red: 160/255, green: 149/255, blue: 168/255))
                }
            } else {
                // Widget rectangular mediano: Años, Meses, Días y Total
                let c = desgloseAnosMeses
                HStack(spacing: 0) {
                    columnaWidget(valor: "\(c.year ?? 0)", etiqueta: "años", separador: true)
                    columnaWidget(valor: "\(c.month ?? 0)", etiqueta: "meses", separador: true)
                    columnaWidget(valor: "\(c.day ?? 0)", etiqueta: "días", separador: true)
                    columnaWidget(valor: "\(diasTotales)", etiqueta: "total días", separador: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [
                    Color(red: 42/255, green: 22/255, blue: 54/255),
                    Color(red: 26/255, green: 16/255, blue: 36/255)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
    
    private func columnaWidget(valor: String, etiqueta: String, separador: Bool) -> some View {
        ZStack(alignment: .trailing) {
            VStack(spacing: 4) {
                Text(valor)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                Text(etiqueta)
                    .font(.system(size: 10))
                    .foregroundColor(Color(red: 160/255, green: 149/255, blue: 168/255))
            }
            .frame(maxWidth: .infinity)
            
            if separador {
                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 1, height: 28)
            }
        }
    }
}

@main
struct MiWidget: Widget {
    let kind: String = "MiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            MiWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Juntos Por 🧡")
        .description("Contador de tiempo juntos en tu pantalla de inicio.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}