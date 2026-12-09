import SwiftUI
import SwiftData

/// 集中展示全部家庭成员生效中的用药计划与今日服药时间线。
struct MedicationScheduleView: View {
    var selectedMemberID: UUID?
    @Query(sort: \HealthEpisode.updatedAt, order: .reverse) private var episodes: [HealthEpisode]

    private struct ActivePlan: Identifiable {
        let id: UUID
        let document: HealthDocument
        let memberName: String
        let episodeName: String
        let medicine: MedicationEntry
    }

    private struct TodayDose: Identifiable {
        let id: String
        let minute: Int
        let fireDate: Date
        let document: HealthDocument
        let memberName: String
        let medicine: MedicationEntry
    }

    private var activePlans: [ActivePlan] {
        let today = Calendar.current.startOfDay(for: Date())
        var result: [ActivePlan] = []
        for episode in episodes where !episode.archived {
            if let selectedMemberID, episode.member?.id != selectedMemberID { continue }
            let memberName = episode.member?.name ?? ""
            for doc in episode.documentList where !doc.historical {
                for med in doc.medications where med.reminderEnabled && med.isComplete {
                    let effectiveEnd = Calendar.current.startOfDay(for: med.reminderThrough ?? med.courseEnd)
                    if effectiveEnd >= today {
                        result.append(ActivePlan(
                            id: med.id,
                            document: doc,
                            memberName: memberName,
                            episodeName: episode.name,
                            medicine: med
                        ))
                    }
                }
            }
        }
        return result
    }

    private func todayDoses(from plans: [ActivePlan]) -> [TodayDose] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var doses: [TodayDose] = []
        for plan in plans {
            let start = calendar.startOfDay(for: plan.medicine.startDate)
            let end = calendar.startOfDay(for: plan.medicine.reminderThrough ?? plan.medicine.courseEnd)
            guard today >= start && today <= end else { continue }
            for minute in plan.medicine.times.sorted() {
                if let fire = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: today) {
                    doses.append(TodayDose(
                        id: "\(plan.id.uuidString)-\(minute)",
                        minute: minute,
                        fireDate: fire,
                        document: plan.document,
                        memberName: plan.memberName,
                        medicine: plan.medicine
                    ))
                }
            }
        }
        return doses.sorted { $0.minute < $1.minute }
    }

    var body: some View {
        let plans = activePlans
        let doses = todayDoses(from: plans)
        let now = Date()

        List {
            if plans.isEmpty {
                Section {
                    ContentUnavailableView(
                        "暂无生效中的用药提醒",
                        systemImage: "bell.slash",
                        description: Text("打开任意药方或病历，核对药品用法后即可按需开启每日定时提醒。")
                    )
                    .listRowBackground(Color.clear)
                }
            } else {
                Section("今日服药时间线") {
                    if doses.isEmpty {
                        Text("今日暂无待服药计划，可能尚未到开始日期。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(doses) { dose in
                            NavigationLink {
                                HealthDocumentDetailView(document: dose.document)
                            } label: {
                                HStack(spacing: 14) {
                                    Text(String(format: "%02d:%02d", dose.minute / 60, dose.minute % 60))
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundStyle(dose.fireDate < now ? HealthStyle.muted : HealthStyle.sage)
                                        .frame(width: 54, alignment: .leading)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(dose.medicine.name)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(dose.fireDate < now ? HealthStyle.muted : HealthStyle.ink)
                                            if !dose.memberName.isEmpty {
                                                HealthBadge(text: dose.memberName)
                                            }
                                        }
                                        Text("每次 \(dose.medicine.dose)" + (dose.medicine.instructions.isEmpty ? "" : " · \(dose.medicine.instructions)"))
                                            .font(.caption)
                                            .foregroundStyle(HealthStyle.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if dose.fireDate < now {
                                        Text("已过时间")
                                            .font(.caption2)
                                            .foregroundStyle(HealthStyle.muted)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }

                Section("进行中的疗程（\(plans.count)）") {
                    ForEach(plans) { plan in
                        NavigationLink {
                            HealthDocumentDetailView(document: plan.document)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(plan.medicine.name)
                                        .font(.headline)
                                    if !plan.memberName.isEmpty {
                                        HealthBadge(text: plan.memberName)
                                    }
                                    Spacer()
                                    Text(remainingDaysText(for: plan.medicine))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(HealthStyle.sage)
                                }
                                Text("\(plan.medicine.summary) · 所属：\(plan.episodeName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                let timesText = plan.medicine.times.sorted().map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }.joined(separator: "、")
                                Text("提醒时间：\(timesText) · 至 \(HealthDate.short(plan.medicine.reminderThrough ?? plan.medicine.courseEnd))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .navigationTitle("用药计划")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .tint(HealthStyle.sage)
    }

    private func remainingDaysText(for medicine: MedicationEntry) -> String {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let end = calendar.startOfDay(for: medicine.reminderThrough ?? medicine.courseEnd)
        let days = (calendar.dateComponents([.day], from: today, to: end).day ?? 0) + 1
        return days <= 1 ? "最后 1 天" : "剩余 \(days) 天"
    }
}
