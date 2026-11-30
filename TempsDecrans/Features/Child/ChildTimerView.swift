import SwiftUI
import SwiftData

/// Minuteur de l'enfant : démarrer, arrêter, temps restant
struct ChildTimerView: View {
    @Environment(FamilyStore.self) private var store
    let child: ChildProfile
    var onEditProfile: () -> Void = {}

    @Query private var sessions: [ScreenSession]
    @Query private var adjustments: [TimeAdjustment]
    @Query private var overrides: [DayOverride]

    init(child: ChildProfile, onEditProfile: @escaping () -> Void = {}) {
        self.child = child
        self.onEditProfile = onEditProfile
        let childID = child.recordName
        let since = Calendar.current.startOfDay(for: .now).addingTimeInterval(-86_400)
        _sessions = Query(filter: #Predicate<ScreenSession> { $0.childID == childID && ($0.end == nil || $0.start > since) })
        _adjustments = Query(filter: #Predicate<TimeAdjustment> { $0.childID == childID })
        _overrides = Query(filter: #Predicate<DayOverride> { $0.childID == childID })
    }

    private var snapshot: FamilySnapshot {
        FamilySnapshot(overrides: overrides, adjustments: adjustments, sessions: sessions)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .softBackground(child.color.color)
        .periodicSync()
        .navigationTitle(child.name)
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let today = DayKey.today(now: now)
        let status = snapshot.status(for: child, on: today)
        let remaining = status.remaining(at: now)
        let isOverrun = remaining < 0
        let isWarning = status.isWarning(at: now, threshold: child.warningThreshold)
        let tint = TimerPalette.tint(for: child.color, isWarning: isWarning, isOverrun: isOverrun)
        let fraction = status.allowance > 0 ? max(0, remaining) / status.allowance : 0

        ScrollView {
            VStack(spacing: 24) {
                header(now: now)

                PieTimer(remainingFraction: fraction, tint: tint, isOverrun: isOverrun, isWarning: isWarning && status.isRunning)
                    .frame(maxWidth: 300, maxHeight: 300)
                    .aspectRatio(1, contentMode: .fit)
                    .padding(.horizontal, 24)

                VStack(spacing: 4) {
                    Label {
                        Text(isOverrun ? "Dépassement" : (isWarning ? "Bientôt terminé" : "Temps restant"))
                    } icon: {
                        if isOverrun || isWarning {
                            Image(systemName: isOverrun ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(isOverrun || isWarning ? tint : .secondary)
                    Text((isOverrun ? "+" : "") + TimeFormat.clock(remaining))
                        .font(.system(size: 60, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: !isOverrun))
                        .foregroundStyle(isOverrun || isWarning ? tint : .primary)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("sur \(TimeFormat.duration(status.allowance)) aujourd'hui")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)

                actionButton(isRunning: status.isRunning, tint: tint)

                summary(status: status, now: now)

                todaySessions(today: today, now: now)
            }
            .padding()
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: isOverrun) { _, overrun in
            if overrun { store.recordOverrunIfNeeded(child: child, now: now) }
        }
        .sensoryFeedback(trigger: isWarning) { _, warning in
            warning && status.isRunning ? .warning : nil
        }
        .sensoryFeedback(trigger: isOverrun) { _, overrun in
            overrun && status.isRunning ? .error : nil
        }
    }

    private func header(now: Date) -> some View {
        VStack(spacing: 8) {
            Button(action: onEditProfile) {
                AvatarView(emoji: child.emoji, color: child.color.color, photo: child.photoData, size: 80)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(child.color.color, in: .circle)
                            .overlay(Circle().strokeBorder(.background, lineWidth: 2))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Modifier mon profil")
            Text("Bonjour \(child.name) !")
                .font(.title2.bold())
            Text(now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private func actionButton(isRunning: Bool, tint: Color) -> some View {
        Button {
            withAnimation(.smooth) {
                if isRunning {
                    store.stop(child: child)
                } else {
                    store.start(child: child)
                }
            }
        } label: {
            Label(isRunning ? "Pause" : "Démarrer", systemImage: isRunning ? "pause.fill" : "play.fill")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: 280)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .tint(tint)
        .sensoryFeedback(.impact, trigger: isRunning)
    }

    private func summary(status: DayStatus, now: Date) -> some View {
        HStack(spacing: 12) {
            StatTile(title: "Accordé", value: TimeFormat.duration(status.allowance), systemImage: "gift", tint: child.color.color)
            StatTile(title: "Utilisé", value: TimeFormat.duration(status.used(at: now)), systemImage: "hourglass", tint: .primary)
        }
    }

    @ViewBuilder
    private func todaySessions(today: DayKey, now: Date) -> some View {
        let list = snapshot.sessions(for: child.recordName, on: today)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Aujourd'hui")
                    .font(.headline)
                ForEach(list) { session in
                    SessionRow(session: session, now: now)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SessionRow: View {
    let session: ScreenSession
    let now: Date

    var body: some View {
        HStack {
            Image(systemName: session.isRunning ? "play.circle.fill" : "checkmark.circle")
                .foregroundStyle(session.isRunning ? .green : .secondary)
            if let end = session.end {
                Text("\(session.start, format: .dateTime.hour().minute()) – \(end, format: .dateTime.hour().minute())")
            } else {
                Text("Depuis \(session.start, format: .dateTime.hour().minute())")
            }
            Spacer()
            Text(TimeFormat.duration((session.end ?? now).timeIntervalSince(session.start)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
    }
}
