import SwiftUI
import SwiftData

/// Vue d'ensemble de la journée pour chaque enfant
struct DashboardView: View {
    @Environment(SyncService.self) private var sync
    @Environment(AdminSession.self) private var session

    @Query(sort: [SortDescriptor(\ChildProfile.sortOrder), SortDescriptor(\ChildProfile.name)])
    private var children: [ChildProfile]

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
                        let day = DayKey.today(now: context.date)
                        // Les requêtes dépendent du jour : on les recrée à minuit.
                        // Sinon, sur un Mac resté ouvert, l'écran filtrait encore le jour de son ouverture
                        // et les ajustements d'aujourd'hui n'apparaissaient pas.
                        TodayCards(children: children, day: day, now: context.date)
                            .id(day.rawValue)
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
            .periodicSync()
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

/// Cartes des enfants pour un jour donné ; les requêtes sont construites pour ce jour
private struct TodayCards: View {
    let children: [ChildProfile]
    let now: Date

    @Query private var sessions: [ScreenSession]
    @Query private var adjustments: [TimeAdjustment]
    @Query private var overrides: [DayOverride]

    init(children: [ChildProfile], day: DayKey, now: Date) {
        self.children = children
        self.now = now
        let since = day.interval().start.addingTimeInterval(-86_400)
        let dayValue = day.rawValue
        _sessions = Query(filter: #Predicate<ScreenSession> { $0.end == nil || $0.start > since })
        _adjustments = Query(filter: #Predicate<TimeAdjustment> { $0.day == dayValue })
        _overrides = Query(filter: #Predicate<DayOverride> { $0.day == dayValue })
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 20)], spacing: 16) {
            ForEach(children) { child in
                NavigationLink(value: child) {
                    ChildStatusCard(
                        child: child,
                        snapshot: FamilySnapshot(overrides: overrides, adjustments: adjustments, sessions: sessions),
                        now: now
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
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
        let isWarning = status.isRunning && status.isWarning(at: now, threshold: child.warningThreshold)
        let tint = TimerPalette.tint(for: child.color, isWarning: isWarning, isOverrun: isOverrun)

        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                AvatarView(emoji: child.emoji, color: child.color.color, photo: child.photoData, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(child.name)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                    if let since = snapshot.runningSession(for: child.recordName)?.start {
                        Text("Minuteur lancé à \(since, format: .dateTime.hour().minute())")
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Minuteur en pause")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                RunningBadge(isRunning: status.isRunning, isOverrun: isOverrun)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(isOverrun ? "Dépassement" : (isWarning ? "Moins de \(Int(child.warningThreshold / 60)) min" : "Restant"))
                    .font(.subheadline)
                    .foregroundStyle(isOverrun || isWarning ? tint : .secondary)
                Text((isOverrun ? "+" : "") + TimeFormat.clock(remaining))
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isOverrun || isWarning ? tint : .primary)
                    .contentTransition(.numericText(countsDown: !isOverrun))
            }

            ProgressView(value: min(status.progress(at: now), 1))
                .tint(tint)
                .scaleEffect(y: 1.6)

            HStack {
                Text("Accordé \(TimeFormat.duration(status.allowance))")
                Spacer()
                Text("Utilisé \(TimeFormat.duration(status.used(at: now)))")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                ForEach([-30, -15, 15, 30, 60], id: \.self) { minutes in
                    quickButton(minutes, remaining: remaining)
                }
            }

            timerButton(isRunning: status.isRunning, hasUsage: status.used(at: now) > 0)
        }
        .padding(24)
        .background {
            // Fond teinté selon l'état : vert en cours, orange bientôt fini, rouge en dépassement, neutre en pause
            RoundedRectangle(cornerRadius: 26)
                .fill(.background.secondary)
                .overlay {
                    RoundedRectangle(cornerRadius: 26)
                        .fill(stateColor(isRunning: status.isRunning, isWarning: isWarning, isOverrun: isOverrun).gradient.opacity(0.22))
                }
                .animation(.smooth, value: status.isRunning)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(tint.opacity(status.isRunning ? 0.5 : 0), lineWidth: 2)
        }
        .contentShape(.rect(cornerRadius: 26))
    }

    private func stateColor(isRunning: Bool, isWarning: Bool, isOverrun: Bool) -> Color {
        guard isRunning else { return .clear }
        if isOverrun { return .red }
        if isWarning { return .orange }
        return .green
    }

    /// Pause ou reprise du minuteur à distance (l'appareil de l'enfant suit après la synchro)
    private func timerButton(isRunning: Bool, hasUsage: Bool) -> some View {
        Button {
            withAnimation(.smooth) {
                if isRunning {
                    store.stop(child: child)
                } else {
                    store.start(child: child)
                }
            }
        } label: {
            Label(
                isRunning ? "Mettre en pause" : (hasUsage ? "Reprendre le minuteur" : "Démarrer le minuteur"),
                systemImage: isRunning ? "pause.fill" : "play.fill"
            )
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .tint(isRunning ? .orange : child.color.color)
        .sensoryFeedback(.impact, trigger: isRunning)
    }

    /// Un retrait n'est possible que s'il reste au moins ce temps à retirer
    private func quickButton(_ minutes: Int, remaining: TimeInterval) -> some View {
        Button {
            store.addAdjustment(child: child, day: .today(), minutes: minutes, reason: "Ajustement rapide")
        } label: {
            Text(minutes == 60 ? "+1 h" : (minutes > 0 ? "+\(minutes)" : "−\(abs(minutes))"))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .disabled(minutes < 0 && remaining < TimeInterval(-minutes * 60))
        .opacity(minutes < 0 && remaining < TimeInterval(-minutes * 60) ? 0.4 : 1)
        .accessibilityLabel(Text(minutes == 60 ? "Ajouter une heure" : (minutes > 0 ? "Ajouter \(minutes) minutes" : "Retirer \(abs(minutes)) minutes")))
    }
}
