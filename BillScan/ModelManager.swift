import Foundation
import Combine

enum CloudAPIProtocol: String, CaseIterable, Codable, Identifiable {
    case openAICompatible = "OpenAI 兼容"
    case anthropicCompatible = "Anthropic 兼容"
    case googleGemini = "Google Gemini"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAICompatible: return "通用接口"
        case .anthropicCompatible: return "克劳德接口"
        case .googleGemini: return "谷歌接口"
        }
    }
}

struct CloudModelProfile: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var apiProtocol: CloudAPIProtocol
    var baseURL: String
    var apiKey: String
    var modelID: String

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedModelID: String {
        modelID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isComplete: Bool {
        !trimmedBaseURL.isEmpty && !trimmedAPIKey.isEmpty && !trimmedModelID.isEmpty
    }

    var maskedAPIKey: String {
        guard trimmedAPIKey.count > 8 else { return trimmedAPIKey.isEmpty ? "未填写" : "已填写" }
        return "\(trimmedAPIKey.prefix(4))••••\(trimmedAPIKey.suffix(4))"
    }
}

final class ModelManager: ObservableObject {
    static let shared = ModelManager()

    enum ModelType: String, CaseIterable {
        case system = "系统原生引擎"
        case customCloud = "自定义云模型"
        case coze = "扣子智能体"
    }

    @Published var currentModelName: String {
        didSet { UserDefaults.standard.set(currentModelName, forKey: selectedModelKey) }
    }
    @Published private(set) var cloudProfiles: [CloudModelProfile] {
        didSet { persistProfiles() }
    }
    @Published var activeCloudProfileID: UUID? {
        didSet { UserDefaults.standard.set(activeCloudProfileID?.uuidString, forKey: activeCloudProfileKey) }
    }
    @Published var cozeAPIToken: String {
        didSet { KeychainHelper.save(cozeAPIToken, forKey: cozeTokenKey) }
    }
    @Published var cozeBotID: String {
        didSet { UserDefaults.standard.set(cozeBotID, forKey: cozeBotIDKey) }
    }

    private let selectedModelKey = "SelectedModelName"
    private let cloudProfilesKey = "CloudModelProfiles"
    private let activeCloudProfileKey = "ActiveCloudProfileID"
    private let cozeTokenKey = "CozeAPIToken"
    private let cozeBotIDKey = "CozeBotID"

    private static func profileSecretKey(for id: UUID) -> String {
        "CloudProfileAPIKey.\(id.uuidString)"
    }

    private init() {
        let defaults = UserDefaults.standard
        let savedModel = defaults.string(forKey: selectedModelKey)
        currentModelName = ModelType(rawValue: savedModel ?? "")?.rawValue ?? ModelType.system.rawValue

        // 优先从 Keychain 读取扣子令牌；兼容旧版本明文 UserDefaults 并自动迁移清除
        if let keychainToken = KeychainHelper.load(forKey: cozeTokenKey), !keychainToken.isEmpty {
            cozeAPIToken = keychainToken
            if defaults.object(forKey: cozeTokenKey) != nil {
                defaults.removeObject(forKey: cozeTokenKey)
            }
        } else if let legacyToken = defaults.string(forKey: cozeTokenKey), !legacyToken.isEmpty {
            cozeAPIToken = legacyToken
            KeychainHelper.save(legacyToken, forKey: cozeTokenKey)
            defaults.removeObject(forKey: cozeTokenKey)
        } else {
            cozeAPIToken = ""
        }

        cozeBotID = defaults.string(forKey: cozeBotIDKey) ?? ""

        if let data = defaults.data(forKey: cloudProfilesKey),
           let decoded = try? JSONDecoder().decode([CloudModelProfile].self, from: data) {
            var migrated = false
            cloudProfiles = decoded.map { profile in
                var item = profile
                let secretKey = Self.profileSecretKey(for: profile.id)
                if let storedKey = KeychainHelper.load(forKey: secretKey), !storedKey.isEmpty {
                    item.apiKey = storedKey
                    if !profile.apiKey.isEmpty { migrated = true }
                } else if !profile.apiKey.isEmpty {
                    KeychainHelper.save(profile.apiKey, forKey: secretKey)
                    migrated = true
                }
                return item
            }
            if migrated {
                persistProfiles()
            }
        } else {
            cloudProfiles = []
        }

        if let rawID = defaults.string(forKey: activeCloudProfileKey),
           let uuid = UUID(uuidString: rawID),
           cloudProfiles.contains(where: { $0.id == uuid }) {
            activeCloudProfileID = uuid
        } else {
            activeCloudProfileID = cloudProfiles.first?.id
        }
    }

