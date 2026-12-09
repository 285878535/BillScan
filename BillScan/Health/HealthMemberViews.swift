import SwiftUI
import SwiftData

struct HealthMemberListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \HealthMember.createdAt) private var members: [HealthMember]
    @State private var editingMember: HealthMember?
    @State private var showAdd = false
    @State private var error: String?

    var body: some View {
        List {
            if members.isEmpty {
                Section {
                    Text("添加家人后，可以按就诊人分别管理病历、药方、过敏史与慢病记录。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(members) { member in
                        Button {
                            editingMember = member
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(HealthStyle.pale)
                                        .frame(width: 36, height: 36)
                                    Text(String(member.name.prefix(1)))
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(HealthStyle.sage)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(member.name)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(HealthStyle.ink)
                                        if !member.relation.isEmpty {
                                            Text(member.relation)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(HealthStyle.sage)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(HealthStyle.pale, in: Capsule())
                                        }
                                    }
                                    if !member.allergies.isEmpty {
                                        Text("过敏史：\(member.allergies)")
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                            .lineLimit(1)
                                    } else if !member.chronicConditions.isEmpty {
                                        Text("既往/慢病：\(member.chronicConditions)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    } else {
                                        Text("\(member.episodeList.count) 个病症档案")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: deleteMembers)
                } footer: {
                    Text("轻点可编辑健康档案，左滑可删除就诊人。删除成员不会删除已保存的病历资料。")
                }
            }
        }
        .navigationTitle("家庭成员")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加就诊人")
            }
        }
        .sheet(isPresented: $showAdd) {
            HealthMemberEditorView(member: nil)
        }
        .sheet(item: $editingMember) { member in
            HealthMemberEditorView(member: member)
        }
        .healthError($error)
        .tint(HealthStyle.sage)
    }

    private func deleteMembers(at offsets: IndexSet) {
        for index in offsets {
            context.delete(members[index])
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }
}

struct HealthMemberEditorView: View {
    var member: HealthMember?
    var onCreated: ((HealthMember) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var relation: String
    @State private var gender: String
    @State private var birthYearText: String
    @State private var bloodType: String
    @State private var allergies: String
    @State private var chronicConditions: String
    @State private var medicalCardNumber: String
    @State private var error: String?

    private let relations = ["本人", "配偶", "父亲", "母亲", "子女", "其他"]
    private let genders = ["", "男", "女"]
    private let bloodTypes = ["", "A", "B", "AB", "O"]

    init(member: HealthMember?, initialName: String = "", onCreated: ((HealthMember) -> Void)? = nil) {
        self.member = member
        self.onCreated = onCreated
        _name = State(initialValue: member?.name ?? initialName)
        _relation = State(initialValue: member?.relation ?? "本人")
        _gender = State(initialValue: member?.gender ?? "")
        _birthYearText = State(initialValue: member?.birthYear.map { "\($0)" } ?? "")
        _bloodType = State(initialValue: member?.bloodType ?? "")
        _allergies = State(initialValue: member?.allergies ?? "")
        _chronicConditions = State(initialValue: member?.chronicConditions ?? "")
        _medicalCardNumber = State(initialValue: member?.medicalCardNumber ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("姓名（必填）", text: $name)
                    Picker("关系", selection: $relation) {
                        ForEach(relations, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("性别", selection: $gender) {
                        Text("未填写").tag("")
                        ForEach(genders.filter { !$0.isEmpty }, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("出生年份（如 1995）", text: $birthYearText)
                        .keyboardType(.numberPad)
                    Picker("血型", selection: $bloodType) {
                        Text("未知").tag("")
                        ForEach(bloodTypes.filter { !$0.isEmpty }, id: \.self) { Text("\($0)型").tag($0) }
                    }
                }

                Section("健康备忘（就诊时快速查看）") {
                    TextField("过敏史（如 青霉素、海鲜）", text: $allergies)
                    TextField("既往/慢性病（如 高血压、鼻炎）", text: $chronicConditions)
                    TextField("医保卡 / 就诊卡号", text: $medicalCardNumber)
                }
            }
            .navigationTitle(member == nil ? "添加就诊人" : "编辑健康档案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if save() {
                            dismiss()
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .healthError($error)
        }
        .tint(HealthStyle.sage)
    }

    private func save() -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedYear = birthYearText.trimmingCharacters(in: .whitespacesAndNewlines)
        var birthYear: Int? = nil
        if !trimmedYear.isEmpty {
            let currentYear = Calendar.current.component(.year, from: Date())
            guard let parsed = Int(trimmedYear), (1900...currentYear).contains(parsed) else {
                error = "请输入合理的出生年份（1900 - \(currentYear)）。"
                return false
            }
            birthYear = parsed
        }
        do {
            if let member {
                member.name = trimmedName
                member.relation = relation
                member.gender = gender
                member.birthYear = birthYear
                member.bloodType = bloodType
                member.allergies = allergies.trimmingCharacters(in: .whitespacesAndNewlines)
                member.chronicConditions = chronicConditions.trimmingCharacters(in: .whitespacesAndNewlines)
                member.medicalCardNumber = medicalCardNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                try context.save()
            } else {
                let created = HealthMember(
                    name: trimmedName,
                    relation: relation,
                    gender: gender,
                    birthYear: birthYear,
                    bloodType: bloodType,
                    allergies: allergies.trimmingCharacters(in: .whitespacesAndNewlines),
                    chronicConditions: chronicConditions.trimmingCharacters(in: .whitespacesAndNewlines),
                    medicalCardNumber: medicalCardNumber.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                context.insert(created)
                try context.save()
                onCreated?(created)
            }
            return true
        } catch {
            context.rollback()
            self.error = error.localizedDescription
            return false
        }
    }
}
