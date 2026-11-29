import SwiftUI
import SwiftData

/// Vue d'ensemble de la journée pour chaque enfant
struct DashboardView: View {
    @Environment(SyncService.self) private var sync
    @Environment(AdminSession.self) private var session

    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]
    @Query private var sessions: [ScreenSession]
    @Query private var adjustments: [TimeAdjustment]
    @Query private var overrides: [DayOverride]

    init() {
        let since = Calendar.current.startOfDay(for: .now).addingTimeInterval(-86_400)
        let today = DayKey.today().rawValue
        _sessions = Query(filter: #Predicate<ScreenSession> { $0.end == nil || $0.start > since })
        _adjustments = Query(filter: #Predicate<TimeAdjustment> { $0.day == today })
        _overrides = Query(filter: #Predicate<DayOverride> { $0.day == today })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if children.isEmpty {
                    ContentUnavailableView(
                        "Aucun enfant",
                        systemImage: "person.badge.plus",
                        description: Text("Ajoutez un enfant dans les réglages.")
                    )
                    .padding(.top, 80)
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16)], spacing: 16) {
                            ForEach(children) { child in
                                NavigationLink(value: child) {
                                    ChildStatusCard(
                                        child: child,
                                        snapshot: FamilySnapshot(overrides: overrides, adjustments: adjustments, sessions: sessions),
                                        now: context.date
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding()
                    }
                }

                SyncStatusLabel()
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom)
            }
            .navigationTitle("Aujourd'hui")
            .navigationDestination(for: ChildProfile.self) { child in
                DayDetailView(child: child, day: .today())
            }
            .refreshable {
                await sync.syncNow()
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation { session.signOut() }
                    } label: {
                        Label("Quitter le mode parent", systemImage: "lock")
                    }
                }
            }
        }
    }
}

struct ChildStatusCard: View {
    @Environment(FamilyStore.self) private var store

    let child: ChildProfile
    let snapshot: FamilySnapshot
    let now: Date

    var body: some View {
        let status = snapshot.status(for: child, on: .today(now: now))
        let remaining = status.remaining(at: now)
        let isOverrun = remaining < 0
        let isWarning = status.isRunning && status.isWarning(at: now)
        let tint = TimerPalette.tint(for: child.color, isWarning: isWarning, isOverrun: isOverrun)

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                AvatarView(emoji: child.emoji, color: child.color.color, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(child.name)
                        .font(.title3.weight(.semibold))
                    if let since = snapshot.runningSession(for: child.recordName)?.start {
                        Text("Minuteur lancé à \(since, format: .dateTime.hour().minute())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Minuteur arrêté")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                RunningBadge(isRunning: status.isRunning, isOverrun: isOverrun)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(isOverrun ? "Dépassement" : (isWarning ? "Moins de 5 minutes" : "Restant"))
                    .font(.subheadline)
                    .foregroundStyle(isOverrun || isWarning ? tint : .secondary)
                Text((isOverrun ? "+" : "") + TimeFormat.clock(remaining))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isOverrun || isWarning ? tint : .primary)
                    .contentTransition(.numericText(countsDown: !isOverrun))
            }

            ProgressView(value: min(status.progress(at: now), 1))
                .tint(tint)

            HStack {
                Text("Accordé \(TimeFormat.duration(status.allowance))")
                Spacer()
                Text("Utilisé \(TimeFormat.duration(status.used(at: now)))")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                quickButton(-15)
                quickButton(15)
                quickButton(30)
                quickButton(60)
                Spacer()
                if status.isRunning {
                    // Texte complet si la place le permet, sinon icône seule
                    ViewThatFits(in: .horizontal) {
                        stopButton.labelStyle(.titleAndIcon)
                        stopButton.labelStyle(.iconOnly)
                    }
                }
            }
            .controlSize(.small)
        }
        .padding(20)
        .background(.background.secondary, in: .rect(cornerRadius: 26))
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(tint.opacity(status.isRunning ? 0.5 : 0), lineWidth: 2)
        }
        .contentShape(.rect(cornerRadius: 26))
    }

    private var stopButton: some View {
        Button {
            store.stop(child: child)
        } label: {
            Label("Arrêter", systemImage: "stop.fill")
                .lineLimit(1)
        }
        .buttonStyle(.glassProminent)
        .tint(.orange)
        .accessibilityLabel("Arrêter le minuteur")
    }

    private func quickButton(_ minutes: Int) -> some View {
        Button {
            store.addAdjustment(child: child, day: .today(), minutes: minutes, reason: "Ajustement rapide")
        } label: {
            Text(minutes == 60 ? "+1 h" : (minutes > 0 ? "+\(minutes)" : "−\(abs(minutes))"))
                .monospacedDigit()
        }
        .buttonStyle(.glass)
        .accessibilityLabel(Text(minutes == 60 ? "Ajouter une heure" : (minutes > 0 ? "Ajouter \(minutes) minutes" : "Retirer \(abs(minutes)) minutes")))
    }
}
