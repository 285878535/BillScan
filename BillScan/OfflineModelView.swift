import SwiftUI

struct OfflineModelView: View {
    @StateObject private var modelMgr = ModelManager.shared
    @State private var editingProfileID: UUID?
    @State private var draftName = ""
    @State private var draftProtocol: CloudAPIProtocol = .openAICompatible
    @State private var draftBaseURL = ""
    @State private var draftAPIKey = ""
    @State private var draftModelID = ""
    @State private var draftCozeToken = ""
    @State private var draftCozeBotID = ""
    @State private var toastMessage = ""
    @State private var showToast = false
    @State private var isTesting = false
    @State private var testingMessage = ""
    @State private var isTestingCoze = false
    @State private var cozeTestingMessage = ""
    @State private var fetchedModels: [String] = []
    @State private var isFetchingModels = false
    @State private var fetchModelsMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                summaryCard
                engineSection
                cozeConfigSection
                savedProfilesSection
                cloudConfigSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .background(AppTheme.bgSecondary)
        .navigationTitle("云模型")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadActiveProfile)
        .overlay(alignment: .bottom) {
            if showToast {
                Text(toastMessage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.8))
                    .clipShape(Capsule())
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundColor(AppTheme.brandPrimary)
                Text("当前模式")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.textSecondary)
            }

            Text(modelMgr.currentModelName)
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)

            Text(modelMgr.parsingModeLabel)
                .font(.system(size: 14))
                .foregroundColor(AppTheme.textSecondary)

            if let profile = modelMgr.activeCloudProfile {
                HStack(spacing: 8) {
                    Text(profile.trimmedName)
                        .font(.system(size: 13, weight: .semibold))
                    Text(profile.apiProtocol.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.brandPrimary)
                }
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [AppTheme.bgPrimary, AppTheme.brandPrimary.opacity(0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: 4)
    }

    private var engineSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("识别引擎")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)

            engineOption(
                title: "系统原生引擎",
                subtitle: "使用本机文字识别，不上传图片，离线可用。",
                trailing: "内置",
                selected: modelMgr.currentModelType == .system,
                action: { modelMgr.selectModel(for: .system) }
            )

            engineOption(
                title: "扣子智能体",
                subtitle: "上传资料图片给扣子多模态智能体直接识别，失败时自动回退本机识别。",
                trailing: modelMgr.hasValidCozeConfiguration ? "已配置" : "未配置",
                selected: modelMgr.currentModelType == .coze,
                action: { modelMgr.selectModel(for: .coze) }
            )

            engineOption(
                title: "自定义云模型",
                subtitle: "支持通用接口、克劳德接口和谷歌接口（直接看图识病历与药方），可保存多个配置。",
                trailing: modelMgr.hasValidCloudConfiguration ? "已配置" : "未配置",
                selected: modelMgr.currentModelType == .customCloud,
                action: { modelMgr.selectModel(for: .customCloud) }
            )
        }
    }

    private var cozeConfigSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("扣子智能体配置")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)

            VStack(alignment: .leading, spacing: 16) {
                secureInputField(title: "访问令牌", text: $draftCozeToken, placeholder: "输入个人访问令牌")
                inputField(title: "智能体编号", text: $draftCozeBotID, placeholder: "智能体发布为接口后的编号")

                if !cozeTestingMessage.isEmpty {
                    Text(cozeTestingMessage)
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundColor(cozeTestingMessage == "连接成功" ? .green : .red)
                }

                HStack(spacing: 12) {
                    Button(action: testCozeConnection) {
                        HStack(spacing: 6) {
                            if isTestingCoze {
                                ProgressView()
                                    .tint(AppTheme.brandPrimary)
                            }
                            Text(isTestingCoze ? "测试中" : "测试连通性")
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppTheme.brandPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.brandPrimary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(isTestingCoze)

                    Button(action: saveCozeConfiguration) {
                        Text("保存配置")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.brandPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                Text("在扣子官网创建医疗资料识别智能体（模型需支持视觉理解），发布为接口后填入智能体编号；访问令牌使用扣子个人访问令牌。")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textDisabled)
            }
            .padding(18)
            .modernCardStyle()
        }
    }

    private var savedProfilesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已保存模型")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)

            if modelMgr.cloudProfiles.isEmpty {
                Text("还没有保存的云模型配置。")
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.textSecondary)
                    .padding(18)
                    .modernCardStyle()
            } else {
                VStack(spacing: 10) {
                    ForEach(modelMgr.cloudProfiles) { profile in
                        savedProfileRow(profile)
                    }
                }
            }
        }
    }

    private var cloudConfigSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("编辑配置")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)

            VStack(alignment: .leading, spacing: 16) {
                inputField(title: "配置名称", text: $draftName, placeholder: "可选，例如：谷歌主力模型")

                VStack(alignment: .leading, spacing: 8) {
                    Text("协议")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.textSecondary)

                    Picker("协议", selection: $draftProtocol) {
                        ForEach(CloudAPIProtocol.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draftProtocol) { _, newValue in
                        fetchedModels = []
                        fetchModelsMessage = ""
                        if newValue == .googleGemini && draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            draftBaseURL = "https://generativelanguage.googleapis.com"
                        }
                    }
                }

                inputField(
                    title: "接口地址",
                    text: $draftBaseURL,
                    placeholder: baseURLPlaceholder
                )
                secureInputField(title: "接口密钥", text: $draftAPIKey, placeholder: apiKeyPlaceholder)
                modelSelectorField

                VStack(alignment: .leading, spacing: 10) {
                    infoRow(title: "当前生效", value: effectiveProfileLabel)
                    infoRow(title: "密钥状态", value: draftKeyStatus)
                }

                if !testingMessage.isEmpty {
                    Text(testingMessage)
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundColor(testingMessage == "连接成功" ? .green : .red)
                }

                HStack(spacing: 12) {
                    Button(action: testConnection) {
                        HStack(spacing: 6) {
                            if isTesting {
                                ProgressView()
                                    .tint(AppTheme.brandPrimary)
                            }
                            Text(isTesting ? "测试中" : "测试连通性")
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppTheme.brandPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.brandPrimary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(isTesting)

                    Button(action: saveConfiguration) {
                        Text(editingProfileID == nil ? "保存模型" : "更新模型")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.brandPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                HStack(spacing: 12) {
                    Button(action: resetDraft) {
                        Text("新建配置")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(AppTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.bgSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button(role: .destructive, action: deleteCurrentProfile) {
                        Text("删除当前")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.red.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(editingProfileID == nil)
                }

                Text(protocolHintText)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textDisabled)
            }
            .padding(18)
            .modernCardStyle()
        }
    }

    private func savedProfileRow(_ profile: CloudModelProfile) -> some View {
        Button {
            loadProfile(profile)
            modelMgr.setActiveCloudProfile(profile.id)
            modelMgr.selectModel(for: .customCloud)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(profile.trimmedName)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(AppTheme.textPrimary)

                        if modelMgr.activeCloudProfileID == profile.id {
                            Text("当前使用")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AppTheme.brandPrimary)
                                .clipShape(Capsule())
                        }
                    }

                    Text(profile.apiProtocol.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.brandPrimary)

                    Text(profile.trimmedModelID)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Text(profile.maskedAPIKey)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.textDisabled)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppTheme.textDisabled)
                }
            }
            .padding(16)
            .background(AppTheme.bgPrimary)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(modelMgr.activeCloudProfileID == profile.id ? AppTheme.brandPrimary.opacity(0.45) : Color.clear, lineWidth: 2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 2)
    }

    private func engineOption(title: String, subtitle: String, trailing: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(AppTheme.textPrimary)

                        if selected {
                            Text("当前使用")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AppTheme.brandPrimary)
                                .clipShape(Capsule())
                        }
                    }

                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundColor(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                Text(trailing)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.textDisabled)
            }
            .padding(18)
            .background(AppTheme.bgPrimary)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(selected ? AppTheme.brandPrimary.opacity(0.45) : Color.clear, lineWidth: 2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 2)
    }

    private var modelSelectorField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("模型名")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.textSecondary)

                Spacer()

                Button(action: fetchModels) {
                    HStack(spacing: 4) {
                        if isFetchingModels {
                            ProgressView()
                                .scaleEffect(0.75)
                                .tint(AppTheme.brandPrimary)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(isFetchingModels ? "获取中" : "获取模型列表")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(AppTheme.brandPrimary)
                }
                .disabled(isFetchingModels)
            }

            HStack(spacing: 8) {
                TextField(modelIDPlaceholder, text: $draftModelID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(AppTheme.bgSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !fetchedModels.isEmpty {
                    Menu {
                        ForEach(fetchedModels, id: \.self) { model in
                            Button {
                                draftModelID = model
                            } label: {
                                if draftModelID == model {
                                    Label(model, systemImage: "checkmark")
                                } else {
                                    Text(model)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("选择")
                                .font(.system(size: 14, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(AppTheme.brandPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .background(AppTheme.brandPrimary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            if !fetchModelsMessage.isEmpty {
                Text(fetchModelsMessage)
                    .font(.system(size: 12))
                    .foregroundColor(fetchedModels.isEmpty ? .red : AppTheme.textSecondary)
            }
        }
    }

    private func fetchModels() {
        isFetchingModels = true
        fetchModelsMessage = ""
        LocalLLMService.shared.fetchAvailableModels(
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL,
            apiKey: draftAPIKey
        ) { result in
            isFetchingModels = false
            switch result {
            case .success(let models):
                fetchedModels = models
                fetchModelsMessage = "已获取 \(models.count) 个模型，可点击右侧「选择」下拉选取，或直接手动输入。"
                if draftModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let first = models.first {
                    draftModelID = first
                }
            case .failure(let error):
                fetchedModels = []
                fetchModelsMessage = error.message
            }
        }
    }

    private func inputField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppTheme.textSecondary)

            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AppTheme.bgSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func secureInputField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppTheme.textSecondary)

            SecureField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AppTheme.bgSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(AppTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private var baseURLPlaceholder: String {
        switch draftProtocol {
        case .openAICompatible:
            return "https://api.openai.com/v1"
        case .anthropicCompatible:
            return "https://api.anthropic.com/v1"
        case .googleGemini:
            return "https://generativelanguage.googleapis.com"
        }
    }

    private var apiKeyPlaceholder: String {
        switch draftProtocol {
        case .openAICompatible:
            return "sk-..."
        case .anthropicCompatible:
            return "sk-ant-..."
        case .googleGemini:
            return "AIza..."
        }
    }

    private var modelIDPlaceholder: String {
        switch draftProtocol {
        case .openAICompatible:
            return "gpt-4.1-mini"
        case .anthropicCompatible:
            return "claude-3-5-sonnet-latest"
        case .googleGemini:
            return "gemini-3.5-flash-lite"
        }
    }

    private var protocolHintText: String {
        switch draftProtocol {
        case .openAICompatible:
            return "通用接口支持填写基础地址或完整对话路径。"
        case .anthropicCompatible:
            return "克劳德接口支持填写基础地址或完整消息路径。"
        case .googleGemini:
            return "谷歌接口支持直接看图识病历与药方，地址填官方或反代根地址，模型名可填 gemini-3.5-flash-lite / gemini-4-hydrogen。"
        }
    }

    private var effectiveProfileLabel: String {
        if let editingProfileID, modelMgr.activeCloudProfileID == editingProfileID {
            return "当前配置"
        }
        if !draftModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "待保存"
        }
        return modelMgr.cloudSummary
    }

    private var draftKeyStatus: String {
        let trimmed = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "未填写"
        }
        if let editingProfileID, modelMgr.activeCloudProfileID == editingProfileID {
            return "已保存"
        }
        return "已填写"
    }

    private func loadActiveProfile() {
        draftCozeToken = modelMgr.cozeAPIToken
        draftCozeBotID = modelMgr.cozeBotID
        guard let profile = modelMgr.activeCloudProfile else {
            resetDraft()
            return
        }
        loadProfile(profile)
    }

    private func saveCozeConfiguration() {
        modelMgr.cozeAPIToken = draftCozeToken.trimmingCharacters(in: .whitespacesAndNewlines)
        modelMgr.cozeBotID = draftCozeBotID.trimmingCharacters(in: .whitespacesAndNewlines)
        if modelMgr.hasValidCozeConfiguration {
            modelMgr.selectModel(for: .coze)
        }
        presentToast("已保存")
    }

    private func testCozeConnection() {
        isTestingCoze = true
        cozeTestingMessage = ""
        CozeService.shared.testConnection(token: draftCozeToken, botID: draftCozeBotID) { success, message in
            isTestingCoze = false
            cozeTestingMessage = message
            presentToast(success ? "连接成功" : "连接失败")
        }
    }

    private func loadProfile(_ profile: CloudModelProfile) {
        editingProfileID = profile.id
        draftName = profile.trimmedName
        draftProtocol = profile.apiProtocol
        draftBaseURL = profile.trimmedBaseURL
        draftAPIKey = profile.trimmedAPIKey
        draftModelID = profile.trimmedModelID
        testingMessage = ""
        fetchedModels = []
        fetchModelsMessage = ""
    }

    private func saveConfiguration() {
        let profile = modelMgr.saveCloudProfile(
            editingID: editingProfileID,
            name: draftName,
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL,
            apiKey: draftAPIKey,
            modelID: draftModelID
        )
        loadProfile(profile)
        modelMgr.selectModel(for: .customCloud)
        presentToast("已保存")
    }

    private func deleteCurrentProfile() {
        guard let editingProfileID else { return }
        modelMgr.deleteCloudProfile(editingProfileID)
        resetDraft()
        presentToast("已删除")
    }

    private func resetDraft() {
        editingProfileID = nil
        draftName = ""
        draftProtocol = .openAICompatible
        draftBaseURL = ""
        draftAPIKey = ""
        draftModelID = ""
        testingMessage = ""
        fetchedModels = []
        fetchModelsMessage = ""
    }

    private func testConnection() {
        let profile = CloudModelProfile(
            id: editingProfileID ?? UUID(),
            name: draftName,
            apiProtocol: draftProtocol,
            baseURL: draftBaseURL,
            apiKey: draftAPIKey,
            modelID: draftModelID
        )

        isTesting = true
        testingMessage = ""
        LocalLLMService.shared.testConnection(profile: profile) { success, message in
            isTesting = false
            testingMessage = message
            presentToast(success ? "连接成功" : "连接失败")
        }
    }

    private func presentToast(_ text: String) {
        toastMessage = text
        withAnimation(.easeInOut(duration: 0.2)) {
            showToast = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeInOut(duration: 0.2)) {
                showToast = false
            }
        }
    }
}
