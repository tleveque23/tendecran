import SwiftUI

/// Anneau de progression du temps d'écran
struct TimerRing: View {
    let progress: Double
    let tint: Color
    var lineWidth: CGFloat = 22

    private var isOverrun: Bool { progress > 1 }

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(
                    AngularGradient(colors: [tint.opacity(0.6), tint], center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            if isOverrun {
                Circle()
                    .trim(from: 0, to: min(progress - 1, 1))
                    .stroke(Color.red, style: StrokeStyle(lineWidth: lineWidth * 0.55, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .animation(.smooth, value: progress)
        .accessibilityHidden(true)
    }
}

/// Part de tarte partant de midi, dans le sens horaire
nonisolated struct PieSlice: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let clamped = min(max(fraction, 0), 1)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        guard clamped > 0 else { return path }
        if clamped >= 1 {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            return path
        }
        path.move(to: center)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * clamped),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

/// Minuteur visuel : la part colorée représente le temps restant et diminue au fil des minutes
struct PieTimer: View {
    /// Fraction du temps accordé qui reste (0 à 1)
    let remainingFraction: Double
    let tint: Color
    var isOverrun = false
    var isWarning = false

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.10))

            PieSlice(fraction: remainingFraction)
                .fill(tint.gradient)
                .shadow(color: tint.opacity(0.35), radius: 12, y: 4)

            // Repères des heures du cadran
            ForEach(0..<12, id: \.self) { index in
                Capsule()
                    .fill(.primary.opacity(index % 3 == 0 ? 0.35 : 0.18))
                    .frame(width: index % 3 == 0 ? 4 : 2, height: index % 3 == 0 ? 14 : 9)
                    .offset(y: -1)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .rotationEffect(.degrees(Double(index) * 30))
                    .padding(6)
            }

            Circle()
                .strokeBorder(isOverrun ? Color.red : tint.opacity(0.35), lineWidth: isOverrun ? 5 : 3)
                .phaseAnimator([false, true], trigger: isOverrun) { content, phase in
                    content.opacity(isOverrun && phase ? 0.4 : 1)
                }

            // Moyeu central
            Circle()
                .fill(.background)
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(tint, lineWidth: 4))
                .shadow(radius: 2)
        }
        .scaleEffect(isWarning ? 1.02 : 1)
        .animation(isWarning ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .smooth, value: isWarning)
        .animation(.linear(duration: 1), value: remainingFraction)
        .accessibilityHidden(true)
    }
}

/// Avatar emoji sur pastille colorée
struct AvatarView: View {
    let emoji: String
    let color: Color
    var photo: Data? = nil
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let photo, let image = AvatarPhoto.image(from: photo) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(.circle)
            } else {
                Text(emoji)
                    .font(.system(size: size * 0.55))
                    .frame(width: size, height: size)
                    .background(color.gradient.opacity(0.25), in: .circle)
            }
        }
        .overlay(Circle().strokeBorder(color.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// Indicateur « En cours » / « Arrêté »
struct RunningBadge: View {
    let isRunning: Bool
    let isOverrun: Bool

    var body: some View {
        Label {
            Text(isOverrun ? "Dépassement" : (isRunning ? "En cours" : "En pause"))
        } icon: {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .symbolEffect(.pulse, isActive: isRunning)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.12), in: .capsule)
    }

    private var color: Color {
        if isOverrun { return .red }
        return isRunning ? .green : .secondary
    }
}

/// Tuile de statistique
struct StatTile: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .foregroundStyle(tint)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

/// Sélection d'une durée par pas de 15 minutes
struct DurationStepper: View {
    let title: String
    @Binding var minutes: Int
    var range: ClosedRange<Int> = 0...(24 * 60)
    var step: Int = 15

    var body: some View {
        Stepper(value: $minutes, in: range, step: step) {
            LabeledContent(title) {
                Text(TimeFormat.minutes(minutes))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
    }
}

/// État de la synchronisation iCloud
struct SyncStatusLabel: View {
    @Environment(SyncService.self) private var sync

    var body: some View {
        switch sync.status {
        case .disabled:
            Label("iCloud désactivé", systemImage: "icloud.slash")
        case .syncing:
            Label("Synchronisation…", systemImage: "arrow.triangle.2.circlepath.icloud")
        case .failed:
            Label("Erreur de synchronisation", systemImage: "exclamationmark.icloud")
                .foregroundStyle(.orange)
        case .idle:
            if let date = sync.lastSyncDate {
                Label {
                    Text("Synchronisé \(date, format: .relative(presentation: .named))")
                } icon: {
                    Image(systemName: "checkmark.icloud")
                }
            } else {
                Label("iCloud activé", systemImage: "icloud")
            }
        }
    }
}

/// Récupère régulièrement les changements iCloud tant que l'écran est affiché et l'app au premier plan.
/// Les notifications push de CloudKit ne sont pas garanties (Mac, réseau, mode économie) :
/// sans ce filet, un minuteur relancé sur un autre appareil pouvait rester « arrêté » à l'écran.
private struct PeriodicSync: ViewModifier {
    @Environment(SyncService.self) private var sync
    @Environment(FamilyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    let interval: Duration

    func body(content: Content) -> some View {
        content.task(id: scenePhase) {
            guard scenePhase == .active, sync.isEnabled else { return }
            while !Task.isCancelled {
                await sync.syncNow()
                store.enforceAutoStops()
                try? await Task.sleep(for: interval)
            }
        }
    }
}

extension View {
    /// Synchro iCloud à l'affichage puis à intervalle régulier
    func periodicSync(every interval: Duration = .seconds(15)) -> some View {
        modifier(PeriodicSync(interval: interval))
    }

    /// Fond doux teinté pour les écrans principaux
    func softBackground(_ color: Color) -> some View {
        background {
            LinearGradient(
                colors: [color.opacity(0.18), color.opacity(0.04), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }
}
