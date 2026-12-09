import SwiftUI
import SwiftData
import PhotosUI
import VisionKit

struct DocumentEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \HealthMember.createdAt) private var members: [HealthMember]
    @Query(sort: \HealthEpisode.updatedAt, order: .reverse) private var episodes: [HealthEpisode]
    var episode: HealthEpisode?
    var document: HealthDocument?
    var defaultMember: HealthMember?

    @State private var selectedMemberID: UUID?
    @State private var recognizedPatientName = ""
    @State private var selectedEpisode: UUID?
    @State private var newEpisodeName = ""
    @State private var newEpisodeCategory: HealthEpisodeCategory = .acute
    @State private var title = "门诊病历"
    @State private var kind = HealthDocumentKind.record
    @State private var date = Date()
    @State private var institution = ""
    @State private var department = ""
    @State private var doctorName = ""
    @State private var diagnosis = ""
    @State private var advice = ""
    @State private var notes = ""
    @State private var text = ""
    @State private var textRows: [EditableTextRow] = []
    @State private var editRawTextMode = false
    @State private var recognizedByAI = false
    @State private var images: [Data] = []
    @State private var medicines: [MedicationEntry] = []
    @State private var editingMedicineID: UUID?
    @State private var addingNewMedicine = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var scan = false
    @State private var showPhotos = false
    @State private var showAddMember = false
    @State private var busy = false
    @State private var saving = false
    @State private var loaded = false
    @State private var error: String?
    @State private var discard = false
    @State private var hasAutoFilledDate = false
    @State private var recognitionMessage = ""

    private var filteredEpisodes: [HealthEpisode] {
        guard let selectedMemberID else { return episodes }
        let matched = episodes.filter { $0.member?.id == selectedMemberID }
        return matched.isEmpty ? episodes : matched
    }

    private var valid: Bool {
        let hasTextContent = editRawTextMode
            ? !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : textRows.contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (selectedEpisode != nil || !newEpisodeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) &&
        (!images.isEmpty || hasTextContent || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !diagnosis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || medicines.contains { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    }

    private var recognitionHintFooter: String {
        let modelMgr = ModelManager.shared
        if modelMgr.parsingModeIsAI {
            return "支持多页图片；当前已启用云模型直接识图，失败时自动回退本机识别。"
        }
        if modelMgr.parsingModeIsCoze {
            return "支持多页图片；当前已启用扣子智能体识图，失败时自动回退本机识别。"
        }
        return "支持多页图片；默认本机识别不上传图片，也可在「设置 → 智能识图引擎」中配置云模型。"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !images.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 12) {
                                ForEach(Array(images.enumerated()), id: \.offset) { index, data in
                                    VStack {
                                        AsyncThumbnailImage(data: data, maxPixelSize: 360, contentMode: .fit) {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(Color(hex: "F3F4F6"))
                                                .overlay { ProgressView() }
                                        }
                                        .frame(width: 110, height: 140)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                        Button("移除第 \(index + 1) 页", role: .destructive) { images.remove(at: index) }.font(.caption)
                                    }
                                }
                            }
                        }
                    }
                    HStack(spacing: 12) {
                        Menu {
                            Button("拍照扫描", systemImage: "camera") { scan = true }
                                .disabled(!VNDocumentCameraViewController.isSupported)
                            Button("从相册选择", systemImage: "photo") { showPhotos = true }
                        } label: {
                            Label(images.isEmpty ? "添加图片" : "继续添加图片", systemImage: "plus")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                        }
                        .disabled(busy || saving)
                        .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 12, matching: .images)

                        if !images.isEmpty {
                            Button {
                                Task { await reRecognizeExistingImages() }
                            } label: {
                                Label("重新识别", systemImage: "arrow.clockwise")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.borderless)
                            .disabled(busy || saving)
                        }
                    }
                    if busy {
                        HStack {
                            ProgressView()
                            Text(ModelManager.shared.parsingModeIsAI ? "正在使用云模型识图…" : "正在识别资料…")
                        }
                    }
                    if !recognitionMessage.isEmpty { Text(recognitionMessage).font(.caption).foregroundStyle(.secondary) }
                } header: { Text("原始资料") } footer: { Text(recognitionHintFooter) }

                Section("就诊人与病症") {
                    Picker("就诊人", selection: $selectedMemberID) {
                        Text("未指定").tag(Optional<UUID>.none)
                        ForEach(members) { member in
                            Text("\(member.name)（\(member.relation)）").tag(Optional(member.id))
                        }
                    }

                    Button {
                        showAddMember = true
                    } label: {
                        let suggested = recognizedPatientName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let needsCreate = !suggested.isEmpty && !members.contains(where: { $0.name == suggested })
                        Label(needsCreate ? "新建就诊人「\(suggested)」" : "新建就诊人", systemImage: "person.badge.plus")
                    }

                    Picker("病症档案", selection: $selectedEpisode) {
                        Text("新建病症档案").tag(Optional<UUID>.none)
                        ForEach(filteredEpisodes) { item in
                            Text(item.name).tag(Optional(item.id))
                        }
                    }
                    if selectedEpisode == nil {
                        TextField("病症名称，例如：这次感冒 / 高血压", text: $newEpisodeName).accessibilityIdentifier("episodeName")
                        Picker("病症类型", selection: $newEpisodeCategory) {
                            ForEach(HealthEpisodeCategory.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                }

                Section("资料信息") {
                    Picker("资料类型", selection: $kind) {
                        ForEach(HealthDocumentKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("资料标题", text: $title).accessibilityIdentifier("documentTitle")
                    DatePicker("就诊日期", selection: $date, displayedComponents: .date)
                    TextField("医院 / 就诊机构（选填）", text: $institution)
                    TextField("科室（选填）", text: $department)
                    TextField("医生姓名（选填）", text: $doctorName)
                    TextField("临床诊断（选填）", text: $diagnosis)
                    TextField("医嘱 / 复查建议（选填）", text: $advice, axis: .vertical).lineLimit(2...4)
                }

                if kind == .prescription || kind == .record || !medicines.isEmpty {
                    Section {
                        ForEach(medicines) { medicine in
                            Button {
                                editingMedicineID = medicine.id
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(medicine.name.isEmpty ? "填写药品名称" : medicine.name)
                                            .foregroundStyle(HealthStyle.ink)
                                        Text(medicine.summary.isEmpty ? "补充用量和频次" : medicine.summary)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if !medicine.confirmed { HealthBadge(text: "待核对", warning: true) }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }.onDelete { medicines.remove(atOffsets: $0) }
                        Button {
                            addingNewMedicine = true
                        } label: { Label("添加药品", systemImage: "plus") }
                    } header: { Text("药品与用法") } footer: { Text("识别可能遗漏或出错。用量、频次和疗程请逐项核对原药方，缺失信息不会根据药名推断。") }
                }
                Section {
                    if editRawTextMode {
                        TextEditor(text: $text)
                            .frame(minHeight: 160)
                            .accessibilityLabel("识别原文")
                            .accessibilityIdentifier("documentText")
                    } else {
                        if textRows.isEmpty {
                            Text("暂无识别内容，可点下方「添加一行」手动补充。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach($textRows) { $row in
                                HStack(alignment: .top, spacing: 10) {
                                    TextField("项目", text: $row.key)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(HealthStyle.muted)
                                        .frame(width: 78, alignment: .leading)
                                    TextField("内容", text: $row.value, axis: .vertical)
                                        .font(.subheadline)
                                        .foregroundStyle(HealthStyle.ink)
                                        .lineLimit(1...6)
                                }
                                .padding(.vertical, 2)
                            }
                            .onDelete { textRows.remove(atOffsets: $0) }
                        }
                        Button {
                            textRows.append(EditableTextRow(key: "", value: ""))
                        } label: {
                            Label("添加一行", systemImage: "plus")
                        }
                    }
                } header: {
                    HStack {
                        Text(editRawTextMode ? "识别原文（纯文本）" : "识别明细 · 可逐项编辑")
                        Spacer()
                        Button(editRawTextMode ? "切换表单" : "纯文本") {
                            if editRawTextMode {
                                textRows = EditableTextRow.parse(from: text)
                            } else {
                                text = EditableTextRow.serialize(textRows)
                            }
                            editRawTextMode.toggle()
                        }
                        .font(.caption.weight(.medium))
                        .textCase(nil)
                    }
                } footer: {
                    Text(editRawTextMode ? "纯文本模式便于整段复制或粘贴。" : "每行可单独修改字段名和内容，左滑可删除多余识别行。")
                }
                Section("备注") { TextField("记录症状、复诊安排等", text: $notes, axis: .vertical).lineLimit(3...6) }
            }
            .navigationTitle(document == nil ? "添加资料" : "编辑资料").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { discard = true }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button { Task { await save() } } label: { if saving { ProgressView() } else { Text("保存") } }.disabled(!valid || busy || saving) }
            }
            .interactiveDismissDisabled()
            .confirmationDialog("放弃本次未保存的修改？", isPresented: $discard, titleVisibility: .visible) { Button("放弃修改", role: .destructive) { dismiss() } }
            .sheet(isPresented: $scan) {
                HealthScanner { result in
                    scan = false
                    switch result {
                    case .success(let pages): Task { await importPages(pages) }
                    case .failure(let failure): error = failure.localizedDescription
                    }
                }
            }
            .sheet(isPresented: $showAddMember) {
                HealthMemberEditorView(member: nil, initialName: recognizedPatientName) { created in
                    selectedMemberID = created.id
                }
            }
            .navigationDestination(item: $editingMedicineID) { medID in
                if let existing = medicines.first(where: { $0.id == medID }) {
                    MedicationEditorView(medicine: existing) { updated in
                        if let idx = medicines.firstIndex(where: { $0.id == updated.id }) {
                            medicines[idx] = updated
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $addingNewMedicine) {
                MedicationEditorView(medicine: MedicationEntry()) { created in
                    medicines.append(created)
                }
            }
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    busy = true
                    var data: [Data] = []
                    do {
                        for item in items { if let value = try await item.loadTransferable(type: Data.self) { data.append(value) } }
                        busy = false
                        await importPages(data)
                        photoItems = []
                    } catch { busy = false; self.error = error.localizedDescription }
                }
            }
            .onChange(of: kind) { _, newKind in
                let defaults = Set(HealthDocumentKind.allCases.map(\.defaultTitle))
                if defaults.contains(title) { title = newKind.defaultTitle }
            }
            .task { load() }
            .healthError($error)
        }.tint(HealthStyle.sage)
    }

    private func load() {
        guard !loaded else { return }; loaded = true
        selectedEpisode = episode?.id ?? document?.episode?.id
        selectedMemberID = episode?.member?.id ?? document?.episode?.member?.id ?? defaultMember?.id
        guard let document else { return }
        title = document.title; kind = document.kind; date = document.date
        institution = document.institution; department = document.department
        doctorName = document.doctorName; diagnosis = document.diagnosis
        advice = document.advice; notes = document.notes; text = document.extractedText
        textRows = EditableTextRow.parse(from: document.extractedText)
        recognizedByAI = document.recognizedByAI
        images = document.images; medicines = document.medications
    }

    private func reRecognizeExistingImages() async {
        guard !images.isEmpty else { return }
        let existingPages = images
        busy = true
        defer { busy = false }

        var newText = ""
        var newMedicines: [MedicationEntry] = []
        var failures = 0
        var usedCloud = false
        var fallbackReason: String? = nil
        var filledDate = false

        for (index, data) in existingPages.enumerated() {
            do {
                let result = try await HealthOCR.recognizeSmart(data)
                if result.usedCloudAI { usedCloud = true; recognizedByAI = true }
                if let reason = result.cloudFallbackReason, fallbackReason == nil { fallbackReason = reason }
                if index == 0 {
                    kind = result.kind
                    if Set(HealthDocumentKind.allCases.map(\.defaultTitle)).contains(title) || title.isEmpty {
                        title = result.kind.defaultTitle
                    }
                }
                if !filledDate, let recognizedDate = result.visitDate {
                    date = recognizedDate
                    hasAutoFilledDate = true
                    filledDate = true
                }
                if !result.institution.isEmpty { institution = result.institution }
                if !result.department.isEmpty { department = result.department }
                if !result.doctorName.isEmpty { doctorName = result.doctorName }
                if !result.diagnosis.isEmpty { diagnosis = result.diagnosis }
                if !result.advice.isEmpty { advice = result.advice }
                if let inferredCategory = result.episodeCategory, selectedEpisode == nil {
                    newEpisodeCategory = inferredCategory
                }
                if !result.patientName.isEmpty {
                    recognizedPatientName = result.patientName
                    if let matched = members.first(where: { $0.name == result.patientName }) {
                        selectedMemberID = matched.id
                    }
                }
                if selectedEpisode == nil {
                    if let matchedEpisode = MedicalFieldExtractor.matchExistingEpisode(
                        diagnosis: result.diagnosis,
                        department: result.department,
                        memberID: selectedMemberID,
                        in: episodes
                    ) {
                        selectedEpisode = matchedEpisode.id
                    } else if !result.diagnosis.isEmpty {
                        newEpisodeName = MedicalFieldExtractor.cleanEpisodeTitle(from: result.diagnosis)
                    } else if !result.department.isEmpty {
                        newEpisodeName = result.department
                    }
                }
                newText += (newText.isEmpty ? "" : "\n\n—— 第 \(index + 1) 页 ——\n") + result.text
                newMedicines.append(contentsOf: result.medications)
            } catch {
                failures += 1
            }
        }

        if !newText.isEmpty {
            text = newText
            textRows = EditableTextRow.parse(from: newText)
        }
        if !newMedicines.isEmpty { medicines = newMedicines }

        if failures == 0 {
            if usedCloud {
                recognitionMessage = "已通过智能识图重新识别并回填信息，请核对后保存。"
            } else if let fallbackReason {
                recognitionMessage = "云端识图未成功（\(fallbackReason)），已自动切换本机重新识别。"
            } else {
                recognitionMessage = "已通过本机重新识别并回填信息，请核对后保存。"
            }
        } else {
            recognitionMessage = "重新识别时有 \(failures) 页失败，其余结果已更新。"
        }
    }

    private func importPages(_ pages: [Data]) async {
        busy = true
        defer { busy = false }
        var failures = 0
        var usedCloud = false
        var fallbackReason: String? = nil
        for rawData in pages {
            guard let data = await HealthImageCache.prepareForStorage(rawData) else { failures += 1; continue }
            images.append(data)
            do {
                let result = try await HealthOCR.recognizeSmart(data)
                if result.usedCloudAI { usedCloud = true; recognizedByAI = true }
                if let reason = result.cloudFallbackReason, fallbackReason == nil { fallbackReason = reason }
                if text.isEmpty {
                    kind = result.kind
                    if Set(HealthDocumentKind.allCases.map(\.defaultTitle)).contains(title) {
                        title = result.kind.defaultTitle
                    }
                }
                if !hasAutoFilledDate, document == nil, let recognizedDate = result.visitDate {
                    date = recognizedDate
                    hasAutoFilledDate = true
                }
                if selectedEpisode == nil, let inferredCategory = result.episodeCategory {
                    newEpisodeCategory = inferredCategory
                }
                if institution.isEmpty && !result.institution.isEmpty { institution = result.institution }
                if department.isEmpty && !result.department.isEmpty { department = result.department }
                if doctorName.isEmpty && !result.doctorName.isEmpty { doctorName = result.doctorName }
                if diagnosis.isEmpty && !result.diagnosis.isEmpty { diagnosis = result.diagnosis }
                if advice.isEmpty && !result.advice.isEmpty { advice = result.advice }
                if !result.patientName.isEmpty {
                    recognizedPatientName = result.patientName
                    if selectedMemberID == nil,
                       let matched = members.first(where: { $0.name == result.patientName }) {
                        selectedMemberID = matched.id
                    }
                }
                if selectedEpisode == nil {
                    if let matchedEpisode = MedicalFieldExtractor.matchExistingEpisode(
                        diagnosis: result.diagnosis,
                        department: result.department,
                        memberID: selectedMemberID,
                        in: episodes
                    ) {
                        selectedEpisode = matchedEpisode.id
                    } else if newEpisodeName.isEmpty {
                        if !result.diagnosis.isEmpty {
                            newEpisodeName = MedicalFieldExtractor.cleanEpisodeTitle(from: result.diagnosis)
                        } else if !result.department.isEmpty {
                            newEpisodeName = result.department
                        }
                    }
                }
                text += (text.isEmpty ? "" : "\n\n—— 第 \(images.count) 页 ——\n") + result.text
                textRows = EditableTextRow.parse(from: text)
                medicines.append(contentsOf: result.medications)
            } catch { failures += 1 }
        }
        if failures == 0 {
            if usedCloud {
                recognitionMessage = "已通过智能识图自动回填信息并保留原图，请核对后保存。"
            } else if let fallbackReason {
                recognitionMessage = "云端识图未成功（\(fallbackReason)），已自动切换本机识别并回填字段。"
            } else {
                recognitionMessage = "已通过本机识别自动回填信息并保留原图，请核对后保存。"
            }
        } else {
            recognitionMessage = "\(failures) 页未能完成识别；可读原图已保留，请手动补充。"
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let target = document ?? HealthDocument(title: title, kind: kind)
        let targetID = target.id
        let previousMedicines = target.medications
        let previousHistorical = target.historical
        if kind != .prescription && kind != .record && medicines.isEmpty { medicines = [] }
        let chosenMemberName = selectedMemberID.flatMap { id in members.first(where: { $0.id == id })?.name }
        do {
            try await HealthReminders.schedule(documentID: targetID, medications: medicines, historical: target.historical, memberName: chosenMemberName)
            let chosenMember = selectedMemberID.flatMap { id in members.first(where: { $0.id == id }) }
            let targetEpisode: HealthEpisode
            if let selectedEpisode, let existing = episodes.first(where: { $0.id == selectedEpisode }) {
                targetEpisode = existing
                if targetEpisode.member == nil, let chosenMember {
                    targetEpisode.member = chosenMember
                }
            } else {
                targetEpisode = HealthEpisode(
                    name: newEpisodeName.trimmingCharacters(in: .whitespacesAndNewlines),
                    member: chosenMember,
                    category: newEpisodeCategory
                )
                context.insert(targetEpisode)
            }
            if document == nil { context.insert(target) }
            target.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            target.kind = kind; target.date = date
            target.institution = institution.trimmingCharacters(in: .whitespacesAndNewlines)
            target.department = department.trimmingCharacters(in: .whitespacesAndNewlines)
            target.doctorName = doctorName.trimmingCharacters(in: .whitespacesAndNewlines)
            target.diagnosis = diagnosis.trimmingCharacters(in: .whitespacesAndNewlines)
            target.advice = advice.trimmingCharacters(in: .whitespacesAndNewlines)
            target.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalExtractedText = editRawTextMode ? text : EditableTextRow.serialize(textRows)
            target.extractedText = finalExtractedText; target.recognizedByAI = recognizedByAI
            target.images = images; target.medications = medicines
            target.episode = targetEpisode; targetEpisode.updatedAt = Date()
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            if document != nil { try? await HealthReminders.schedule(documentID: targetID, medications: previousMedicines, historical: previousHistorical, memberName: chosenMemberName) }
            else { await HealthReminders.cancel(documentID: targetID) }
            self.error = error.localizedDescription
        }
    }
}

struct EditableTextRow: Identifiable, Equatable {
    let id = UUID()
    var key: String
    var value: String

    static func parse(from rawText: String) -> [EditableTextRow] {
        let lines = MedicalFieldExtractor.formattedDisplayLines(from: rawText)
        return lines.map { line in
            if let sepIndex = line.firstIndex(where: { $0 == ":" || $0 == "：" }),
               line.distance(from: line.startIndex, to: sepIndex) <= 10 {
                let k = String(line[..<sepIndex]).trimmingCharacters(in: .whitespaces)
                let v = String(line[line.index(after: sepIndex)...]).trimmingCharacters(in: .whitespaces)
                return EditableTextRow(key: k, value: v)
            }
            return EditableTextRow(key: "", value: line)
        }
    }

    static func serialize(_ rows: [EditableTextRow]) -> String {
        rows.compactMap { row -> String? in
            let k = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let v = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if k.isEmpty && v.isEmpty { return nil }
            if k.isEmpty { return v }
            if v.isEmpty { return k }
            return "\(k): \(v)"
        }.joined(separator: "\n")
    }
}

struct MedicationEditorView: View {
    var onSave: (MedicationEntry) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MedicationEntry
    @State private var daysText: String
    @State private var didSave = false

    init(medicine: MedicationEntry, onSave: @escaping (MedicationEntry) -> Void) {
        self.onSave = onSave
        self._draft = State(initialValue: medicine)
        self._daysText = State(initialValue: medicine.days > 0 ? "\(medicine.days)" : "")
    }

    var body: some View {
        Form {
            Section("药品信息") {
                TextField("药品名称", text: $draft.name)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                TextField("每次用量，例如：1片", text: $draft.dose)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                Picker("每日次数", selection: $draft.frequency) {
                    Text("待确认 / 非固定频次").tag(0)
                    ForEach(1...6, id: \.self) { Text("每日 \($0) 次").tag($0) }
                }
                TextField("原药方服用要求，例如：饭后", text: $draft.instructions)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
            }
            Section("疗程") {
                DatePicker("开始用药", selection: $draft.startDate, displayedComponents: .date)
                HStack {
                    Text("用药天数")
                    Spacer()
                    TextField("待补充", text: $daysText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
            }
            Section {
                Toggle("我已按原药方核对以上信息", isOn: $draft.confirmed)
            } footer: { Text("按需服用、每隔若干小时等特殊用法，请保留原始医嘱。固定时刻提醒仅支持确认后的每日用药计划。") }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("药品用法").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        commit()
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: draft.name) { _, _ in invalidateIfNeeded() }
            .onChange(of: draft.dose) { _, _ in invalidateIfNeeded() }
            .onChange(of: draft.frequency) { _, _ in
                invalidateIfNeeded()
                if !draft.times.isEmpty { draft.times = [] }
            }
            .onChange(of: daysText) { _, newValue in
                let digits = newValue.filter(\.isNumber)
                if digits != newValue { daysText = digits }
                let parsed = Int(digits) ?? 0
                if draft.days != parsed {
                    draft.days = parsed
                    invalidateIfNeeded()
                }
            }
            .onChange(of: draft.instructions) { _, _ in invalidateIfNeeded() }
            .onChange(of: draft.startDate) { _, _ in invalidateIfNeeded() }
    }

    private func invalidateIfNeeded() {
        if draft.confirmed { draft.confirmed = false }
        if draft.reminderEnabled { draft.reminderEnabled = false }
        if draft.reminderThrough != nil { draft.reminderThrough = nil }
    }

    private func commit() {
        guard !didSave else { return }
        didSave = true
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.dose = draft.dose.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.instructions = draft.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.days = Int(daysText.filter(\.isNumber)) ?? draft.days
        onSave(draft)
    }
}

struct HealthScanner: UIViewControllerRepresentable {
    var completion: (Result<[Data], Error>) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController(); controller.delegate = context.coordinator; return controller
    }
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) { }
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: HealthScanner
        init(_ parent: HealthScanner) { self.parent = parent }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let data = (0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.92) }
            parent.completion(.success(data))
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.dismiss() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.completion(.failure(error)) }
    }
}
