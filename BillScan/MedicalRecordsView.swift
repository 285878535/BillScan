import SwiftUI
import SwiftData
import UIKit

struct MedicalHomeView: View {
    @Binding var showTabBar: Bool
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Member.createdAt) private var members: [Member]
    @Query(sort: \MedicalCase.updatedAt, order: .reverse) private var cases: [MedicalCase]
    @Query(sort: \MedicalVisit.visitDate, order: .reverse) private var visits: [MedicalVisit]
    @Query(sort: \Receipt.date, order: .reverse) private var receipts: [Receipt]

    @State private var selectedMemberID: UUID?
    @State private var selectedStatus: MedicalCaseStatus?
    @State private var showNewCaseSheet = false
    @State private var showMemberEditor = false
    @State private var editingMember: Member?
    @State private var showCaptureSheet = false
    @State private var showUnfiledSheet = false

    private var selectedMember: Member? {
        guard let selectedMemberID else { return nil }
        return members.first(where: { $0.id == selectedMemberID })
    }

    private var filteredCases: [MedicalCase] {
        cases.filter { item in
            if let selectedMemberID, item.memberID != selectedMemberID {
                return false
            }
            if let selectedStatus, item.status != selectedStatus {
                return false
            }
            return true
        }
    }

    private var unfiledMedicalReceipts: [Receipt] {
        receipts.filter { receipt in
            guard receipt.type == .medical else { return false }
            guard receipt.caseID == nil && receipt.visitID == nil else { return false }
            if let selectedMemberID {
                return receipt.memberID == selectedMemberID
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerSection
                    memberBar
                    if let member = selectedMember {
                        memberHealthCard(member)
                    }
                    statusFilterBar
                    if !unfiledMedicalReceipts.isEmpty {
                        unfiledBanner
                    }
                    casesSection
                }
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .background(AppTheme.bgSecondary.ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showNewCaseSheet) {
                MedicalCaseEditorSheet(medicalCase: nil, defaultMemberID: selectedMemberID)
            }
            .sheet(isPresented: $showMemberEditor) {
                MemberProfileEditorSheet(member: editingMember)
            }
            .sheet(isPresented: $showCaptureSheet) {
                CaptureReceiptView(
                    showTabBar: $showTabBar,
                    initialMemberID: selectedMemberID
                )
            }
            .sheet(isPresented: $showUnfiledSheet) {
                UnfiledMedicalReceiptsSheet(receipts: unfiledMedicalReceipts)
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("家庭病历")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundColor(AppTheme.textPrimary)
                Text("按就诊人与疾病整理病历、药方与检查单")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textSecondary)
            }

            Spacer()

            HStack(spacing: 10) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showNewCaseSheet = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(AppTheme.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(AppTheme.bgPrimary)
                        .clipShape(Circle())
                        .shadow(color: .black.opacity(0.05), radius: 6, x: 0, y: 2)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    showCaptureSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("拍单据")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppTheme.brandPrimary)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.brandPrimary.opacity(0.3), radius: 8, x: 0, y: 3)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var memberBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                memberPill(title: "全部成员", subtitle: nil, isSelected: selectedMemberID == nil) {
                    selectedMemberID = nil
                }

                ForEach(members) { member in
                    memberPill(
                        title: member.name,
                        subtitle: member.relation.isEmpty ? nil : member.relation,
                        isSelected: selectedMemberID == member.id
                    ) {
                        selectedMemberID = member.id
                    }
                }

                Button {
                    editingMember = nil
                    showMemberEditor = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("就诊人")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundColor(AppTheme.brandPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(AppTheme.brandPrimary.opacity(0.1))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func memberPill(title: String, subtitle: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                if let subtitle, subtitle != title {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .opacity(isSelected ? 0.85 : 0.7)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? AppTheme.brandPrimary : AppTheme.bgPrimary)
            .foregroundColor(isSelected ? .white : AppTheme.textPrimary)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(isSelected ? 0.08 : 0.03), radius: 4, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func memberHealthCard(_ member: Member) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(AppTheme.brandPrimary.opacity(0.14))
                            .frame(width: 40, height: 40)
                        Text(String(member.name.prefix(1)))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(AppTheme.brandPrimary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(member.name)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(AppTheme.textPrimary)
                            if !member.relation.isEmpty {
                                Text(member.relation)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.brandPrimary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.brandPrimary.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }

                        let meta = [member.gender, member.ageText, member.bloodType.isEmpty ? nil : "\(member.bloodType)型"]
                            .compactMap { $0 }
                            .filter { !$0.isEmpty }
                        if !meta.isEmpty {
                            Text(meta.joined(separator: " · "))
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.textSecondary)
                        }
                    }
                }

                Spacer()

                Button("编辑档案") {
                    editingMember = member
                    showMemberEditor = true
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppTheme.brandPrimary)
            }

            if !member.allergies.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                        .padding(.top, 2)
                    Text("过敏史：\(member.allergies)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.red)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08))
                .cornerRadius(10)
            }

            if !member.chronicConditions.isEmpty {
                Label("既往/慢性病：\(member.chronicConditions)", systemImage: "heart.text.square")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textSecondary)
            }

            if !member.medicalCardNumber.isEmpty {
                Label("医保/就诊卡：\(member.medicalCardNumber)", systemImage: "creditcard")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textSecondary)
            }
        }
        .padding(16)
        .modernCardStyle()
        .padding(.horizontal, 16)
    }

    private var statusFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                statusChip(title: "全部病历", isSelected: selectedStatus == nil) {
                    selectedStatus = nil
                }
                ForEach(MedicalCaseStatus.allCases) { status in
                    statusChip(title: status.rawValue, isSelected: selectedStatus == status) {
                        selectedStatus = status
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func statusChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? AppTheme.textPrimary : AppTheme.bgPrimary)
                .foregroundColor(isSelected ? AppTheme.bgPrimary : AppTheme.textSecondary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var unfiledBanner: some View {
        Button {
            showUnfiledSheet = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(AppTheme.brandPrimary.opacity(0.14))
                        .frame(width: 36, height: 36)
                    Image(systemName: "tray.full.fill")
                        .font(.system(size: 16))
                        .foregroundColor(AppTheme.brandPrimary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("有 \(unfiledMedicalReceipts.count) 张医疗单据尚未归入病历本")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.textPrimary)
                    Text("点此快速归类到对应就诊人与疾病")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.textDisabled)
            }
            .padding(14)
            .modernCardStyle()
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    private var casesSection: some View {
        Group {
            if filteredCases.isEmpty {
                emptyStateCard
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(filteredCases) { item in
                        NavigationLink(destination: MedicalCaseDetailView(medicalCase: item, showTabBar: $showTabBar)) {
                            MedicalCaseCard(
                                medicalCase: item,
                                memberName: members.first(where: { $0.id == item.memberID })?.name,
                                visits: visits.filter { $0.caseID == item.id },
                                receiptCount: receipts.filter { $0.caseID == item.id }.count
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.brandPrimary, AppTheme.brandPrimary.opacity(0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)
                    .shadow(color: AppTheme.brandPrimary.opacity(0.3), radius: 12, x: 0, y: 6)

                Image(systemName: "cross.case.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(spacing: 6) {
                Text("还没有病历本")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(AppTheme.textPrimary)
                Text("拍下病历、处方或化验单，按家人和疾病自动归档，每次看病开的药和复查记录一目了然。")
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }

            HStack(spacing: 8) {
                ForEach(["门诊病历", "处方药方", "检验单", "检查报告"], id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.brandPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(AppTheme.brandPrimary.opacity(0.1))
                        .clipShape(Capsule())
                }
            }

            VStack(spacing: 10) {
                PrimaryButton(title: "拍摄单据自动建档") {
                    showCaptureSheet = true
                }

                Button("手动新建病历本") {
                    showNewCaseSheet = true
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(AppTheme.brandPrimary)
                .padding(.vertical, 8)
            }
        }
        .padding(24)
        .modernCardStyle()
        .padding(.horizontal, 16)
    }
}

// MARK: - 病历本卡片

private struct MedicalCaseCard: View {
    let medicalCase: MedicalCase
    let memberName: String?
    let visits: [MedicalVisit]
    let receiptCount: Int

    private var latestVisit: MedicalVisit? {
        visits.sorted { $0.visitDate > $1.visitDate }.first
    }

    private var recentDrugs: [String] {
        var names: [String] = []
        for visit in visits.sorted(by: { $0.visitDate > $1.visitDate }) {
            for item in visit.prescriptions where !item.name.isEmpty {
                if !names.contains(item.name) {
                    names.append(item.name)
                }
                if names.count >= 3 { return names }
            }
        }
        return names
    }

    private var statusColor: Color {
        switch medicalCase.status {
        case .active: return AppTheme.brandPrimary
        case .followUp: return .blue
        case .recovered: return .green
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(medicalCase.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(AppTheme.textPrimary)

                    HStack(spacing: 6) {
                        if let memberName {
                            Label(memberName, systemImage: "person.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(AppTheme.textSecondary)
                        }
                        Text(medicalCase.category.rawValue)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(AppTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(AppTheme.bgSecondary)
                            .clipShape(Capsule())
                    }
                }

                Spacer()

                Text(medicalCase.status.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(statusColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(statusColor.opacity(0.12))
                    .clipShape(Capsule())
            }

            if let latest = latestVisit {
                HStack(spacing: 6) {
                    Image(systemName: "building.2")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textDisabled)
                    let place = [latest.hospital, latest.department].filter { !$0.isEmpty }.joined(separator: " · ")
                    Text(place.isEmpty ? latest.visitType.rawValue : place)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Text(latest.visitDate.formatted(.dateTime.year().month().day()))
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textDisabled)
                }
            }

            if !recentDrugs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(recentDrugs, id: \.self) { drug in
                            HStack(spacing: 4) {
                                Image(systemName: "pills.fill")
                                    .font(.system(size: 10))
                                Text(drug)
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundColor(.teal)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.teal.opacity(0.1))
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            Divider()

            HStack {
                Label("\(visits.count) 次就诊", systemImage: "stethoscope")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.textSecondary)

                Spacer()

                Label("\(receiptCount) 份单据", systemImage: "doc.text")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.textSecondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.textDisabled)
            }
        }
        .padding(16)
        .modernCardStyle()
    }
}

// MARK: - 病历本详情（就诊时间轴）

struct MedicalCaseDetailView: View {
    @Bindable var medicalCase: MedicalCase
    @Binding var showTabBar: Bool
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Member.createdAt) private var members: [Member]
    @Query(sort: \MedicalVisit.visitDate, order: .reverse) private var allVisits: [MedicalVisit]
    @Query(sort: \Receipt.date, order: .reverse) private var allReceipts: [Receipt]

    @State private var showEditCase = false
    @State private var showAddVisit = false
    @State private var showCaptureSheet = false
    @State private var showDeleteConfirm = false

    private var caseVisits: [MedicalVisit] {
        allVisits.filter { $0.caseID == medicalCase.id }
    }

    private var caseReceipts: [Receipt] {
        allReceipts.filter { $0.caseID == medicalCase.id }
    }

    private var memberName: String {
        members.first(where: { $0.id == medicalCase.memberID })?.name ?? "未指定就诊人"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryCard
                actionButtons
                timelineSection
            }
            .padding(16)
        }
        .background(AppTheme.bgSecondary.ignoresSafeArea())
        .navigationTitle(medicalCase.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showEditCase = true
                    } label: {
                        Label("编辑病历本", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除病历本", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18))
                }
            }
        }
        .sheet(isPresented: $showEditCase) {
            MedicalCaseEditorSheet(medicalCase: medicalCase, defaultMemberID: medicalCase.memberID)
        }
        .sheet(isPresented: $showAddVisit) {
            MedicalVisitEditorSheet(visit: nil, defaultCaseID: medicalCase.id, defaultMemberID: medicalCase.memberID)
        }
        .sheet(isPresented: $showCaptureSheet) {
            CaptureReceiptView(
                showTabBar: $showTabBar,
                initialMemberID: medicalCase.memberID,
                initialCaseID: medicalCase.id
            )
        }
        .alert("删除病历本？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                deleteCase()
            }
        } message: {
            Text("会删除该病历本及关联的就诊记录，已拍摄的原始单据仍保留在「单据」中。")
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(medicalCase.title)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(AppTheme.textPrimary)
                    HStack(spacing: 8) {
                        Label(memberName, systemImage: "person.fill")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(AppTheme.textSecondary)
                        Text(medicalCase.category.rawValue)
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(AppTheme.bgSecondary)
                            .clipShape(Capsule())
                    }
                }

                Spacer()

                Menu {
                    ForEach(MedicalCaseStatus.allCases) { status in
                        Button {
                            medicalCase.status = status
                            medicalCase.updatedAt = Date()
                            try? modelContext.save()
                        } label: {
                            if medicalCase.status == status {
                                Label(status.rawValue, systemImage: "checkmark")
                            } else {
                                Text(status.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(medicalCase.status.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(AppTheme.brandPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(AppTheme.brandPrimary.opacity(0.12))
                    .clipShape(Capsule())
                }
            }

            if !medicalCase.notes.isEmpty {
                Text(medicalCase.notes)
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.textSecondary)
            }

            HStack(spacing: 16) {
                Label("\(caseVisits.count) 次就诊", systemImage: "stethoscope")
                Label("\(caseReceipts.count) 份单据", systemImage: "doc.text")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(AppTheme.textSecondary)
        }
        .padding(16)
        .modernCardStyle()
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button {
                showCaptureSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "camera.fill")
                    Text("拍单据归档")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(AppTheme.brandPrimary)
                .cornerRadius(14)
            }

            Button {
                showAddVisit = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                    Text("记录就诊")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(AppTheme.brandPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(AppTheme.brandPrimary.opacity(0.12))
                .cornerRadius(14)
            }
        }
    }

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("就诊时间轴")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)

            if caseVisits.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 32))
                        .foregroundColor(AppTheme.textDisabled)
                    Text("暂无就诊记录")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppTheme.textSecondary)
                    Text("点击上方「拍单据归档」或「记录就诊」添加第一次看病记录。")
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textDisabled)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .modernCardStyle()
            } else {
                ForEach(caseVisits) { visit in
                    let visitReceipts = allReceipts.filter { $0.visitID == visit.id }
                    NavigationLink(destination: MedicalVisitDetailView(visit: visit, showTabBar: $showTabBar)) {
                        MedicalVisitTimelineCard(visit: visit, receipts: visitReceipts)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func deleteCase() {
        for receipt in caseReceipts {
            receipt.caseID = nil
            receipt.visitID = nil
        }
        for visit in caseVisits {
            modelContext.delete(visit)
        }
        modelContext.delete(medicalCase)
        try? modelContext.save()
        dismiss()
    }
}

private struct MedicalVisitTimelineCard: View {
    let visit: MedicalVisit
    let receipts: [Receipt]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(visit.visitDate.formatted(.dateTime.year().month().day()))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AppTheme.brandPrimary)

                Text(visit.visitType.rawValue)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.bgSecondary)
                    .clipShape(Capsule())

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.textDisabled)
            }

            let hospitalLine = [visit.hospital, visit.department, visit.doctorName.isEmpty ? "" : "\(visit.doctorName)医生"]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            if !hospitalLine.isEmpty {
                Text(hospitalLine)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
            }

            if !visit.diagnosis.isEmpty {
                Text("诊断：\(visit.diagnosis)")
                    .font(.system(size: 14))
                    .foregroundColor(AppTheme.textSecondary)
                    .lineLimit(2)
            }

            if !visit.prescriptions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(visit.prescriptions) { drug in
                            HStack(spacing: 4) {
                                Image(systemName: "pills.fill")
                                    .font(.system(size: 10))
                                Text(drug.name)
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundColor(.teal)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.teal.opacity(0.1))
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            if !receipts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(receipts) { receipt in
                            HStack(spacing: 5) {
                                Image(systemName: receipt.medicalDocType.iconName)
                                    .font(.system(size: 11))
                                Text(receipt.medicalDocType.rawValue)
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundColor(AppTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(AppTheme.bgSecondary)
                            .cornerRadius(8)
                        }
                    }
                }
            }
        }
        .padding(16)
        .modernCardStyle()
    }
}

