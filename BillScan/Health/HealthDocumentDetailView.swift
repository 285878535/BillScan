import SwiftUI
import SwiftData

struct HealthDocumentDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var document: HealthDocument
    @State private var editing = false
    @State private var editingMedications = false
    @State private var selectedMedicineID: UUID?
    @State private var original = false
    @State private var reminders = false
    @State private var deleting = false
    @State private var reRecognizing = false
    @State private var showFullText = false
    @State private var tab = "识别内容"
    @State private var error: String?
    var body: some View {
        let meds = document.medications
        let hasActiveReminder = meds.contains(where: \.reminderEnabled)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(document.title)
                            .font(.system(size: 30, weight: .bold))
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        if let memberName = document.episode?.member?.name, !memberName.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "person.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(memberName)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(HealthStyle.sage)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(HealthStyle.pale, in: Capsule())
                        }
                    }
                    Text("\(HealthDate.short(document.date)) · \(document.episode?.name ?? "未归档")")
                        .font(.subheadline)
                        .foregroundStyle(HealthStyle.muted)
                }
                if let data = document.images.first, !data.isEmpty {
                    Button { original = true } label: {
                        AsyncThumbnailImage(data: data, maxPixelSize: 900, contentMode: .fill) {
                            Color(hex: "ECEDEE")
                                .overlay { ProgressView() }
                        }
                        .frame(maxWidth: .infinity).frame(height: 215, alignment: .top).clipped()
                        .background(Color(hex: "ECEDEE"))
                        .overlay(alignment: .bottomTrailing) {
                            Label("查看原图 · \(document.images.count)页", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(.caption).padding(9).background(.black.opacity(0.45), in: Capsule()).foregroundStyle(.white).padding(10)
                        }.clipShape(RoundedRectangle(cornerRadius: 20))
                    }.buttonStyle(HealthPressStyle())
                }
                if reRecognizing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在重新识别原图…").font(.subheadline).foregroundStyle(HealthStyle.ink)
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(HealthStyle.pale, in: RoundedRectangle(cornerRadius: 14))
                }
                Picker("查看方式", selection: $tab) { Text("识别内容").tag("识别内容"); Text("原文").tag("原文") }.pickerStyle(.segmented)
                if tab == "原文" {
                    let formattedLines = MedicalFieldExtractor.formattedDisplayLines(from: document.extractedText)
                    if formattedLines.isEmpty {
                        Text("暂无识别文字，可在编辑中手动填写。")
                            .font(.body).foregroundStyle(HealthStyle.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).healthCard()
                    } else {
                        Text(formattedLines.joined(separator: "\n"))
                            .font(.subheadline).lineSpacing(6).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).healthCard()
                    }
                } else if document.kind == .prescription {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack { Text("药品与用法").font(.headline); Spacer(); Button("修改", systemImage: "pencil") { editingMedications = true }.font(.caption) }
                        if meds.isEmpty { Text("尚未添加药品，请核对原图后填写。").font(.subheadline).foregroundStyle(HealthStyle.muted) }
                        ForEach(meds) { medicine in
                            Divider()
                            medicineRowButton(medicine)
                        }
                    }.healthCard()
                    if !document.historical {
                        Button { reminders = true } label: {
                            HStack(spacing: 15) {
                                Image(systemName: "bell").font(.title2)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("用药提醒").font(.headline)
                                    Text(hasActiveReminder ? "已设置 · 点击调整时间" : "核对药方后，按需开启").font(.caption).foregroundStyle(HealthStyle.muted)
                                    if let through = meds.filter(\.reminderEnabled).map({ $0.reminderThrough ?? $0.courseEnd }).min() {
                                        Text("本次安排至 " + HealthDate.short(through)).font(.caption2).foregroundStyle(HealthStyle.muted)
                                    }
                                }
                                Spacer()
                                Image(systemName: hasActiveReminder ? "checkmark.circle.fill" : "chevron.right").foregroundStyle(HealthStyle.sage)
                            }.healthCard()
                        }.buttonStyle(HealthPressStyle())
                    } else { HealthBadge(text: "历史药方 · 提醒已关闭") }
                    HStack {
                        Button("修改识别内容") { editing = true }.frame(maxWidth: .infinity)
                        Button(document.historical ? "恢复为当前药方" : "归入历史药方") { Task { await archive() } }.frame(maxWidth: .infinity)
                    }.font(.subheadline).padding(18).background(Color(hex: "ECEEF0"), in: RoundedRectangle(cornerRadius: 20))
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(document.kind.rawValue).font(.headline)
                            Spacer()
                            if document.recognizedByAI { HealthBadge(text: "智能识别") }
                        }
                        if !document.institution.isEmpty { Label(document.institution, systemImage: "building.2").font(.subheadline) }
                        if !document.department.isEmpty { Label(document.department, systemImage: "stethoscope").font(.subheadline) }
                        if !document.doctorName.isEmpty { Label("\(document.doctorName) 医生", systemImage: "person.badge.shield.checkmark").font(.subheadline) }
                        if !document.diagnosis.isEmpty { Label("诊断：\(document.diagnosis)", systemImage: "waveform.path.ecg").font(.subheadline) }
                        if !document.advice.isEmpty { Label("医嘱：\(document.advice)", systemImage: "text.bubble").font(.subheadline) }
                        if !document.extractedText.isEmpty {
                            Divider()
                            structuredTextBlock(document.extractedText)
                        } else if document.institution.isEmpty && document.diagnosis.isEmpty {
                            Text("暂无文字记录").foregroundStyle(HealthStyle.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).healthCard()

                    if !meds.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack { Text("病历中的用药").font(.headline); Spacer(); Button("修改", systemImage: "pencil") { editingMedications = true }.font(.caption) }
                            ForEach(meds) { medicine in
                                Divider()
                                medicineRowButton(medicine)
                            }
                        }.healthCard()

                        if !document.historical {
                            Button { reminders = true } label: {
                                HStack(spacing: 15) {
                                    Image(systemName: "bell").font(.title2)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("用药提醒").font(.headline)
                                        Text(hasActiveReminder ? "已设置 · 点击调整时间" : "核对用药后，按需开启").font(.caption).foregroundStyle(HealthStyle.muted)
                                    }
                                    Spacer()
                                    Image(systemName: hasActiveReminder ? "checkmark.circle.fill" : "chevron.right").foregroundStyle(HealthStyle.sage)
                                }.healthCard()
                            }.buttonStyle(HealthPressStyle())
                        }
                    }
                }
                if !document.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) { Text("备注").font(.headline); Text(document.notes).textSelection(.enabled) }
                        .frame(maxWidth: .infinity, alignment: .leading).healthCard()
                }
            }.padding(22)
        }.background(HealthStyle.background).foregroundStyle(HealthStyle.ink).navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            Button("编辑") { editing = true }
            Menu {
                ShareLink(item: HealthSummaryExporter.documentSummary(document)) {
                    Label("分享资料摘要", systemImage: "square.and.arrow.up")
                }
                if !document.images.isEmpty {
                    Button("重新识别", systemImage: "arrow.clockwise") {
                        Task { await reRecognizeDocument() }
                    }
                    .disabled(reRecognizing)
                }
                Button("删除资料", systemImage: "trash", role: .destructive) { deleting = true }
            } label: { Image(systemName: "ellipsis") }.accessibilityLabel("资料操作")
        }
        .sheet(isPresented: $editing) { DocumentEditorView(document: document) }
        .sheet(isPresented: $editingMedications) { MedicationsQuickEditorView(document: document) }
        .sheet(item: Binding(
            get: { selectedMedicineID.flatMap { id in document.medications.first(where: { $0.id == id }) } },
            set: { if $0 == nil { selectedMedicineID = nil } }
        )) { medicine in
            MedicationDetailSheet(document: document, medicine: medicine)
        }
        .sheet(isPresented: $reminders) { ReminderSettingsView(document: document) }
        .fullScreenCover(isPresented: $original) { DocumentOriginalView(images: document.images) }
        .confirmationDialog("永久删除这份资料和原图？", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除资料", role: .destructive) {
                let id = document.id
                document.episode?.updatedAt = Date()
                context.delete(document)
                do { try context.save(); Task { await HealthReminders.cancel(documentID: id) }; dismiss() }
                catch { context.rollback(); self.error = error.localizedDescription }
            }
        }.healthError($error)
    }
    private func medicineRowButton(_ medicine: MedicationEntry) -> some View {
        Button {
            selectedMedicineID = medicine.id
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(medicine.name.isEmpty ? "未命名药品" : medicine.name)
                            .font(.headline)
                            .foregroundStyle(HealthStyle.ink)
                        Spacer()
                        if !medicine.isComplete { HealthBadge(text: "用法待确认", warning: true) }
                    }
                    Text(medicine.summary.isEmpty ? "请补充用法" : medicine.summary)
                        .font(.subheadline)
                        .foregroundStyle(HealthStyle.muted)
                    if medicine.days > 0 {
                        Text("\(HealthDate.short(medicine.startDate))起 · \(medicine.days) 天")
                            .font(.caption)
                            .foregroundStyle(HealthStyle.muted)
                    }
                    if !medicine.instructions.isEmpty {
                        Text(medicine.instructions)
                            .font(.caption)
                            .foregroundStyle(HealthStyle.muted)
                            .lineLimit(2)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(HealthStyle.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func structuredTextBlock(_ rawText: String) -> some View {
        let lines = MedicalFieldExtractor.formattedDisplayLines(from: rawText)
        let previewLimit = 5
        let isLong = lines.count > previewLimit
        let visibleLines = (isLong && !showFullText) ? Array(lines.prefix(previewLimit)) : lines

        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(visibleLines.enumerated()), id: \.offset) { _, line in
                if let sepIndex = line.firstIndex(where: { $0 == ":" || $0 == "：" }),
                   line.distance(from: line.startIndex, to: sepIndex) <= 10 {
                    let key = String(line[..<sepIndex]).trimmingCharacters(in: .whitespaces)
                    let value = String(line[line.index(after: sepIndex)...]).trimmingCharacters(in: .whitespaces)
                    HStack(alignment: .top, spacing: 6) {
                        Text(key)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(HealthStyle.muted)
                            .frame(minWidth: 56, alignment: .leading)
                        Text(value)
                            .font(.subheadline)
                            .foregroundStyle(HealthStyle.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(HealthStyle.ink)
                        .textSelection(.enabled)
                }
            }

            if isLong {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showFullText.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(showFullText ? "收起" : "展开全部（共 \(lines.count) 行）")
                            .font(.caption.weight(.semibold))
                        Image(systemName: showFullText ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(HealthStyle.sage)
                    .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func reRecognizeDocument() async {
        guard !document.images.isEmpty else { return }
        reRecognizing = true
        defer { reRecognizing = false }

        var newText = ""
        var newMedicines: [MedicationEntry] = []
        var usedCloud = false
        var filledDate = false

        for (index, data) in document.images.enumerated() {
            do {
                let result = try await HealthOCR.recognizeSmart(data)
                if result.usedCloudAI { usedCloud = true }
                if index == 0 {
                    document.kind = result.kind
                }
                if !filledDate, let visitDate = result.visitDate {
                    document.date = visitDate
                    filledDate = true
                }
                if !result.institution.isEmpty { document.institution = result.institution }
                if !result.department.isEmpty { document.department = result.department }
                if !result.doctorName.isEmpty { document.doctorName = result.doctorName }
                if !result.diagnosis.isEmpty { document.diagnosis = result.diagnosis }
                if !result.advice.isEmpty { document.advice = result.advice }
                newText += (newText.isEmpty ? "" : "\n\n—— 第 \(index + 1) 页 ——\n") + result.text
                newMedicines.append(contentsOf: result.medications)
            } catch {
                self.error = error.localizedDescription
                return
            }
        }

        if !newText.isEmpty { document.extractedText = newText }
        document.recognizedByAI = usedCloud
        if (document.kind == .prescription || document.kind == .record) && !newMedicines.isEmpty {
            document.medications = newMedicines
            await HealthReminders.cancel(documentID: document.id)
        }
        document.episode?.updatedAt = Date()
        do { try context.save() }
        catch { context.rollback(); self.error = error.localizedDescription }
    }

    private func archive() async {
        document.historical.toggle()
        var medications = document.medications
        for i in medications.indices { medications[i].reminderEnabled = false }
        document.medications = medications
        do { try context.save(); await HealthReminders.cancel(documentID: document.id) }
        catch { context.rollback(); self.error = error.localizedDescription }
    }
}

struct DocumentOriginalView: View {
    @Environment(\.dismiss) private var dismiss
    var images: [Data]
    var body: some View {
        NavigationStack {
            TabView {
                ForEach(Array(images.enumerated()), id: \.offset) { _, data in
                    AsyncOriginalPageView(data: data)
                }
            }.tabViewStyle(.page).background(.black)
                .navigationTitle("原始资料 · \(images.count)页").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

private struct AsyncOriginalPageView: View {
    let data: Data
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                ZoomableDocumentImage(image: image)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .task(id: data.count) {
            image = await Task.detached(priority: .userInitiated) {
                UIImage(data: data)
            }.value
        }
    }
}

struct ZoomableDocumentImage: UIViewRepresentable {
    var image: UIImage
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView(); scroll.minimumZoomScale = 1; scroll.maximumZoomScale = 5; scroll.delegate = context.coordinator
        let view = UIImageView(image: image); view.contentMode = .scaleAspectFit; view.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(view); context.coordinator.image = view
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor), view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor), view.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
        return scroll
    }
    func updateUIView(_ uiView: UIScrollView, context: Context) { context.coordinator.image?.image = image }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        var image: UIImageView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }
    }
}

struct MedicationDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    var document: HealthDocument
    @State var medicine: MedicationEntry
    @State private var isEditing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section("药品信息") {
                    row("药品名称", medicine.name.isEmpty ? "未填写" : medicine.name)
                    row("每次用量", medicine.dose.isEmpty ? "待补充" : medicine.dose)
                    row("每日次数", medicine.frequency > 0 ? "每日 \(medicine.frequency) 次" : "待确认 / 非固定频次")
                    if !medicine.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("服用要求")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(medicine.instructions)
                                .font(.body)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("疗程与提醒") {
                    row("开始用药", HealthDate.short(medicine.startDate))
                    row("用药天数", medicine.days > 0 ? "\(medicine.days) 天（至 \(HealthDate.short(medicine.courseEnd))）" : "待补充")
                    row("医嘱核对", medicine.confirmed ? "已核对" : "待核对")
                    row("用药提醒", medicine.reminderEnabled ? "已开启" : "未开启")
                    if medicine.reminderEnabled && !medicine.times.isEmpty {
                        let timeText = medicine.times.sorted().map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }.joined(separator: "、")
                        row("提醒时间", timeText)
                    }
                }
            }
            .navigationTitle("药品详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("编辑") { isEditing = true }
                }
            }
            .navigationDestination(isPresented: $isEditing) {
                MedicationEditorView(medicine: medicine) { updated in
                    medicine = updated
                    Task { await saveSingle(updated) }
                }
            }
            .healthError($error)
        }
        .tint(HealthStyle.sage)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
    }

    private func saveSingle(_ updated: MedicationEntry) async {
        let previous = document.medications
        var list = previous
        if let idx = list.firstIndex(where: { $0.id == updated.id }) {
            list[idx] = updated
        } else {
            list.append(updated)
        }
        let memberName = document.episode?.member?.name
        do {
            try await HealthReminders.schedule(
                documentID: document.id,
                medications: list,
                historical: document.historical,
                memberName: memberName
            )
            document.medications = list
            document.episode?.updatedAt = Date()
            try context.save()
        } catch {
            context.rollback()
            try? await HealthReminders.schedule(
                documentID: document.id,
                medications: previous,
                historical: document.historical,
                memberName: memberName
            )
            self.error = error.localizedDescription
        }
    }
}

