import SwiftUI
import SwiftData
import PhotosUI
import VisionKit

struct BatchDraftItem: Identifiable {
    enum Status: Equatable {
        case pending
        case recognizing
        case ready
        case failed(String)
    }

    let id = UUID()
    let imageData: Data
    var status: Status = .pending
    var included = true

    var title = "门诊病历"
    var kind: HealthDocumentKind = .record
    var date = Date()
    var memberID: UUID?
    var episodeID: UUID?
    var episodeName = ""
    var episodeCategory: HealthEpisodeCategory = .acute
    var institution = ""
    var department = ""
    var doctorName = ""
    var diagnosis = ""
    var advice = ""
    var extractedText = ""
    var medications: [MedicationEntry] = []
    var recognizedByAI = false
    var fallbackReason: String?
}

struct BatchImportView: View {
    var defaultMember: HealthMember?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \HealthMember.createdAt) private var members: [HealthMember]
    @Query(sort: \HealthEpisode.updatedAt, order: .reverse) private var episodes: [HealthEpisode]

    @State private var items: [BatchDraftItem] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showScanner = false
    @State private var isRecognizing = false
    @State private var recognizingIndex = 0
    @State private var saving = false
    @State private var editingItemID: UUID?
    @State private var error: String?

    private var includedCount: Int {
        items.filter { $0.included }.count
    }

    private var canSave: Bool {
        !isRecognizing && !saving && includedCount > 0
    }

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    emptyView
                } else {
                    listView
                }
            }
            .background(HealthStyle.background.ignoresSafeArea())
            .navigationTitle("批量导入单据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .disabled(saving)
                }
                if !items.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("从相册追加", systemImage: "photo.on.rectangle") { showPhotos = true }
                            Button("继续拍照扫描", systemImage: "camera") { showScanner = true }
                                .disabled(!VNDocumentCameraViewController.isSupported)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .disabled(isRecognizing || saving)
                    }
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 20, matching: .images)
            .sheet(isPresented: $showScanner) {
                HealthScanner { result in
                    showScanner = false
                    switch result {
                    case .success(let pages):
                        appendImages(pages)
                    case .failure(let failure):
                        error = failure.localizedDescription
                    }
                }
            }
            .sheet(item: Binding(
                get: { editingItemID.flatMap { id in items.first(where: { $0.id == id }) } },
                set: { if $0 == nil { editingItemID = nil } }
            )) { item in
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    BatchItemEditorSheet(
                        item: $items[index],
                        members: members,
                        episodes: episodes,
                        onReRecognize: {
                            Task { await reRecognizeItem(id: item.id) }
                        }
                    )
                }
            }
            .onChange(of: photoItems) { _, selected in
                guard !selected.isEmpty else { return }
                Task {
                    var loadedData: [Data] = []
                    for pickerItem in selected {
                        if let raw = try? await pickerItem.loadTransferable(type: Data.self),
                           let prepared = await HealthImageCache.prepareForStorage(raw) {
                            loadedData.append(prepared)
                        }
                    }
                    photoItems = []
                    if !loadedData.isEmpty {
                        appendImages(loadedData)
                    }
                }
            }
            .healthError($error)
        }
        .tint(HealthStyle.sage)
    }

    private var emptyView: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(HealthStyle.pale)
                    .frame(width: 78, height: 78)
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(HealthStyle.sage)
            }

            VStack(spacing: 8) {
                Text("一次导入多份不同日期的病历")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(HealthStyle.ink)
                Text("每张照片会独立识别各自的就诊日期、就诊人、病症与药方，同病自动合并到同一个病症档案。")
                    .font(.subheadline)
                    .foregroundStyle(HealthStyle.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            VStack(spacing: 12) {
                HealthAction(title: "从相册多选照片", icon: "photo.on.rectangle") {
                    showPhotos = true
                }
                if VNDocumentCameraViewController.isSupported {
                    Button {
                        showScanner = true
                    } label: {
                        Label("连续拍照扫描（每页独立）", systemImage: "camera")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .foregroundStyle(HealthStyle.sage)
                            .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(HealthPressStyle())
                }
            }
            .padding(.horizontal, 22)

            Spacer()
        }
    }

    private var listView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isRecognizing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在逐张识别（第 \(min(recognizingIndex + 1, items.count)) / \(items.count) 张）…")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(HealthStyle.ink)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(HealthStyle.pale, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Text("共 \(items.count) 张单据，轻点任意卡片可调整日期或归属病症。")
                        .font(.caption)
                        .foregroundStyle(HealthStyle.muted)
                }

                ForEach(items) { item in
                    batchCard(item)
                }
            }
            .padding(18)
            .padding(.bottom, 88)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                HealthAction(
                    title: saving ? "正在入库…" : "一键保存入库（\(includedCount) 份）",
                    icon: "checkmark.circle.fill"
                ) {
                    saveAll()
                }
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .background(HealthStyle.background.opacity(0.96))
        }
    }

    private func batchCard(_ item: BatchDraftItem) -> some View {
        Button {
            editingItemID = item.id
        } label: {
            HStack(alignment: .top, spacing: 14) {
                AsyncThumbnailImage(data: item.imageData, maxPixelSize: 260, contentMode: .fill) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(hex: "F3F4F6"))
                }
                .frame(width: 60, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(HealthStyle.ink)
                            .lineLimit(1)
                        Spacer()
                        statusBadge(item.status)
                    }

                    HStack(spacing: 6) {
                        HealthBadge(text: item.kind.rawValue)
                        Text(HealthDate.short(item.date))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(HealthStyle.sage)
                        if let memberName = item.memberID.flatMap({ id in members.first(where: { $0.id == id })?.name }) {
                            Text("· \(memberName)")
                                .font(.caption)
                                .foregroundStyle(HealthStyle.muted)
                        }
                    }

                    Text(episodeLabel(for: item))
                        .font(.caption)
                        .foregroundStyle(HealthStyle.muted)
                        .lineLimit(1)

                    if !item.medications.isEmpty {
                        Text("识别到 \(item.medications.count) 种药品（保存后可核对并开启提醒）")
                            .font(.caption2)
                            .foregroundStyle(.teal)
                    } else if let reason = item.fallbackReason {
                        Text("云端超时（\(reason)），已用本机识别")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    }
                }
            }
            .opacity(item.included ? 1 : 0.45)
            .healthCard()
        }
        .buttonStyle(HealthPressStyle())
        .contextMenu {
            Button("重新识别此张", systemImage: "arrow.clockwise") {
                Task { await reRecognizeItem(id: item.id) }
            }
            Button(item.included ? "暂不保存此张" : "恢复保存此张") {
                if let idx = items.firstIndex(where: { $0.id == item.id }) {
                    items[idx].included.toggle()
                }
            }
            Button("移除", role: .destructive) {
                items.removeAll { $0.id == item.id }
            }
        }
    }

    @ViewBuilder
    private func statusBadge(_ status: BatchDraftItem.Status) -> some View {
        switch status {
        case .pending:
            Text("待识别").font(.caption2).foregroundStyle(HealthStyle.muted)
        case .recognizing:
            ProgressView().scaleEffect(0.75)
        case .ready:
            Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .failed:
            Text("手动填写").font(.caption2).foregroundStyle(.orange)
        }
    }

    private func episodeLabel(for item: BatchDraftItem) -> String {
        if let id = item.episodeID, let ep = episodes.first(where: { $0.id == id }) {
            return "归入已有病症：\(ep.name)"
        }
        let name = item.episodeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "归属：待定病症（点击可填写）" : "新建/合并病症：\(name)"
    }

    private func appendImages(_ pages: [Data]) {
        var addedIDs: [UUID] = []
        for data in pages {
            var draft = BatchDraftItem(imageData: data)
            draft.memberID = defaultMember?.id
            addedIDs.append(draft.id)
            items.append(draft)
        }
        Task { await recognizePending(ids: addedIDs) }
    }

    private func reRecognizeItem(id: UUID) async {
        await recognizeSingleItem(id: id)
    }

    private func recognizePending(ids: [UUID]) async {
        isRecognizing = true
        defer { isRecognizing = false }

        for id in ids {
            if let currentIdx = items.firstIndex(where: { $0.id == id }) {
                recognizingIndex = currentIdx
                await recognizeSingleItem(id: id)
            }
        }
    }

    private func recognizeSingleItem(id: UUID) async {
        guard let initialIdx = items.firstIndex(where: { $0.id == id }) else { return }
        items[initialIdx].status = .recognizing
        let data = items[initialIdx].imageData

        do {
            let result = try await HealthOCR.recognizeSmart(data)
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            var updated = items[index]
            updated.kind = result.kind
            updated.title = result.kind.defaultTitle
            if let visitDate = result.visitDate { updated.date = visitDate }
            updated.institution = result.institution
            updated.department = result.department
            updated.doctorName = result.doctorName
            updated.diagnosis = result.diagnosis
            updated.advice = result.advice
            updated.extractedText = result.text
            updated.medications = result.medications
            updated.recognizedByAI = result.usedCloudAI
            updated.fallbackReason = result.cloudFallbackReason
            if let category = result.episodeCategory { updated.episodeCategory = category }

            if !result.patientName.isEmpty,
               let matchedMember = members.first(where: { $0.name == result.patientName }) {
                updated.memberID = matchedMember.id
            }

            if let matchedEpisode = MedicalFieldExtractor.matchExistingEpisode(
                diagnosis: result.diagnosis,
                department: result.department,
                memberID: updated.memberID,
                in: episodes
            ) {
                updated.episodeID = matchedEpisode.id
                updated.episodeName = matchedEpisode.name
            } else if !result.diagnosis.isEmpty {
                updated.episodeID = nil
                updated.episodeName = MedicalFieldExtractor.cleanEpisodeTitle(from: result.diagnosis)
            } else if !result.department.isEmpty {
                updated.episodeID = nil
                updated.episodeName = result.department
            } else if !result.institution.isEmpty {
                updated.episodeID = nil
                updated.episodeName = result.institution
            } else {
                updated.episodeID = nil
                updated.episodeName = "\(HealthDate.short(updated.date)) 就诊"
            }

            updated.status = .ready
            items[index] = updated
        } catch {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].status = .failed(error.localizedDescription)
            if items[index].episodeName.isEmpty {
                items[index].episodeName = "\(HealthDate.short(items[index].date)) 就诊"
            }
        }
    }

    private func saveAll() {
        saving = true
        defer { saving = false }

        var allAvailableEpisodes = episodes

        for item in items where item.included {
            let chosenMember = item.memberID.flatMap { id in members.first(where: { $0.id == id }) }
            let targetEpisode: HealthEpisode

            if let epID = item.episodeID, let existing = allAvailableEpisodes.first(where: { $0.id == epID }) {
                targetEpisode = existing
            } else if let matchedInBatch = MedicalFieldExtractor.matchExistingEpisode(
                diagnosis: item.diagnosis.isEmpty ? item.episodeName : item.diagnosis,
                department: item.department,
                memberID: item.memberID,
                in: allAvailableEpisodes
            ) {
                targetEpisode = matchedInBatch
            } else {
                let fallbackTitle = item.episodeName.trimmingCharacters(in: .whitespacesAndNewlines)
                let created = HealthEpisode(
                    name: fallbackTitle.isEmpty ? "\(HealthDate.short(item.date)) 就诊" : fallbackTitle,
                    member: chosenMember,
                    category: item.episodeCategory
                )
                context.insert(created)
                allAvailableEpisodes.insert(created, at: 0)
                targetEpisode = created
            }

            if targetEpisode.member == nil, let chosenMember {
                targetEpisode.member = chosenMember
            }

            let doc = HealthDocument(title: item.title, kind: item.kind, episode: targetEpisode)
            doc.date = item.date
            doc.institution = item.institution
            doc.department = item.department
            doc.doctorName = item.doctorName
            doc.diagnosis = item.diagnosis
            doc.advice = item.advice
            doc.extractedText = item.extractedText
            doc.recognizedByAI = item.recognizedByAI
            doc.images = [item.imageData]
            doc.medications = (item.kind == .prescription || item.kind == .record) ? item.medications : []
            context.insert(doc)
            targetEpisode.updatedAt = Date()
        }

        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}

