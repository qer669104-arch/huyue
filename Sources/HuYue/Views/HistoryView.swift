import SwiftUI

/// Browsing history （帖子 + 赛事）, grouped 今天 / 昨天 / 更早.
/// Swipe to delete one entry, toolbar trash clears all (with
/// confirmation). Recording can be turned off in 我的.
struct HistoryView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var history: HistoryStore
    @State private var selectedEntry: HistoryEntry?
    @State private var showClearConfirm = false
    @State private var clearTick = 0
    @State private var deleteTick = 0

    private var groups: [(title: String, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var earlier: [HistoryEntry] = []
        for entry in history.entries {
            if calendar.isDateInToday(entry.viewedAt) {
                today.append(entry)
            } else if calendar.isDateInYesterday(entry.viewedAt) {
                yesterday.append(entry)
            } else {
                earlier.append(entry)
            }
        }
        return [("今天", today), ("昨天", yesterday), ("更早", earlier)]
            .filter { !$0.entries.isEmpty }
    }

    var body: some View {
        Group {
            if history.entries.isEmpty {
                List {
                    ContentUnavailableView(
                        "暂无历史记录",
                        systemImage: "clock.arrow.circlepath",
                        description: Text(history.isEnabled
                            ? "看过的帖子和比赛会出现在这里"
                            : "记录浏览历史已关闭，可在「我的」里打开")
                    )
                    .cardStyle(padding: 8)
                    .fadeInOnAppear()
                    .cardRow(top: 24, bottom: 8)
                }
                .groupedList()
            } else {
                List {
                    ForEach(groups, id: \.title) { group in
                        Section {
                            ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                                CardLink(selection: $selectedEntry, value: entry) {
                                    HistoryRowView(entry: entry)
                                }
                                .staggeredEntrance(id: "history-\(entry.id)", index: index)
                                .cardRow(top: 4, bottom: 4)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        deleteTick += 1
                                        withAnimation(Motion.elegant) {
                                            history.remove(entry)
                                        }
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            CardSectionHeader(title: group.title,
                                              systemImage: "clock.fill",
                                              trailing: "\(group.entries.count) 条")
                                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 0, trailing: 20))
                        }
                    }
                }
                .groupedList()
            }
        }
        .navigationTitle("历史记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !history.entries.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("清空历史记录")
                }
            }
        }
        .confirmationDialog("清空全部历史记录？",
                            isPresented: $showClearConfirm,
                            titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                clearTick += 1
                withAnimation(Motion.elegant) { history.clearAll() }
            }
            Button("取消", role: .cancel) {}
        }
        .navigationDestination(item: $selectedEntry) { entry in
            switch entry.kind {
            case .thread:
                ThreadView(tid: Int(entry.itemId) ?? 0, title: entry.title)
            case .match:
                if let match = entry.match {
                    MatchDetailView(match: match)
                }
            }
        }
        .haptic(.impact(weight: .light), trigger: deleteTick)
        .haptic(.success, trigger: clearTick)
    }
}

private struct HistoryRowView: View {
    @EnvironmentObject private var theme: ThemeStore
    let entry: HistoryEntry

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        if Calendar.current.isDateInToday(entry.viewedAt)
            || Calendar.current.isDateInYesterday(entry.viewedAt) {
            formatter.dateFormat = "HH:mm"
        } else {
            formatter.dateFormat = "MM-dd HH:mm"
        }
        return formatter.string(from: entry.viewedAt)
    }

    var body: some View {
        HStack(spacing: 12) {
            IconTileView(
                systemImage: entry.kind == .thread
                    ? "bubble.left.and.bubble.right.fill"
                    : "sportscourt.fill",
                color: entry.kind == .thread ? theme.accent : Color.green
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    if !entry.subtitle.isEmpty {
                        Text(entry.subtitle)
                            .lineLimit(1)
                        Text("·")
                    }
                    Text(timeText)
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color(uiColor: .tertiaryLabel))
        }
        .cardStyle(padding: 12)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