// MARK: - 单次就诊详情（药方 + 关联单据）

struct MedicalVisitDetailView: View {
    @Bindable var visit: MedicalVisit
    @Binding var showTabBar: Bool
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Receipt.date, order: .reverse) private var allReceipts: [Receipt]

    @State private var showEditVisit = false
    @State private var showAddDrug = false
    @State private var showCaptureSheet = false
    @State private var previewImage: UIImage?
    @State private var showDeleteConfirm = false

    private var visitReceipts: [Receipt] {
        allReceipts.filter { $0.visitID == visit.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                visitInfoCard
                prescriptionsCard
                receiptsCard
            }
            .padding(16)
        }
        .background(AppTheme.bgSecondary.ignoresSafeArea())
        .navigationTitle("就诊详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showEditVisit = true
                    } label: {
                        Label("编辑就诊信息", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除本次就诊", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18))
                }
            }
        }
        .sheet(isPresented: $showEditVisit) {
            MedicalVisitEditorSheet(visit: visit, defaultCaseID: visit.caseID, defaultMemberID: visit.memberID)
        }
        .sheet(isPresented: $showAddDrug) {
            PrescriptionItemEditorSheet { item in
                var list = visit.prescriptions
                list.append(item)
                visit.prescriptions = list
                try? modelContext.save()
            }
        }
        .sheet(isPresented: $showCaptureSheet) {
            CaptureReceiptView(
                showTabBar: $showTabBar,
                initialMemberID: visit.memberID,
                initialCaseID: visit.caseID,
                initialVisitID: visit.id
            )
        }
        .fullScreenCover(isPresented: Binding(
            get: { previewImage != nil },
            set: { if !$0 { previewImage = nil } }
        )) {
            if let img = previewImage {
                FullScreenImageView(image: img)
            }
        }
        .alert("删除本次就诊？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                for receipt in visitReceipts {
                    receipt.visitID = nil
                }
                modelContext.delete(visit)
                try? modelContext.save()
                dismiss()
            }
        } message: {
            Text("关联的原始单据不会被删除，仍保留在「单据」中。")
        }
    }

    private var visitInfoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(visit.visitDate.formatted(.dateTime.year().month().day()))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(AppTheme.brandPrimary)
                Text(visit.visitType.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.bgSecondary)
                    .clipShape(Capsule())
                Spacer()
            }

            if !visit.hospital.isEmpty {
                detailRow(icon: "building.2.fill", title: "医院", value: visit.hospital)
            }
            if !visit.department.isEmpty {
                detailRow(icon: "stethoscope", title: "科室", value: visit.department)
            }
            if !visit.doctorName.isEmpty {
                detailRow(icon: "person.badge.shield.checkmark", title: "医生", value: visit.doctorName)
            }
            if !visit.diagnosis.isEmpty {
                detailRow(icon: "waveform.path.ecg", title: "诊断", value: visit.diagnosis)
            }
            if !visit.advice.isEmpty {
                detailRow(icon: "text.bubble.fill", title: "医嘱", value: visit.advice)
            }
        }
        .padding(16)
        .modernCardStyle()
    }

    private func detailRow(icon: String, title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(AppTheme.brandPrimary)
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textSecondary)
                Text(value)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(AppTheme.textPrimary)
            }
        }
    }

    private var prescriptionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("药方 / 用药清单", systemImage: "pills.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Button {
                    showAddDrug = true
                } label: {
                    Label("添加药品", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.brandPrimary)
                }
            }

            if visit.prescriptions.isEmpty {
                Text("暂无用药记录，可拍照识别处方单或点右上角手动添加。")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textSecondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 10) {
                    ForEach(visit.prescriptions) { item in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(AppTheme.textPrimary)
                                let details = [item.dosage, item.duration].filter { !$0.isEmpty }.joined(separator: " · ")
                                if !details.isEmpty {
                                    Text(details)
                                        .font(.system(size: 13))
                                        .foregroundColor(AppTheme.textSecondary)
                                }
                                if !item.notes.isEmpty {
                                    Text(item.notes)
                                        .font(.system(size: 12))
                                        .foregroundColor(AppTheme.textDisabled)
                                }
                            }
                            Spacer()
                            Button {
                                var list = visit.prescriptions
                                list.removeAll { $0.id == item.id }
                                visit.prescriptions = list
                                try? modelContext.save()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13))
                                    .foregroundColor(.red.opacity(0.75))
                                    .padding(6)
                            }
                        }
                        .padding(12)
                        .background(AppTheme.bgSecondary)
                        .cornerRadius(12)
                    }
                }
            }
        }
        .padding(16)
        .modernCardStyle()
    }

    private var receiptsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("关联医疗单据 (\(visitReceipts.count))", systemImage: "doc.text.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppTheme.textPrimary)
                Spacer()
                Button {
                    showCaptureSheet = true
                } label: {
                    Label("拍单据", systemImage: "camera.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.brandPrimary)
                }
            }

            if visitReceipts.isEmpty {
                Text("还没有关联照片，点击右上角「拍单据」可把病历、化验单、处方、发票归入本次就诊。")
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textSecondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 10) {
                    ForEach(visitReceipts) { receipt in
                        HStack(spacing: 12) {
                            if let uiImage = UIImage(data: receipt.imageData) {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .onTapGesture {
                                        previewImage = uiImage
                                    }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Label(receipt.medicalDocType.rawValue, systemImage: receipt.medicalDocType.iconName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AppTheme.brandPrimary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(AppTheme.brandPrimary.opacity(0.1))
                                        .clipShape(Capsule())
                                }
                                Text(receipt.displayTitle)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Text(receipt.date.formatted(.dateTime.year().month().day()))
                                    .font(.system(size: 12))
                                    .foregroundColor(AppTheme.textDisabled)
                            }

                            Spacer()

                            if let uiImage = UIImage(data: receipt.imageData) {
                                Button("看原图") {
                                    previewImage = uiImage
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AppTheme.brandPrimary)
                            }
                        }
                        .padding(10)
                        .background(AppTheme.bgSecondary)
                        .cornerRadius(12)
                    }
                }
            }
        }
        .padding(16)
        .modernCardStyle()
    }
}