private struct BatchItemEditorSheet: View {
    @Binding var item: BatchDraftItem
    let members: [HealthMember]
    let episodes: [HealthEpisode]
    var onReRecognize: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showAddMember = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("保存这张单据", isOn: $item.included)
                    Button {
                        onReRecognize()
                        dismiss()
                    } label: {
                        Label("重新识别这张照片", systemImage: "arrow.clockwise")
                    }
                }

                Section("就诊人与病症") {
                    Picker("就诊人", selection: $item.memberID) {
                        Text("未指定").tag(Optional<UUID>.none)
                        ForEach(members) { member in
                            Text("\(member.name)（\(member.relation)）").tag(Optional(member.id))
                        }
                    }

                    Button {
                        showAddMember = true
                    } label: {
                        Label("新建就诊人", systemImage: "person.badge.plus")
                    }

                    Picker("病症档案", selection: $item.episodeID) {
                        Text("新建/自动合并病症").tag(Optional<UUID>.none)
                        ForEach(episodes) { ep in
                            Text(ep.name).tag(Optional(ep.id))
                        }
                    }

                    if item.episodeID == nil {
                        TextField("病症名称", text: $item.episodeName)
                        Picker("病症类型", selection: $item.episodeCategory) {
                            ForEach(HealthEpisodeCategory.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                }

                Section("单据信息") {
                    Picker("资料类型", selection: $item.kind) {
                        ForEach(HealthDocumentKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("标题", text: $item.title)
                    DatePicker("就诊日期", selection: $item.date, displayedComponents: .date)
                    TextField("医院", text: $item.institution)
                    TextField("科室", text: $item.department)
                    TextField("临床诊断", text: $item.diagnosis)
                }
            }
            .navigationTitle("调整单据信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddMember) {
                HealthMemberEditorView(member: nil) { created in
                    item.memberID = created.id
                }
            }
        }
        .tint(HealthStyle.sage)
    }
}
