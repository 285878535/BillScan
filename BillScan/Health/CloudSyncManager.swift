import Foundation
import SwiftUI
import Combine
import CloudKit
import CoreData

/// 管理 SwiftData + CloudKit iCloud 私有数据库同步开关、账号状态与同步事件监听。
@MainActor
final class CloudSyncManager: ObservableObject {
    static let shared = CloudSyncManager()
    static let containerIdentifier = "iCloud.com.xjx.BillScan.BillScan"

    enum AccountState: Equatable {
        case checking
        case available
        case noAccount
        case restricted
        case temporarilyUnavailable
        case unavailable(String)

        var title: String {
            switch self {
            case .checking: return "正在检查 iCloud 状态…"
            case .available: return "已登录 iCloud"
            case .noAccount: return "未登录 Apple 账号"
            case .restricted: return "iCloud 访问受限"
            case .temporarilyUnavailable: return "iCloud 暂时不可用"
            case .unavailable: return "iCloud 不可用"
            }
        }

        var isAvailable: Bool {
            if case .available = self { return true }
            return false
        }
    }

    enum SyncState: Equatable {
        case disabled
        case idle
        case syncing
        case succeeded(Date)
        case failed(String)
        case localFallback(String)

        var shortLabel: String {
            switch self {
            case .disabled: return "已关闭"
            case .idle: return "已开启"
            case .syncing: return "正在同步…"
            case .succeeded: return "已同步"
            case .failed: return "同步异常"
            case .localFallback: return "仅本机"
            }
        }
    }

    private static let enabledKey = "HealthCloudSyncEnabled"
    private static let lastSyncDateKey = "HealthCloudLastSyncDate"

    @Published var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if !isEnabled {
                isCloudKitActive = false
                syncState = .disabled
            } else {
                syncState = .idle
                Task { await refreshAccountStatus() }
            }
            onToggleChanged?()
        }
    }

    @Published private(set) var isCloudKitActive: Bool = false
    @Published private(set) var accountState: AccountState = .checking
    @Published private(set) var syncState: SyncState = .idle
    @Published private(set) var lastSyncDate: Date?

    /// 当用户切换 iCloud 开关时通知 App 重建 ModelContainer。
    var onToggleChanged: (() -> Void)?

    private var cancellables: Set<AnyCancellable> = []

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.enabledKey) == nil {
            defaults.set(true, forKey: Self.enabledKey)
        }
        let savedEnabled = defaults.bool(forKey: Self.enabledKey)
        self.isEnabled = savedEnabled
        self.lastSyncDate = defaults.object(forKey: Self.lastSyncDateKey) as? Date
        self.syncState = savedEnabled ? (lastSyncDate.map { .succeeded($0) } ?? .idle) : .disabled

        observeCloudKitNotifications()
    }

    func markContainerOpened(withCloudKit active: Bool, fallbackReason: String? = nil) {
        isCloudKitActive = active
        if !isEnabled {
            syncState = .disabled
        } else if active {
            if let lastSyncDate {
                syncState = .succeeded(lastSyncDate)
            } else {
                syncState = .idle
            }
            Task { await refreshAccountStatus() }
        } else {
            syncState = .localFallback(fallbackReason ?? "当前环境未启用 iCloud 权限，已自动使用本地存储")
        }
    }

    func refreshAccountStatus() async {
        guard isEnabled else {
            syncState = .disabled
            return
        }
        accountState = .checking
        do {
            let status = try await CKContainer(identifier: Self.containerIdentifier).accountStatus()
            switch status {
            case .available:
                accountState = .available
            case .noAccount:
                accountState = .noAccount
            case .restricted:
                accountState = .restricted
            case .temporarilyUnavailable:
                accountState = .temporarilyUnavailable
            case .couldNotDetermine:
                accountState = .unavailable("无法确认 iCloud 账号状态")
            @unknown default:
                accountState = .unavailable("未知 iCloud 状态")
            }
        } catch {
            accountState = .unavailable(error.localizedDescription)
        }
    }

    private func observeCloudKitNotifications() {
        NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                self?.handleCloudKitEvent(notification)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isEnabled, self.isCloudKitActive else { return }
                let now = Date()
                self.lastSyncDate = now
                UserDefaults.standard.set(now, forKey: Self.lastSyncDateKey)
                self.syncState = .succeeded(now)
                NotificationCenter.default.post(name: .healthRemindersDidChange, object: nil)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: Notification.Name.CKAccountChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isEnabled else { return }
                Task { await self.refreshAccountStatus() }
            }
            .store(in: &cancellables)
    }

    private func handleCloudKitEvent(_ notification: Notification) {
        guard isEnabled, isCloudKitActive else { return }
        guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return }

        if event.endDate == nil {
            syncState = .syncing
            return
        }

        if let error = event.error {
            syncState = .failed(error.localizedDescription)
        } else {
            let completedAt = event.endDate ?? Date()
            lastSyncDate = completedAt
            UserDefaults.standard.set(completedAt, forKey: Self.lastSyncDateKey)
            syncState = .succeeded(completedAt)
        }
    }
}