// MARK: - 待整理单据快速归档

private struct UnfiledMedicalReceiptsSheet: View {
    let receipts: [Receipt]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Member.createdAt) private var members: [Member]
    @Query(sort: \MedicalCase.updatedAt, order: .reverse) private var cases: [MedicalCase]

    @State private var filingReceipt: Receipt?
    @State private var chosenCaseID: UUID?
    @State private var newCaseTitle = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(receipts) { receipt in
                    HStack(spacing: 12) {
                        if let uiImage = UIImage(data: receipt.imageData) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(receipt.displayTitle)
                                .font(.system(size: 15, weight: .semibold))
                            Text("\(receipt.medicalDocType.rawValue) · \(receipt.date.formatted(.dateTime.year().month().day()))")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textSecondary)
                        }

                        Spacer()

                        Button("归入病历") {
                            filingReceipt = receipt
                            chosenCaseID = cases.first(where: { $0.memberID == receipt.memberID })?.id ?? cases.first?.id
                            newCaseTitle = receipt.additionalFields?["临床诊断"] ?? receipt.additionalFields?["科室"] ?? ""
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.brandPrimary)
                    }
                }
            }
            .navigationTitle("待整理医疗单据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $filingReceipt) { receipt in
                NavigationStack {
                    Form {
                        if !cases.isEmpty {
                            Section("选择已有病历本") {
                                Picker("病历本", selection: $chosenCaseID) {
                                    Text("新建病历本").tag(UUID?.none)
                                    ForEach(cases) { item in
                                        Text(item.title).tag(Optional(item.id))
                                    }
                                }
                            }
                        }

                        if chosenCaseID == nil {
                            Section("新建病历本名称") {
                                TextField("例如：过敏性鼻炎 / 2026体检", text: $newCaseTitle)
                            }
                        }
                    }
                    .navigationTitle("归入病历本")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("取消") { filingReceipt = nil }
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("确定") {
                                assignReceipt(receipt)
                                filingReceipt = nil
                            }
                            .disabled(chosenCaseID == nil && newCaseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }
    }

    private func assignReceipt(_ receipt: Receipt) {
        let targetCase: MedicalCase
        if let chosenCaseID, let existing = cases.first(where: { $0.id == chosenCaseID }) {
            targetCase = existing
            targetCase.updatedAt = Date()
        } else {
            let title = newCaseTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            targetCase = MedicalCase(memberID: receipt.memberID, title: title.isEmpty ? "未命名病历" : title)
            modelContext.insert(targetCase)
        }

        let visit = MedicalVisit(
            caseID: targetCase.id,
            memberID: targetCase.memberID ?? receipt.memberID,
            visitDate: receipt.date,
            hospital: receipt.merchantName ?? "",
            department: receipt.additionalFields?["科室"] ?? "",
            doctorName: receipt.additionalFields?["医生"] ?? "",
            diagnosis: receipt.additionalFields?["临床诊断"] ?? "",
            advice: receipt.additionalFields?["医嘱"] ?? "",
            prescriptions: OCRManager.parsePrescriptions(from: receipt.additionalFields?["处方药品详情"])
        )
        modelContext.insert(visit)

        receipt.caseID = targetCase.id
        receipt.visitID = visit.id
        if receipt.memberID == nil {
            receipt.memberID = targetCase.memberID
        }
        try? modelContext.save()
    }
}