struct MedicationsQuickEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    var document: HealthDocument
    @State private var medicines: [MedicationEntry] = []
    @State private var editingMedicineID: UUID?
    @State private var addingNewMedicine = false
    @State private var loaded = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if medicines.isEmpty {
                        Text("暂无药品，点击下方「添加药品」新增。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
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
                                    if !medicine.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(medicine.instructions)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    if !medicine.confirmed {
                                        HealthBadge(text: "待核对", warning: true)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { medicines.remove(atOffsets: $0) }

                    Button {
                        addingNewMedicine = true
                    } label: {
                        Label("添加药品", systemImage: "plus")
                    }
                } header: {
                    Text("药品与用法")
                } footer: {
                    Text("点选任意药品可修改每次用量、每日次数、疗程和服用要求；修改后需重新勾选核对并按需重新开启提醒。")
                }
            }
            .navigationTitle("修改药品与用法")
            .navigationBarTitleDisplayMode(.inline)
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await save() } }.disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
            .task {
                guard !loaded else { return }
                loaded = true
                medicines = document.medications
            }
            .healthError($error)
        }
        .tint(HealthStyle.sage)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let previous = document.medications
        let memberName = document.episode?.member?.name
        do {
            try await HealthReminders.schedule(
                documentID: document.id,
                medications: medicines,
                historical: document.historical,
                memberName: memberName
            )
            document.medications = medicines
            document.episode?.updatedAt = Date()
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            try? await HealthReminders.schedule(
                documentID: document.id,
                medications: previous,
                historical: document.historical,
                memberName: memberName
            )
            self.error = error.localizedDescription
        }
    }
}