    var currentModelType: ModelType {
        ModelType(rawValue: currentModelName) ?? .system
    }

    var activeCloudProfile: CloudModelProfile? {
        guard let activeCloudProfileID else { return nil }
        return cloudProfiles.first(where: { $0.id == activeCloudProfileID })
    }

    var parsingModeIsAI: Bool {
        currentModelType == .customCloud && hasValidCloudConfiguration
    }

    var parsingModeIsGeminiMultimodal: Bool {
        parsingModeIsAI && activeCloudProfile?.apiProtocol == .googleGemini
    }

    var hasValidCloudConfiguration: Bool {
        activeCloudProfile?.isComplete == true
    }

    var hasValidCozeConfiguration: Bool {
        !cozeAPIToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !cozeBotID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var parsingModeIsCoze: Bool {
        currentModelType == .coze && hasValidCozeConfiguration
    }

    var cloudProtocol: CloudAPIProtocol {
        activeCloudProfile?.apiProtocol ?? .openAICompatible
    }

    var normalizedCloudBaseURL: String {
        activeCloudProfile?.trimmedBaseURL ?? ""
    }

    var cloudAPIKey: String {
        activeCloudProfile?.trimmedAPIKey ?? ""
    }

    var cloudModelID: String {
        activeCloudProfile?.trimmedModelID ?? ""
    }

    var maskedAPIKey: String {
        activeCloudProfile?.maskedAPIKey ?? "未填写"
    }

    var cloudSummary: String {
        guard let profile = activeCloudProfile else { return "未配置" }
        return profile.trimmedName.isEmpty ? profile.trimmedModelID : profile.trimmedName
    }

    var parsingModeLabel: String {
        switch currentModelType {
        case .system:
            return "本机系统识别"
        case .customCloud:
            guard hasValidCloudConfiguration else {
                return "云模型未配置，当前使用本机识别"
            }
            return activeCloudProfile?.apiProtocol == .googleGemini ? "谷歌模型直接识图" : "文字识别 + 云模型整理"
        case .coze:
            return hasValidCozeConfiguration ? "扣子智能体直接识图" : "扣子未配置，当前使用本机识别"
        }
    }

    func selectModel(for type: ModelType) {
        currentModelName = type.rawValue
    }

    func setActiveCloudProfile(_ id: UUID) {
        activeCloudProfileID = id
    }

    func saveCloudProfile(
        editingID: UUID?,
        name: String,
        apiProtocol: CloudAPIProtocol,
        baseURL: String,
        apiKey: String,
        modelID: String
    ) -> CloudModelProfile {
        let profile = CloudModelProfile(
            id: editingID ?? UUID(),
            name: {
                let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedModelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmedName.isEmpty ? (trimmedModelID.isEmpty ? "未命名模型" : trimmedModelID) : trimmedName
            }(),
            apiProtocol: apiProtocol,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            modelID: modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        if let index = cloudProfiles.firstIndex(where: { $0.id == profile.id }) {
            cloudProfiles[index] = profile
        } else {
            cloudProfiles.insert(profile, at: 0)
        }

        activeCloudProfileID = profile.id
        return profile
    }

    func deleteCloudProfile(_ id: UUID) {
        KeychainHelper.delete(forKey: Self.profileSecretKey(for: id))
        cloudProfiles.removeAll { $0.id == id }
        if activeCloudProfileID == id {
            activeCloudProfileID = cloudProfiles.first?.id
        }
        if cloudProfiles.isEmpty {
            selectModel(for: .system)
        }
    }

    private func persistProfiles() {
        // 仅将脱敏后的配置存入 UserDefaults，API Key 独立保存在 Keychain
        var sanitized: [CloudModelProfile] = []
        sanitized.reserveCapacity(cloudProfiles.count)
        for profile in cloudProfiles {
            KeychainHelper.save(profile.apiKey, forKey: Self.profileSecretKey(for: profile.id))
            var copy = profile
            copy.apiKey = ""
            sanitized.append(copy)
        }
        let data = try? JSONEncoder().encode(sanitized)
        UserDefaults.standard.set(data, forKey: cloudProfilesKey)
    }
}
