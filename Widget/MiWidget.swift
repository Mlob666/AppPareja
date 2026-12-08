import WidgetKit
import SwiftUI

struct SimpleEntry: TimelineEntry {
    let date: Date
    let texto: String
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> SimpleEntry {
        SimpleEntry(date: Date(), texto: "Cargando...")
    }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> ()) {
        completion(SimpleEntry(date: Date(), texto: leerDato()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> ()) {
        let entry = SimpleEntry(date: Date(), texto: leerDato())
        let timeline = Timeline(entries: [entry], policy: .atEnd)
        completion(timeline)
    }

    private func leerDato() -> String {
        // 1.- Intenta leer por el identificador directo
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.miapp.personal")?.appendingPathComponent("dato.txt"),
           let texto = try? String(contentsOf: url, encoding: .utf8), !texto.isEmpty {
            return texto
        }
        
        // 2. Lee la carpeta compartida real asignada por SideStore
        let libraryURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        if let groupContainers = libraryURL?.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Shared/AppGroup"),
           let folders = try? FileManager.default.contentsOfDirectory(at: groupContainers, includingPropertiesForKeys: nil) {
            for folder in folders {
                let fileURL = folder.appendingPathComponent("dato.txt")
                if let texto = try? String(contentsOf: fileURL, encoding: .utf8), !texto.isEmpty {
                    return texto
                }
            }
        }
        
        return "Sin datos"
    }
}

struct MiWidgetEntryView: View {
    var entry: Provider.Entry

    var body: some View {
        VStack(alignment: .leading) {
            Text("MI WIDGET")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Spacer()
            Text(entry.texto)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@main
struct MiWidget: Widget {
    let kind: String = "MiWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            MiWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Mi Widget Personal")
        .description("Muestra información directa desde mi app.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}