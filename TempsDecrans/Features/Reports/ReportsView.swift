import SwiftUI
import SwiftData
import Charts

/// Rapports hebdomadaires et mensuels
struct ReportsView: View {
    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]
    @Query private var sessions: [ScreenSession]
    @Query private var adjustments: [TimeAdjustment]
    @Query private var overrides: [DayOverride]

    @State private var selectedChildID = ""
    @State private var period = Period.week
    @State private var anchor = Date.now

    enum Period: String, CaseIterable, Identifiable {
        case week, month
        var id: Self { self }
        var title: String { self == .week ? "Semaine" : "Mois" }
    }

    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2 // lundi
        return calendar
    }

    private var child: ChildProfile? {
        children.first { $0.recordName == selectedChildID } ?? children.first
    }

    private var interval: DateInterval {
        calendar.dateInterval(of: period == .week ? .weekOfYear : .month, for: anchor)
            ?? DateInterval(start: anchor, duration: 7 * 86_400)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let child {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            HStack {
                                ChildSelector(children: children, selectedID: $selectedChildID)
                                Picker("Période", selection: $period) {
                                    ForEach(Period.allCases) { Text($0.title).tag($0) }
                                }
                                .pickerStyle(.segmented)
                                .frame(maxWidth: 240)
                            }
                            periodHeader
                            ReportContent(child: child, rows: rows(for: child), period: period)
                        }
                        .padding()
                        .frame(maxWidth: 900)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ContentUnavailableView("Aucun enfant", systemImage: "chart.bar")
                }
            }
            .navigationTitle("Rapports")
        }
    }

    private var periodHeader: some View {
        HStack {
            Button {
                shift(-1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Période précédente")
            Spacer()
            Group {
                if period == .week {
                    Text("Semaine du \(interval.start, format: .dateTime.day().month(.wide))")
                } else {
                    Text(interval.start, format: .dateTime.month(.wide).year())
                }
            }
            .font(.title3.weight(.semibold))
            Spacer()
            Button {
                shift(1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel("Période suivante")
            .disabled(interval.end > .now)
        }
        .buttonStyle(.glass)
    }

    private func shift(_ value: Int) {
        withAnimation(.smooth) {
            anchor = calendar.date(byAdding: period == .week ? .weekOfYear : .month, value: value, to: anchor) ?? anchor
        }
    }

    private func rows(for child: ChildProfile) -> [ReportRow] {
        let snapshot = FamilySnapshot(overrides: overrides, adjustments: adjustments, sessions: sessions)
        let today = DayKey.today()
        let now = Date.now
        return DayKey.days(in: interval, calendar: calendar)
            .filter { $0 <= today }
            .map { day in
                let status = snapshot.status(for: child, on: day)
                return ReportRow(
                    day: day,
                    date: day.startDate(),
                    allowedMinutes: Int(status.allowance / 60),
                    usedMinutes: Int(status.used(at: now) / 60)
                )
            }
    }
}

struct ReportRow: Identifiable {
    let day: DayKey
    let date: Date
    let allowedMinutes: Int
    let usedMinutes: Int

    var id: DayKey { day }
    var isOverrun: Bool { usedMinutes > allowedMinutes }
}

struct ReportContent: View {
    let child: ChildProfile
    let rows: [ReportRow]
    let period: ReportsView.Period

    private var totalUsed: Int { rows.map(\.usedMinutes).reduce(0, +) }
    private var totalAllowed: Int { rows.map(\.allowedMinutes).reduce(0, +) }
    private var overrunDays: Int { rows.filter(\.isOverrun).count }
    private var average: Int { rows.isEmpty ? 0 : totalUsed / rows.count }
    private var respectRate: Int {
        rows.isEmpty ? 100 : Int((Double(rows.count - overrunDays) / Double(rows.count) * 100).rounded())
    }

    var body: some View {
        if rows.isEmpty {
            ContentUnavailableView("Pas encore de données", systemImage: "chart.bar", description: Text("Cette période n'a pas commencé."))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                StatTile(title: "Total utilisé", value: TimeFormat.minutes(totalUsed), systemImage: "hourglass", tint: child.color.color)
                StatTile(title: "Moyenne par jour", value: TimeFormat.minutes(average), systemImage: "divide", tint: .primary)
                StatTile(title: "Jours en dépassement", value: "\(overrunDays)", systemImage: "exclamationmark.circle", tint: overrunDays > 0 ? .red : .green)
                StatTile(title: "Limites respectées", value: "\(respectRate) %", systemImage: "checkmark.seal", tint: respectRate >= 80 ? .green : .orange)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Utilisé et accordé")
                    .font(.headline)
                Text("\(TimeFormat.minutes(totalUsed)) utilisés sur \(TimeFormat.minutes(totalAllowed)) accordés")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Chart(rows) { row in
                    BarMark(
                        x: .value("Jour", row.date, unit: .day),
                        y: .value("Utilisé", Double(row.usedMinutes) / 60)
                    )
                    .foregroundStyle(row.isOverrun ? Color.red.gradient : child.color.color.gradient)
                    .cornerRadius(4)

                    LineMark(
                        x: .value("Jour", row.date, unit: .day),
                        y: .value("Accordé", Double(row.allowedMinutes) / 60)
                    )
                    .interpolationMethod(.stepCenter)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let hours = value.as(Double.self) { Text("\(hours, format: .number.precision(.fractionLength(0...1))) h") }
                        }
                    }
                }
                .chartXAxis {
                    if period == .week {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                        }
                    } else {
                        AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                }
                .frame(height: 240)
            }
            .padding()
            .background(.background.secondary, in: .rect(cornerRadius: 22))

            VStack(alignment: .leading, spacing: 8) {
                Text("Historique")
                    .font(.headline)
                ForEach(rows.reversed()) { row in
                    HStack {
                        Text(row.date, format: .dateTime.weekday(.wide).day().month())
                        Spacer()
                        Text("\(TimeFormat.minutes(row.usedMinutes)) / \(TimeFormat.minutes(row.allowedMinutes))")
                            .monospacedDigit()
                            .foregroundStyle(row.isOverrun ? .red : .secondary)
                        Image(systemName: row.isOverrun ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(row.isOverrun ? .red : .green)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 6)
                    Divider()
                }
            }
            .padding()
            .background(.background.secondary, in: .rect(cornerRadius: 22))
        }
    }
}
