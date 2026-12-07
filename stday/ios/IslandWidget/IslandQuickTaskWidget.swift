import SwiftUI
import WidgetKit

struct IslandProvider: TimelineProvider {
    func placeholder(in context: Context) -> IslandEntry {
        IslandEntry(date: Date(), payload: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (IslandEntry) -> Void) {
        completion(IslandEntry(date: Date(), payload: IslandWidgetDataStore.loadPayload()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<IslandEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let nextMidnight = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 2),
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(3600)
        let currentPayload = IslandWidgetDataStore.loadPayload()
        // 预置 0 点空态 entry：即使系统稍晚唤醒，跨日后也会立刻切到「今日未记录」。
        let midnightPayload = currentPayload.forCurrentCalendarDay(nextMidnight)
        let entries = [
            IslandEntry(date: now, payload: currentPayload),
            IslandEntry(date: nextMidnight, payload: midnightPayload),
        ]
        completion(Timeline(entries: entries, policy: .after(nextMidnight.addingTimeInterval(60))))
    }
}

struct IslandQuickTaskWidgetEntryView: View {
    let entry: IslandEntry

    private var payload: IslandWidgetPayload { entry.payload }
    private var hasIsland: Bool { !payload.currentIslandId.isEmpty }

    var body: some View {
        ZStack {
            IslandWidgetBackground()

            if hasIsland {
                content
                    .widgetURL(IslandWidgetDataStore.islandURL(islandId: payload.currentIslandId))
            } else {
                emptyState
            }
        }
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 8) {
            scene
            VStack(alignment: .leading, spacing: 6) {
                headerRow
                Text(payload.recordedLabel)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.23, green: 0.50, blue: 0.64))
                Text(payload.safeReviewTitle)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.10, green: 0.28, blue: 0.45))
                    .lineLimit(2)
                Spacer(minLength: 0)
                bottomRow
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    /// 左侧：角色站在小岛上。已记录是开心，未记录是平静。
    private var scene: some View {
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.55, green: 0.82, blue: 0.48),
                            Color(red: 0.28, green: 0.62, blue: 0.46)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 108, height: 28)
                .shadow(color: Color(red: 0.15, green: 0.40, blue: 0.28).opacity(0.18), radius: 4, y: 3)

            if payload.showBuildingThumb, let path = payload.buildingThumbPath {
                WidgetIslandBuildingThumb(path: path)
                    .frame(width: 46, height: 46)
                    .offset(x: 28, y: -18)
            }

            WidgetIslandBuildingThumb(path: payload.companionThumbPath)
                .frame(width: 78, height: 108)
                .offset(x: payload.showBuildingThumb ? -16 : 0, y: -10)
        }
        .frame(width: 132, height: 132)
    }

    private var headerRow: some View {
        Link(destination: IslandWidgetDataStore.islandURL(islandId: payload.currentIslandId)) {
            HStack(spacing: 4) {
                Text(payload.isMainIsland ? "主岛" : payload.islandName)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.10, green: 0.28, blue: 0.45))
                    .lineLimit(1)
                WidgetIslandLevelBadge(label: payload.levelLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func islandSwitchButton(title: String, direction: String) -> some View {
        Group {
            if #available(iOS 17.0, *) {
                Button(intent: CycleIslandWidgetIntent(direction: direction)) {
                    islandSwitchButtonLabel(title: title)
                }
                .buttonStyle(.plain)
            } else {
                Link(destination: IslandWidgetDataStore.cycleURL(direction: direction)) {
                    islandSwitchButtonLabel(title: title)
                }
            }
        }
    }

    private func islandSwitchButtonLabel(title: String) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(red: 0.22, green: 0.48, blue: 0.68))
            .frame(width: 28, height: 28)
            .background(
                Circle()
                    .fill(Color.white.opacity(0.56))
            )
            .contentShape(Rectangle())
    }

    private var bottomRow: some View {
        HStack(spacing: 6) {
            if payload.canGoPrev {
                islandSwitchButton(title: "‹", direction: "prev")
            }
            if payload.canGoNext {
                islandSwitchButton(title: "›", direction: "next")
            }

            Spacer(minLength: 0)

            Link(destination: IslandWidgetDataStore.quickRecordURL(islandId: payload.currentIslandId)) {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                    Text("记录")
                        .font(.system(size: 11, weight: .heavy))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.25, green: 0.72, blue: 0.68),
                                    Color(red: 0.12, green: 0.53, blue: 0.61)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
            }
        }
    }

    private var quickRecordButton: some View {
        Link(destination: IslandWidgetDataStore.quickRecordURL(islandId: payload.currentIslandId)) {
            HStack(spacing: 4) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 10))
                Text("记录今日日常")
                    .font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.55))
            )
            .foregroundStyle(Color(red: 0.10, green: 0.35, blue: 0.59))
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("屿之迹今日回顾")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(red: 0.10, green: 0.28, blue: 0.45))
                Spacer()
            }
            Text("打开 App 选择岛屿，写下今天的一件小事。")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(red: 0.28, green: 0.42, blue: 0.52))
                .lineLimit(3)
            Spacer(minLength: 0)
            quickRecordButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

struct IslandQuickTaskWidget: Widget {
    let kind: String = "IslandQuickTaskWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: IslandProvider()) { entry in
            IslandQuickTaskWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) {
                    IslandWidgetBackground()
                }
        }
        .configurationDisplayName("屿之迹日常回顾")
        .description("用角色和小岛展示今天有没有记录，并提供快速记录入口。")
        .supportedFamilies([.systemMedium])
    }
}
