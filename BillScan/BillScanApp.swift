import SwiftUI
import SwiftData

@main
struct BillScanApp: App {
    @UIApplicationDelegateAdaptor(HealthNotificationDelegate.self) private var notificationDelegate
    @State private var storage: Result<ModelContainer, Error> = Self.openStorage()
    @State private var containerVersion = 0

    init() { InjectionIIISetup.loadBundle() }

    private static func openStorage() -> Result<ModelContainer, Error> {
        let schema = Schema([Receipt.self, Category.self, HealthMember.self, HealthEpisode.self, HealthDocument.self])
        #if DEBUG
        let isPreview = ProcessInfo.processInfo.arguments.contains("--health-demo")
        #else
        let isPreview = false
        #endif

        let syncManager = CloudSyncManager.shared
        let shouldUseCloudKit = !isPreview && syncManager.isEnabled

        if shouldUseCloudKit {
            let cloudConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .private(CloudSyncManager.containerIdentifier)
            )
            do {
                let container = try ModelContainer(for: schema, configurations: [cloudConfig])
                syncManager.markContainerOpened(withCloudKit: true)
                return .success(container)
            } catch {
                // 若当前运行环境未配置 iCloud 签名/权限（如模拟器或未登录），安全降级至本地数据库，确保原有资料零丢失。
                let localConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
                do {
                    let container = try ModelContainer(for: schema, configurations: [localConfig])
                    syncManager.markContainerOpened(withCloudKit: false, fallbackReason: "当前设备或签名未启用 iCloud，已安全切换为本地存储")
                    return .success(container)
                } catch {
                    return .failure(error)
                }
            }
        }

        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: isPreview, cloudKitDatabase: .none)
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            #if DEBUG
            if isPreview { try HealthPreviewData.populate(container.mainContext) }
            #endif
            syncManager.markContainerOpened(withCloudKit: false)
            return .success(container)
        } catch { return .failure(error) }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch storage {
                case .success(let container):
                    HealthRootView()
                        .id(containerVersion)
                        .modelContainer(container)
                case .failure(let error):
                    ContentUnavailableView {
                        Label("资料库暂时无法打开", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("原有资料不会被清空。请检查设备剩余空间后重试。\n\(error.localizedDescription)")
                    } actions: {
                        Button("重试") { storage = Self.openStorage() }.buttonStyle(.borderedProminent)
                    }.tint(HealthStyle.sage).preferredColorScheme(.light)
                }
            }
            .onAppear {
                CloudSyncManager.shared.onToggleChanged = {
                    storage = Self.openStorage()
                    containerVersion += 1
                }
            }
        }
    }
}
