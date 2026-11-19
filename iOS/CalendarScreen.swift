// The Mac's Tomato Calendar on the iPhone: a month shaded by tomato minutes, a tab per group with this week's
// ranking (tap a day for that day's). It only reads: the Macs count the minutes. "Me" = every Mac's tally in
// iCloud (main.swift pushToCloud, keys "focus-<device>"), groups = their members in Firestore (GroupRules.swift).
import FirebaseCore
import FirebaseFirestore
import SwiftUI

@MainActor final class CalendarData: ObservableObject {
    @Published var mine: [String: Double] = [:]
    @Published var groups: [TomatoGroup] = []
    @Published var error: String?

    func load(uid: String?) async {
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.synchronize()
        mine = macsTally(cloud.dictionaryRepresentation)
        guard let uid, FirebaseApp.app() != nil else { return groups = [] }
        let db = Firestore.firestore()
        do {
            var list: [TomatoGroup] = []
            for d in try await db.collection("groups").whereField("memberUIDs", arrayContains: uid).getDocuments().documents {
                let x = d.data()
                let members = try await d.reference.collection("members").getDocuments().documents.compactMap {
                    member(uid: $0.documentID, data: dates($0.data()))
                }
                list.append(TomatoGroup(id: d.documentID, name: x["name"] as? String ?? "Group",
                                        ownerUID: x["ownerUID"] as? String ?? "",
                                        memberUIDs: x["memberUIDs"] as? [String] ?? [],
                                        unlocked: x["unlocked"] as? Bool ?? false,
                                        members: members.map { var m = $0; if m.uid == uid { m.name = "You" }; return m }))
            }
            groups = list.sorted { $0.name < $1.name }
            error = nil
        } catch {
            self.error = "Couldn't load your groups. Pull down to try again."
        }
    }
}

// Every Mac's seconds per day, added up.
func macsTally(_ kv: [String: Any]) -> [String: Double] {
    var all: [String: Double] = [:]
    for (key, value) in kv where key.hasPrefix("focus-") {
        for (day, secs) in value as? [String: Double] ?? [:] { all[day, default: 0] += secs }
    }
    return all
}

// Firestore Timestamps → Dates, so GroupRules' `member` sees plain values.
private func dates(_ d: [String: Any]) -> [String: Any] {
    d.mapValues { v in
        if let t = v as? Timestamp { return t.dateValue() }
        if let sub = v as? [String: Any] { return dates(sub) }
        return v
    }
}

private func hm(_ m: Int) -> String { m < 60 ? "\(m)m" : m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }

struct CalendarScreen: View {
    @EnvironmentObject var model: TimerModel
    @StateObject private var data = CalendarData()
    @State private var month = Date()
    @State private var groupID: String?  // nil = Me
    @State private var picked: Date?     // a tapped day on a group tab
    @Environment(\.dismiss) private var dismiss
    private let cal = Calendar.current
    static let steps = [0, 1, 25, 60, 120, 240], labels = ["0", "1m", "25m", "1h", "2h", "4h+"]

    private var group: TomatoGroup? { data.groups.first { $0.id == groupID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !data.groups.isEmpty {
                        Picker("Calendar", selection: $groupID) {
                            Text("Me").tag(String?.none)
                            ForEach(data.groups, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .pickerStyle(.segmented)
                    }
                    monthView
                    legend
                    if let group { ranking(group) }
                    if group == nil && model.uid == nil {
                        Text("Sign in with Apple to see your groups and their rankings.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let e = data.error { Text(e).font(.footnote).foregroundStyle(.red) }
                }
                .padding()
            }
            .refreshable { await data.load(uid: model.uid) }
            .navigationTitle("Tomato Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .task { await data.load(uid: model.uid) }
        .onChange(of: groupID) { picked = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { _ in
            data.mine = macsTally(NSUbiquitousKeyValueStore.default.dictionaryRepresentation)
        }
    }

    private var days: [Date] {
        let first = cal.dateInterval(of: .month, for: month)!.start
        return cal.range(of: .day, in: .month, for: first)!.map { cal.date(byAdding: .day, value: $0 - 1, to: first)! }
    }

    private var monthView: some View {
        let days = days
        let minutes = group.map { groupDayMinutes($0, days: days) } ?? days.map { wholeMinutes(data.mine[dayKey($0)] ?? 0) }
        let offset = (cal.component(.weekday, from: days[0]) - cal.firstWeekday + 7) % 7
        let sum = hm(minutes.reduce(0, +))
        return VStack(spacing: 8) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous month")
                Spacer()
                VStack(spacing: 2) {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                    Text(group == nil ? "\(sum) of tomatoes this month" : "group total \(sum) this month")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { c in
                    Text(cal.veryShortWeekdaySymbols[(c + cal.firstWeekday - 1) % 7]).font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 46) }
                ForEach(days.indices, id: \.self) { i in square(days[i], i + 1, minutes[i]) }
            }
        }
    }

    private func square(_ day: Date, _ n: Int, _ m: Int) -> some View {
        let level = Self.steps.lastIndex { m >= $0 }!
        let isPicked = picked.map { cal.isDate($0, inSameDayAs: day) } ?? false
        return RoundedRectangle(cornerRadius: 6)
            .fill(shade(level))
            .frame(height: 46)
            .overlay(alignment: .topLeading) {
                Text("\(n)").font(.system(size: 10)).foregroundStyle(level >= 3 ? .white : .secondary).padding(4)
            }
            .overlay(alignment: .bottom) {
                if m > 0 { Text(hm(m)).font(.system(size: 10, weight: .semibold)).foregroundStyle(level >= 3 ? .white : .primary).padding(.bottom, 4) }
            }
            .overlay {
                if isPicked || cal.isDateInToday(day) {
                    RoundedRectangle(cornerRadius: 6).stroke(isPicked ? Color.accentColor : .primary, lineWidth: isPicked ? 3 : 2)
                }
            }
            .onTapGesture { if group != nil { picked = isPicked ? nil : day } }
            .accessibilityElement()
            .accessibilityLabel("\(day.formatted(.dateTime.month(.wide).day())), \(m > 0 ? hm(m) : "no tomatoes")")
    }

    private func shade(_ level: Int) -> Color { level == 0 ? Color(.quaternarySystemFill) : Color.red.opacity(Double(level) * 0.2) }

    private var legend: some View {
        VStack(spacing: 4) {
            Text("Tomato intensity (minutes per day)").font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Self.labels.indices, id: \.self) { i in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 3).fill(shade(i)).frame(width: 36, height: 12)
                        Text(Self.labels[i]).font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func ranking(_ g: TomatoGroup) -> some View {
        let rows = picked.map { dayRanking(g, day: $0) } ?? weeklyRanking(g, now: Date(), calendar: cal)
        return VStack(spacing: 8) {
            Text(picked?.formatted(.dateTime.weekday(.wide).month(.wide).day()) ?? "This week").font(.headline)
            ForEach(rows.indices, id: \.self) { i in
                HStack {
                    Text(i < 3 ? ["🥇", "🥈", "🥉"][i] : "\(i + 1).")
                    Text(rows[i].name)
                    Spacer()
                    Text(hm(rows[i].minutes)).fontWeight(.semibold).monospacedDigit()
                }
            }
            Text(picked == nil ? "Tap a day to see each person's time" : "Tap the day again for this week")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func shift(_ by: Int) {
        month = cal.date(byAdding: .month, value: by, to: month)!
        picked = nil
    }
}