struct CloudSyncSettingsView: View {
    @ObservedObject private var syncManager = CloudSyncManager.shared
    @State private var isChecking = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: $syncManager.isEnabled) {
                    Label("开启 iCloud 同步", systemImage: "icloud")
                }
            } footer: {
                Text("开启后，家庭成员档案、病症记录、病历与药方原图将通过你的个人 iCloud 私有空间在多台设备间自动加密同步。")
            }

            if syncManager.isEnabled {
                Section("同步状态") {
                    HStack {
                        Text("Apple 账号")
                        Spacer()
                        Text(syncManager.accountState.title)
                            .foregroundStyle(syncManager.accountState.isAvailable ? .green : .secondary)
                    }

                    HStack {
                        Text("当前状态")
                        Spacer()
                        statusBadge
                    }

                    if let lastDate = syncManager.lastSyncDate {
                        HStack {
                            Text("最近同步")
                            Spacer()
                            Text(lastDate.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if case .failed(let message) = syncManager.syncState {
                        Text("同步提示：\(message)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else if case .localFallback(let reason) = syncManager.syncState {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Task {
                            isChecking = true
                            await syncManager.refreshAccountStatus()
                            isChecking = false
                        }
                    } label: {
                        HStack {
                            if isChecking {
                                ProgressView().scaleEffect(0.85)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(isChecking ? "正在检查…" : "检查 iCloud 连接状态")
                        }
                    }
                    .disabled(isChecking)

                    if syncManager.accountState == .noAccount {
                        Link("前往系统设置登录 iCloud", destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                }
            }

            Section("隐私与说明") {
                Text("1. 所有健康数据仅存放在你自己的 iCloud 私有数据库中，任何第三方或开发者均无法访问。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("2. 切换同步开关后，本机已有数据不会被清空；在未登录 iCloud 或离线时会自动保留在本地，恢复网络后自动同步。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("3. 用药提醒属于本机系统通知，在新设备同步药方后，可进入对应药方按需开启本机提醒。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("iCloud 同步")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            if syncManager.isEnabled {
                await syncManager.refreshAccountStatus()
            }
        }
        .tint(HealthStyle.sage)
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch syncManager.syncState {
        case .syncing:
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.75)
                Text("同步中").foregroundStyle(HealthStyle.sage)
            }
        case .succeeded:
            Label("正常", systemImage: "checkmark.icloud.fill")
                .foregroundStyle(.green)
        case .failed:
            Label("同步异常", systemImage: "exclamationmark.icloud")
                .foregroundStyle(.orange)
        case .localFallback:
            Label("仅本地", systemImage: "internaldrive")
                .foregroundStyle(.secondary)
        case .idle:
            Text("等待同步").foregroundStyle(.secondary)
        case .disabled:
            Text("已关闭").foregroundStyle(.secondary)
        }
    }
}
