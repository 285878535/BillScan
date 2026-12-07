import SwiftUI
import SwiftData

@main
struct BillScanApp: App {
    @State private var showTabBar = true

    init() {
        InjectionIIISetup.loadBundle()
    }

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Receipt.self,
            Category.self,
            Member.self,
            MedicalCase.self,
            MedicalVisit.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootTabShell(showTabBar: $showTabBar)
        }
        .modelContainer(sharedModelContainer)
    }
}

private struct RootTabShell: View {
    @Binding var showTabBar: Bool
    @ObserveInjection var inject

    var body: some View {
        TabView {
            MedicalHomeView(showTabBar: $showTabBar)
                .tabItem {
                    Image(systemName: "cross.case.fill")
                    Text("病历")
                }

            ReceiptFolderView(showTabBar: $showTabBar)
                .tabItem {
                    Image(systemName: "doc.text.magnifyingglass")
                    Text("单据")
                }

            SettingsView(showTabBar: $showTabBar)
                .tabItem {
                    Image(systemName: "person.fill")
                    Text("我的")
                }
        }
        .background(AppTheme.bgPrimary.ignoresSafeArea())
        .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
        .opacity(showTabBar ? 1 : 1)
        .enableInjection()
    }
}