// MARK: - 编辑弹窗：就诊人档案 / 病历本 / 就诊记录 / 药品

struct MemberProfileEditorSheet: View {
    var member: Member?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var relation = "本人"
    @State private var gender = ""
    @State private var birthYearText = ""
    @State private var bloodType = ""
    @State private var allergies = ""
    @State private var chronicConditions = ""
    @State private var medicalCardNumber = ""

    private let relations = ["本人", "配偶", "父亲", "母亲", "子女", "其他"]
    private let genders = ["", "男", "女"]
    private let bloodTypes = ["", "A", "B", "AB", "O"]

    init(member: Member?) {
        self.member = member
        _name = State(initialValue: member?.name ?? "")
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

                Section("医疗档案（看病时快速查看）") {
                    TextField("过敏史（如 青霉素、海鲜）", text: $allergies)
                    TextField("既往/慢性病（如 高血压、鼻炎）", text: $chronicConditions)
                    TextField("医保卡 / 常用就诊卡号", text: $medicalCardNumber)
                }
            }
            .navigationTitle(member == nil ? "添加就诊人" : "编辑就诊人档案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let birthYear = Int(birthYearText.trimmingCharacters(in: .whitespacesAndNewlines))
        if let member {
            member.name = trimmedName
            member.relation = relation
            member.gender = gender
            member.birthYear = birthYear
            member.bloodType = bloodType
            member.allergies = allergies.trimmingCharacters(in: .whitespacesAndNewlines)
            member.chronicConditions = chronicConditions.trimmingCharacters(in: .whitespacesAndNewlines)
            member.medicalCardNumber = medicalCardNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let created = Member(
                name: trimmedName,
                relation: relation,
                gender: gender,
                birthYear: birthYear,
                bloodType: bloodType,
                allergies: allergies.trimmingCharacters(in: .whitespacesAndNewlines),
                chronicConditions: chronicConditions.trimmingCharacters(in: .whitespacesAndNewlines),
                medicalCardNumber: medicalCardNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            modelContext.insert(created)
        }
        try? modelContext.save()
    }
}

struct MedicalCaseEditorSheet: View {
    var medicalCase: MedicalCase?
    var defaultMemberID: UUID?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Member.createdAt) private var members: [Member]

