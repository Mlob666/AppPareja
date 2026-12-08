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
        let groupID = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? "group.com.miapp.personal"
        let defaults = UserDefaults(suiteName: groupID)
        return defaults?.string(forKey: "mensaje") ?? "Sin datos"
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