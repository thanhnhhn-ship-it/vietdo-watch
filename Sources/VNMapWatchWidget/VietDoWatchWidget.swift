import WidgetKit
import SwiftUI

/// Tiện ích Mặt đồng hồ (Complication) & Ngăn xếp Thông minh (Smart Stack) cho Apple Watch.
struct VietDoWidgetEntry: TimelineEntry {
    let date: Date
    let roadHint: String
    let speedLimit: Int
    let parkedLabel: String?
}

struct VietDoWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> VietDoWidgetEntry {
        VietDoWidgetEntry(date: Date(), roadHint: "ViệtĐồ 3D", speedLimit: 50, parkedLabel: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (VietDoWidgetEntry) -> Void) {
        completion(loadCurrentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<VietDoWidgetEntry>) -> Void) {
        let entry = loadCurrentEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadCurrentEntry() -> VietDoWidgetEntry {
        let defaults = UserDefaults.standard
        let parked = defaults.string(forKey: "vietdo_widget_parked_label")
        let road = defaults.string(forKey: "vietdo_widget_road_name") ?? "Bản đồ 3D VN"
        let limit = defaults.integer(forKey: "vietdo_widget_speed_limit")
        return VietDoWidgetEntry(
            date: Date(),
            roadHint: road,
            speedLimit: limit > 0 ? limit : 50,
            parkedLabel: parked
        )
    }
}

struct VietDoWatchWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: VietDoWidgetEntry

    private let vnCrimson = Color(red: 0.74, green: 0.11, blue: 0.11)
    private let vnGold = Color(red: 0.96, green: 0.77, blue: 0.19)

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(vnGold)
                    Text("3D")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                }
            }
            .widgetURL(URL(string: "vietdo://open"))

        case .accessoryCorner:
            Image(systemName: "location.north.circle.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(vnGold)
                .widgetLabel {
                    Text("ViệtĐồ 3D")
                }
                .widgetURL(URL(string: "vietdo://open"))

        case .accessoryRectangular:
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(Color.white).frame(width: 28, height: 28)
                    Circle().stroke(vnCrimson, lineWidth: 3).frame(width: 28, height: 28)
                    Text("\(entry.speedLimit)")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundColor(.black)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("ViệtĐồ 3D v8.0 • QCVN 41")
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundColor(vnGold)
                        .lineLimit(1)
                    Text(entry.parkedLabel ?? entry.roadHint)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text("Moto HUD • Backtrack • La bàn")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            .widgetURL(URL(string: "vietdo://open"))

        default:
            Text("ViệtĐồ 3D")
                .font(.caption.bold())
                .widgetURL(URL(string: "vietdo://open"))
        }
    }
}

@main
struct VietDoWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        VietDoWatchWidget()
    }
}

struct VietDoWatchWidget: Widget {
    let kind: String = "VietDoWatchWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: VietDoWidgetProvider()) { entry in
            VietDoWatchWidgetEntryView(entry: entry)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("ViệtĐồ 3D")
        .description("Mở nhanh bản đồ 3D, giới hạn tốc độ P.127 và vị trí đỗ xe trên Apple Watch.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular])
    }
}
