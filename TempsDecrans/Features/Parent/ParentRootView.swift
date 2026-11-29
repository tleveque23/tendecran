import SwiftUI

/// Navigation du mode parent : barre d'onglets sur iPhone, barre latérale sur iPad et Mac
struct ParentRootView: View {
    @State private var selection = ParentTab.initial

    enum ParentTab: String, Hashable {
        case today, calendar, reports, settings

        static var initial: ParentTab {
#if DEBUG
            // Argument de lancement « -demoTab calendar » pour les captures d'écran
            if let raw = UserDefaults.standard.string(forKey: "demoTab"), let tab = ParentTab(rawValue: raw) {
                return tab
            }
#endif
            return .today
        }
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Aujourd'hui", systemImage: "gauge.with.dots.needle.67percent", value: .today) {
                DashboardView()
            }
            Tab("Calendrier", systemImage: "calendar", value: .calendar) {
                ScheduleCalendarView()
            }
            Tab("Rapports", systemImage: "chart.bar.xaxis", value: .reports) {
                ReportsView()
            }
            Tab("Réglages", systemImage: "gearshape", value: .settings) {
                SettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

/// Sélecteur d'enfant partagé par le calendrier et les rapports
struct ChildSelector: View {
    let children: [ChildProfile]
    @Binding var selectedID: String

    var body: some View {
        if children.count > 1 {
            Picker("Enfant", selection: $selectedID) {
                ForEach(children) { child in
                    Text("\(child.emoji) \(child.name)").tag(child.recordName)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }
}
