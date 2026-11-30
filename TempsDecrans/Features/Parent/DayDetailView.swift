import SwiftUI
import SwiftData

/// Ajustement ajouté dans le brouillon, pas encore enregistré
struct DraftAdjustment: Identifiable, Equatable {
    let id = UUID()
    let minutes: Int
    let reason: String
}

/// Modifications d'une journée en cours d'édition, appliquées seulement à l'enregistrement
struct DayDraft: Equatable {
    var overrideEnabled: Bool
    var overrideMinutes: Int
    var note: String
    var newAdjustments: [DraftAdjustment] = []
    var removedAdjustmentIDs: Set<String> = []
    var removedSessionIDs: Set<String> = []
    var stopDate: Date?
}

/// Ligne affichée dans la liste des ajustements (enregistré ou ajouté dans le brouillon)
private struct AdjustmentItem: Identifiable {
    let id: String
    let minutes: Int
    let reason: String
    let authorName: String
    let isNew: Bool
}

/// Détail et édition d'une journée : exception, ajustements, sessions.
/// Les modifications sont faites dans un brouillon : « Annuler » les abandonne, « Enregistrer » les applique.
struct DayDetailView: View {
    @Environment(FamilyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let child: ChildProfile
    let day: DayKey

    /// Sessions candidates ; le filtre sur la fin se fait en mémoire (voir `daySessions`)
    @Query private var candidateSessions: [ScreenSession]
    private let dayStart: Date
    @Query private var adjustments: [TimeAdjustment]
    @Query private var overrides: [DayOverride]

    @State private var draft: DayDraft?
    @State private var original: DayDraft?
    @State private var showCustomAdjustment = false

    init(child: ChildProfile, day: DayKey) {
        self.child = child
        self.day = day
        let childID = child.recordName
        let dayValue = day.rawValue
        let interval = day.interval()
        let start = interval.start
        let end = interval.end
        dayStart = start
        // Pas de `$0.end!` dans le prédicat : SwiftData le traduit mal sur certains appareils
        _candidateSessions = Query(
            filter: #Predicate<ScreenSession> { $0.childID == childID && $0.start < end },
            sort: \ScreenSession.start
        )
        _adjustments = Query(filter: #Predicate<TimeAdjustment> { $0.childID == childID && $0.day == dayValue }, sort: \TimeAdjustment.createdAt)
        _overrides = Query(filter: #Predicate<DayOverride> { $0.childID == childID && $0.day == dayValue })
    }

    /// Sessions de la journée : en cours, ou terminées après son début
    private var sessions: [ScreenSession] {
        candidateSessions.filter { session in
            session.end.map { $0 > dayStart } ?? true
        }
    }

    private var isToday: Bool { day == .today() }

    private var templateMinutes: Int {
        let weekday = day.weekdayIndex()
        return child.weeklyMinutes.indices.contains(weekday) ? child.weeklyMinutes[weekday] : 0
    }

    private var hasChanges: Bool { draft != original }

    private func makeDraft() -> DayDraft {
        let existing = overrides.first
        return DayDraft(
            overrideEnabled: existing != nil,
            overrideMinutes: existing?.minutes ?? templateMinutes,
            note: existing?.note ?? ""
        )
    }

    private var currentDraft: DayDraft { draft ?? makeDraft() }

    private func update(_ change: (inout DayDraft) -> Void) {
        var value = currentDraft
        change(&value)
        withAnimation(.smooth) { draft = value }
    }

    // MARK: Données vues à travers le brouillon

    private var adjustmentItems: [AdjustmentItem] {
        let draft = currentDraft
        let saved = adjustments
            .filter { !draft.removedAdjustmentIDs.contains($0.recordName) }
            .map { AdjustmentItem(id: $0.recordName, minutes: $0.minutes, reason: $0.reason, authorName: $0.authorName, isNew: false) }
        let added = draft.newAdjustments.map {
            AdjustmentItem(id: $0.id.uuidString, minutes: $0.minutes, reason: $0.reason, authorName: store.currentParent?.name ?? "", isNew: true)
        }
        return saved + added
    }

    private var visibleSessions: [ScreenSession] {
        sessions.filter { !currentDraft.removedSessionIDs.contains($0.recordName) }
    }

    private func status() -> DayStatus {
        let draft = currentDraft
        return AllowanceCalculator.status(
            day: day,
            weekly: child.weeklyMinutes,
            overrideMinutes: draft.overrideEnabled ? draft.overrideMinutes : nil,
            adjustments: adjustmentItems.map(\.minutes),
            sessions: visibleSessions.map { SessionInterval(start: $0.start, end: $0.end ?? draft.stopDate) }
        )
    }

    // MARK: Vue

    var body: some View {
        Form {
            TimelineView(.periodic(from: .now, by: isToday ? 1 : 3600)) { context in
                summarySection(now: context.date)
            }
            baseSection
            adjustmentsSection
            sessionsSection
            resetSection
        }
        .formStyle(.grouped)
        .navigationTitle(Text(day.startDate(), format: .dateTime.weekday(.wide).day().month(.wide)))
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .navigationBarBackButtonHidden()
        .interactiveDismissDisabled(hasChanges)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer", action: save)
                    .disabled(!hasChanges)
            }
        }
        .onAppear {
            guard draft == nil else { return }
            let initial = makeDraft()
            draft = initial
            original = initial
        }
        .sheet(isPresented: $showCustomAdjustment) {
            CustomAdjustmentSheet { minutes, reason in
                update { $0.newAdjustments.append(DraftAdjustment(minutes: minutes, reason: reason)) }
            }
        }
    }

    // MARK: Sections

    private func summarySection(now: Date) -> some View {
        let status = status()
        let remaining = status.remaining(at: now)
        return Section {
            HStack(spacing: 16) {
                AvatarView(emoji: child.emoji, color: child.color.color, photo: child.photoData, size: 52)
                VStack(alignment: .leading) {
                    Text(child.name).font(.headline)
                    RunningBadge(isRunning: status.isRunning, isOverrun: remaining < 0)
                }
                Spacer()
                TimerRing(progress: status.progress(at: now), tint: remaining < 0 ? .red : child.color.color, lineWidth: 8)
                    .frame(width: 52, height: 52)
            }
            LabeledContent("Accordé", value: TimeFormat.duration(status.allowance))
            LabeledContent("Utilisé", value: TimeFormat.duration(status.used(at: now)))
            LabeledContent(remaining < 0 ? "Dépassement" : "Restant") {
                Text(TimeFormat.clock(remaining))
                    .monospacedDigit()
                    .foregroundStyle(remaining < 0 ? .red : .primary)
            }
        } footer: {
            if hasChanges {
                Label("Modifications non enregistrées", systemImage: "pencil.circle")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var baseSection: some View {
        let draft = currentDraft
        let weekday = day.weekdayIndex()

        return Section {
            Toggle("Exception pour cette journée", isOn: Binding(
                get: { draft.overrideEnabled },
                set: { enabled in
                    update {
                        $0.overrideEnabled = enabled
                        if enabled && overrides.isEmpty { $0.overrideMinutes = templateMinutes }
                    }
                }
            ))
            if draft.overrideEnabled {
                DurationStepper(title: "Temps accordé", minutes: Binding(
                    get: { draft.overrideMinutes },
                    set: { value in update { $0.overrideMinutes = value } }
                ))
                TextField("Note (ex. jour férié)", text: Binding(
                    get: { draft.note },
                    set: { value in update { $0.note = value } }
                ))
            }
        } header: {
            Text("Temps de base")
        } footer: {
            Text("Modèle du \(Weekday.fullNames[weekday].lowercased()) : \(TimeFormat.minutes(templateMinutes)).")
        }
    }

    private var adjustmentsSection: some View {
        Section {
            ForEach(adjustmentItems) { item in
                HStack {
                    Text(item.minutes > 0 ? "+\(TimeFormat.minutes(item.minutes))" : TimeFormat.minutes(item.minutes))
                        .monospacedDigit()
                        .fontWeight(.semibold)
                        .foregroundStyle(item.minutes > 0 ? .green : .orange)
                    VStack(alignment: .leading) {
                        if !item.reason.isEmpty { Text(item.reason) }
                        if !item.authorName.isEmpty {
                            Text("par \(item.authorName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if item.isNew {
                        Text("Nouveau")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                }
                .swipeActions {
                    Button("Supprimer", systemImage: "trash", role: .destructive) { remove(item) }
                }
                .contextMenu {
                    Button("Supprimer", systemImage: "trash", role: .destructive) { remove(item) }
                }
            }
            HStack {
                let remaining = status().remaining(at: .now)
                ForEach([-15, 15, 30, 60], id: \.self) { minutes in
                    Button(quickLabel(minutes)) {
                        update { $0.newAdjustments.append(DraftAdjustment(minutes: minutes, reason: "")) }
                    }
                    .buttonStyle(.glass)
                    .monospacedDigit()
                    // On ne retire pas plus que le temps restant
                    .disabled(minutes < 0 && remaining < TimeInterval(-minutes * 60))
                }
                Spacer()
                Button("Autre…") { showCustomAdjustment = true }
            }
        } header: {
            Text("Ajouter ou retirer du temps")
        } footer: {
            Text("Les ajustements s'ajoutent au temps de base de la journée.")
        }
    }

    private var sessionsSection: some View {
        Section("Sessions") {
            if visibleSessions.isEmpty {
                Text("Aucune session")
                    .foregroundStyle(.secondary)
            }
            ForEach(visibleSessions) { session in
                VStack(alignment: .leading, spacing: 2) {
                    SessionRow(session: session, now: currentDraft.stopDate ?? .now)
                        .listRowInsets(EdgeInsets())
                    if !session.deviceName.isEmpty {
                        Text(session.deviceName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 14)
                    }
                }
                .swipeActions {
                    Button("Supprimer", systemImage: "trash", role: .destructive) {
                        update { $0.removedSessionIDs.insert(session.recordName) }
                    }
                }
                .contextMenu {
                    Button("Supprimer", systemImage: "trash", role: .destructive) {
                        update { $0.removedSessionIDs.insert(session.recordName) }
                    }
                }
            }
            if visibleSessions.contains(where: \.isRunning) {
                if currentDraft.stopDate == nil {
                    Button("Arrêter le minuteur", systemImage: "stop.fill", role: .destructive) {
                        update { $0.stopDate = .now }
                    }
                } else {
                    Label("Le minuteur sera arrêté à l'enregistrement", systemImage: "stop.circle")
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: Actions

    /// Vrai si la journée diffère du modèle hebdomadaire (exception ou ajustements)
    private var isCustomized: Bool {
        currentDraft.overrideEnabled || !adjustmentItems.isEmpty
    }

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                update { draft in
                    draft.overrideEnabled = false
                    draft.overrideMinutes = templateMinutes
                    draft.note = ""
                    draft.newAdjustments.removeAll()
                    draft.removedAdjustmentIDs = Set(adjustments.map(\.recordName))
                }
            } label: {
                Label("Réinitialiser la journée", systemImage: "arrow.counterclockwise")
            }
            .disabled(!isCustomized)
        } footer: {
            Text("Retire l'exception et tous les ajustements : la journée revient au modèle hebdomadaire (\(TimeFormat.minutes(templateMinutes))). Les sessions déjà utilisées sont conservées. Rien n'est appliqué avant « Enregistrer ».")
        }
    }

    private func quickLabel(_ minutes: Int) -> String {
        if minutes == 60 { return "+1 h" }
        return minutes > 0 ? "+\(minutes)" : "−\(abs(minutes))"
    }

    private func remove(_ item: AdjustmentItem) {
        update { draft in
            if item.isNew {
                draft.newAdjustments.removeAll { $0.id.uuidString == item.id }
            } else {
                draft.removedAdjustmentIDs.insert(item.id)
            }
        }
    }

    private func save() {
        guard let draft, let original else { dismiss(); return }

        if draft.overrideEnabled != original.overrideEnabled
            || draft.overrideMinutes != original.overrideMinutes
            || draft.note != original.note {
            store.setOverride(
                child: child,
                day: day,
                minutes: draft.overrideEnabled ? draft.overrideMinutes : nil,
                note: draft.note.trimmed
            )
        }
        for adjustment in adjustments where draft.removedAdjustmentIDs.contains(adjustment.recordName) {
            store.deleteAdjustment(adjustment)
        }
        for adjustment in draft.newAdjustments {
            store.addAdjustment(child: child, day: day, minutes: adjustment.minutes, reason: adjustment.reason)
        }
        for session in sessions where draft.removedSessionIDs.contains(session.recordName) {
            store.deleteSession(session)
        }
        if let stopDate = draft.stopDate, !sessions.contains(where: { $0.isRunning && draft.removedSessionIDs.contains($0.recordName) }) {
            store.stop(child: child, now: stopDate)
        }
        dismiss()
    }
}

struct CustomAdjustmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: (Int, String) -> Void

    @State private var minutes = 15
    @State private var isRemoval = false
    @State private var reason = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $isRemoval) {
                    Text("Ajouter").tag(false)
                    Text("Retirer").tag(true)
                }
                .pickerStyle(.segmented)
                DurationStepper(title: "Durée", minutes: $minutes, range: 5...(8 * 60), step: 5)
                TextField("Raison (facultatif)", text: $reason)
            }
            .formStyle(.grouped)
            .navigationTitle("Ajustement")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        onSave(isRemoval ? -minutes : minutes, reason.trimmed)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