    @State private var title = ""
    @State private var memberID: UUID?
    @State private var category: MedicalCaseCategory = .acute
    @State private var status: MedicalCaseStatus = .active
    @State private var notes = ""

    init(medicalCase: MedicalCase?, defaultMemberID: UUID?) {
        self.medicalCase = medicalCase
        self.defaultMemberID = defaultMemberID
        _title = State(initialValue: medicalCase?.title ?? "")
        _memberID = State(initialValue: medicalCase?.memberID ?? defaultMemberID)
        _category = State(initialValue: medicalCase?.category ?? .acute)
        _status = State(initialValue: medicalCase?.status ?? .active)
        _notes = State(initialValue: medicalCase?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("病历本信息") {
                    TextField("疾病 / 专题名称（如 过敏性鼻炎）", text: $title)
                    Picker("就诊人", selection: $memberID) {
                        Text("未指定").tag(UUID?.none)
                        ForEach(members) { member in
                            Text("\(member.name)（\(member.relation)）").tag(Optional(member.id))
                        }
                    }
                    Picker("类型", selection: $category) {
                        ForEach(MedicalCaseCategory.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("状态", selection: $status) {
                        ForEach(MedicalCaseStatus.allCases) { Text($0.rawValue).tag($0) }
                    }
                }

                Section("备注") {
                    TextField("发病经过、注意事项等（选填）", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(medicalCase == nil ? "新建病历本" : "编辑病历本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let medicalCase {
            medicalCase.title = trimmed
            medicalCase.memberID = memberID
            medicalCase.category = category
            medicalCase.status = status
            medicalCase.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            medicalCase.updatedAt = Date()
        } else {
            let item = MedicalCase(
                memberID: memberID,
                title: trimmed,
                category: category,
                status: status,
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            modelContext.insert(item)
        }
        try? modelContext.save()
    }
}

struct MedicalVisitEditorSheet: View {
    var visit: MedicalVisit?
    var defaultCaseID: UUID?
    var defaultMemberID: UUID?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var visitDate = Date()
    @State private var visitType: MedicalVisitType = .outpatient
    @State private var hospital = ""
    @State private var department = ""
    @State private var doctorName = ""
    @State private var diagnosis = ""
    @State private var advice = ""

    init(visit: MedicalVisit?, defaultCaseID: UUID?, defaultMemberID: UUID?) {
        self.visit = visit
        self.defaultCaseID = defaultCaseID
        self.defaultMemberID = defaultMemberID
        _visitDate = State(initialValue: visit?.visitDate ?? Date())
        _visitType = State(initialValue: visit?.visitType ?? .outpatient)
        _hospital = State(initialValue: visit?.hospital ?? "")
        _department = State(initialValue: visit?.department ?? "")
        _doctorName = State(initialValue: visit?.doctorName ?? "")
        _diagnosis = State(initialValue: visit?.diagnosis ?? "")
        _advice = State(initialValue: visit?.advice ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("就诊信息") {
                    DatePicker("就诊日期", selection: $visitDate, displayedComponents: .date)
                    Picker("就诊类型", selection: $visitType) {
                        ForEach(MedicalVisitType.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("医院名称", text: $hospital)
                    TextField("科室", text: $department)
                    TextField("医生姓名（选填）", text: $doctorName)
                }

                Section("诊断与医嘱") {
                    TextField("临床诊断", text: $diagnosis)
                    TextField("医嘱 / 复查建议", text: $advice, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(visit == nil ? "记录就诊" : "编辑就诊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }

    private func save() {
        if let visit {
            visit.visitDate = visitDate
            visit.visitType = visitType
            visit.hospital = hospital.trimmingCharacters(in: .whitespacesAndNewlines)
            visit.department = department.trimmingCharacters(in: .whitespacesAndNewlines)
            visit.doctorName = doctorName.trimmingCharacters(in: .whitespacesAndNewlines)
            visit.diagnosis = diagnosis.trimmingCharacters(in: .whitespacesAndNewlines)
            visit.advice = advice.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let created = MedicalVisit(
                caseID: defaultCaseID,
                memberID: defaultMemberID,
                visitDate: visitDate,
                hospital: hospital.trimmingCharacters(in: .whitespacesAndNewlines),
                department: department.trimmingCharacters(in: .whitespacesAndNewlines),
                doctorName: doctorName.trimmingCharacters(in: .whitespacesAndNewlines),
                visitType: visitType,
                diagnosis: diagnosis.trimmingCharacters(in: .whitespacesAndNewlines),
                advice: advice.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            modelContext.insert(created)
        }
        try? modelContext.save()
    }
}

struct PrescriptionItemEditorSheet: View {
    var onSave: (PrescriptionItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var dosage = ""
    @State private var duration = ""
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("药品信息") {
                    TextField("药品名称（必填）", text: $name)
                    TextField("用法用量（如 每日2次，每次1片）", text: $dosage)
                    TextField("疗程（如 7天 / 1盒）", text: $duration)
                    TextField("备注（如 饭后服用）", text: $notes)
                }
            }
            .navigationTitle("添加药品")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        onSave(PrescriptionItem(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            dosage: dosage.trimmingCharacters(in: .whitespacesAndNewlines),
                            duration: duration.trimmingCharacters(in: .whitespacesAndNewlines),
                            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        ))
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
