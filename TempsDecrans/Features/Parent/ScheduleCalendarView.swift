import SwiftUI
import SwiftData

/// Calendrier mensuel : temps accordé et utilisé pour chaque journée
struct ScheduleCalendarView: View {
    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]
    @Query private var sessions: [ScreenSession]
    @Query private var adjustments: [TimeAdjustment]
    @Query private var overrides: [DayOverride]

    @State private var selectedChildID = ""
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var selectedDay: DayKey?
    @State private var editingTemplate = false

    private let calendar = Calendar.current

    private var child: ChildProfile? {
        children.first { $0.recordName == selectedChildID } ?? children.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if let child {
                    ScrollView {
                        VStack(spacing: 16) {
                            ChildSelector(children: children, selectedID: $selectedChildID)
                            monthHeader
                            weekdayHeader
                            grid(for: child)
                            legend
                        }
                        .padding()
                        .frame(maxWidth: 820)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ContentUnavailableView("Aucun enfant", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .navigationTitle("Calendrier")
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        goToToday()
                    } label: {
                        Label("Aujourd'hui", systemImage: "calendar.badge.clock")
                            .labelStyle(.titleOnly)
                    }
                    .disabled(child == nil || isShowingCurrentMonth)
                    .accessibilityHint("Revenir au mois en cours")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editingTemplate = true
                    } label: {
                        Label("Modèle hebdomadaire", systemImage: "calendar.day.timeline.left")
                    }
                    .disabled(child == nil)
                }
            }
            .sheet(item: $selectedDay) { day in
                if let child {
                    NavigationStack {
                        DayDetailView(child: child, day: day)
                    }
#if os(macOS)
                    .frame(minWidth: 480, minHeight: 600)
#endif
                }
            }
            .sheet(isPresented: $editingTemplate) {
                if let child {
                    WeeklyTemplateEditor(child: child)
                }
            }
        }
    }

    private var monthHeader: some View {
        HStack {
            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Mois précédent")
            Spacer()
            Text(month, format: .dateTime.month(.wide).year())
                .font(.title2.weight(.semibold))
                .contentTransition(.numericText())
            Spacer()
            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel("Mois suivant")
        }
        .buttonStyle(.glass)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 6) {
            ForEach(Weekday.shortNames, id: \.self) { name in
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func grid(for child: ChildProfile) -> some View {
        let snapshot = FamilySnapshot(overrides: overrides, adjustments: adjustments, sessions: sessions)
        let monthInterval = calendar.dateInterval(of: .month, for: month) ?? DateInterval(start: month, duration: 86_400 * 30)
        let days = DayKey.days(in: monthInterval, calendar: calendar)
        let leading = days.first?.weekdayIndex(calendar: calendar) ?? 0
        let today = DayKey.today()
        let now = Date.now

        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(0..<leading, id: \.self) { _ in
                Color.clear.frame(height: 1)
            }
            ForEach(days) { day in
                Button {
                    selectedDay = day
                } label: {
                    DayCell(
                        day: day,
                        status: snapshot.status(for: child, on: day),
                        hasOverride: snapshot.override(for: child.recordName, on: day) != nil,
                        hasAdjustment: !snapshot.adjustments(for: child.recordName, on: day).isEmpty,
                        isToday: day == today,
                        isFuture: day > today,
                        tint: child.color.color,
                        now: now
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            Label("Exception", systemImage: "star.fill").foregroundStyle(.orange)
            Label("Ajustement", systemImage: "plusminus.circle.fill").foregroundStyle(.blue)
            Label("Dépassement", systemImage: "exclamationmark.circle.fill").foregroundStyle(.red)
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
        .padding(.top, 4)
    }

    private var isShowingCurrentMonth: Bool {
        calendar.isDate(month, equalTo: .now, toGranularity: .month)
    }

    private func goToToday() {
        withAnimation(.smooth) {
            month = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        }
    }

    private func shiftMonth(_ value: Int) {
        withAnimation(.smooth) {
            month = calendar.date(byAdding: .month, value: value, to: month) ?? month
        }
    }
}

struct DayCell: View {
    let day: DayKey
    let status: DayStatus
    let hasOverride: Bool
    let hasAdjustment: Bool
    let isToday: Bool
    let isFuture: Bool
    let tint: Color
    let now: Date

    var body: some View {
        let used = status.used(at: now)
        let overrun = !isFuture && used > status.allowance + 59

        VStack(spacing: 4) {
            Text(day.startDate(), format: .dateTime.day())
                .font(.callout.weight(isToday ? .bold : .regular))
                .lineLimit(1)
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topTrailing) {
                    Group {
                        if overrun {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                        } else if hasOverride {
                            Image(systemName: "star.fill").foregroundStyle(.orange)
                        } else if hasAdjustment {
                            Image(systemName: "plusminus.circle.fill").foregroundStyle(.blue)
                        }
                    }
                    .font(.system(size: 9))
                }

            Spacer(minLength: 0)

            Text(TimeFormat.duration(status.allowance))
                .font(.caption2.weight(.medium))
                .foregroundStyle(hasOverride ? .orange : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            if !isFuture {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(overrun ? Color.red : tint)
                                .frame(width: proxy.size.width * min(status.progress(at: now), 1))
                        }
                    }
            }
        }
        .padding(6)
        .frame(minHeight: 64)
        .background(isToday ? tint.opacity(0.15) : Color.secondary.opacity(0.06), in: .rect(cornerRadius: 12))
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: 12).strokeBorder(tint, lineWidth: 1.5)
            }
        }
        .contentShape(.rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(day.startDate(), format: .dateTime.weekday(.wide).day().month(.wide)), accordé \(TimeFormat.duration(status.allowance)), utilisé \(TimeFormat.duration(used))"))
    }
}