struct ReminderSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    var document: HealthDocument
    @State private var medicines: [MedicationEntry] = []
    @State private var saving = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section { Text("提醒时间由你确认，不代表药品推荐服用时间。疗程结束后自动停止。") .font(.subheadline).foregroundStyle(.secondary) }
                if medicines.isEmpty { Section { Text("请先在药方中添加药品并核对用法。") } }
                ForEach($medicines) { $medicine in
                    Section {
                        Toggle(medicine.name.isEmpty ? "未命名药品" : medicine.name, isOn: $medicine.reminderEnabled).disabled(!medicine.isComplete)
                        if !medicine.isComplete { Text("请先编辑药品，补齐用量、次数、天数并确认医嘱。").font(.caption).foregroundStyle(.orange) }
                        if medicine.reminderEnabled {
                            Text("\(medicine.summary) · 原药方疗程 \(medicine.days) 天").font(.caption)
                            if !medicine.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("用法要求：\(medicine.instructions)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if medicine.courseEnd >= Calendar.current.startOfDay(for: Date()) {
                                DatePicker("本次提醒至", selection: Binding(get: { medicine.reminderThrough ?? medicine.courseEnd }, set: { medicine.reminderThrough = $0 }), in: max(Calendar.current.startOfDay(for: Date()), Calendar.current.startOfDay(for: medicine.startDate))...medicine.courseEnd, displayedComponents: .date)
                                Text("仅安排至所选日期。长疗程可分段设置，之后需重新打开药方继续安排；不会修改原药方的疗程。").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(0..<medicine.times.count, id: \.self) { i in
                                DatePicker("第 \(i + 1) 次", selection: Binding(get: {
                                    let minutes = medicine.times.indices.contains(i) ? medicine.times[i] : 8 * 60
                                    return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
                                }, set: { value in
                                    guard medicine.times.indices.contains(i) else { return }
                                    let c = Calendar.current.dateComponents([.hour, .minute], from: value)
                                    medicine.times[i] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                                }), displayedComponents: .hourAndMinute)
                            }
                        }
                    }.onChange(of: medicine.reminderEnabled) { _, enabled in
                        if enabled && medicine.times.count != medicine.frequency {
                            // Editable suggested times are visible before explicit Save; not inferred clinical instructions.
                            medicine.times = (0..<medicine.frequency).map { 8 * 60 + $0 * (12 * 60 / max(1, medicine.frequency - 1)) }
                        }
                    }
                }
                Section { Link("打开系统通知设置", destination: URL(string: UIApplication.openSettingsURLString)!) }
            }.navigationTitle("用药提醒").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                    ToolbarItem(placement: .confirmationAction) { Button("保存") { Task { await save() } }.disabled(saving) }
                }
                .interactiveDismissDisabled(saving)
                .task { medicines = document.medications }
                .healthError($error)
        }.tint(HealthStyle.sage)
    }
    private func save() async {
        saving = true; defer { saving = false }
        let previous = document.medications
        let memberName = document.episode?.member?.name
        do {
            try await HealthReminders.schedule(documentID: document.id, medications: medicines, historical: document.historical, memberName: memberName)
            document.medications = medicines
            try context.save(); dismiss()
        } catch {
            context.rollback()
            try? await HealthReminders.schedule(documentID: document.id, medications: previous, historical: document.historical, memberName: memberName)
            self.error = error.localizedDescription
        }
    }
}
