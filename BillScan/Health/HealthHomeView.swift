import SwiftUI
import SwiftData
import UserNotifications

struct HealthRootView: View {
    @Environment(\.modelContext) private var context
    @ObservedObject private var route = HealthNotificationRoute.shared
    @Query(sort: \HealthMember.createdAt) private var members: [HealthMember]
    @State private var openedDocument: HealthDocument?
    @State private var missingDocument = false
    @State private var selectedTab = 0
    @State private var selectedMemberID: UUID?
    @State private var add = false
    @State private var reminderRefresh = 0

    private var selectedMember: HealthMember? {
        guard let selectedMemberID else { return nil }
        return members.first(where: { $0.id == selectedMemberID })
    }

    private var tabSelection: Binding<Int> {
        Binding(get: { selectedTab }, set: { tab in
            if tab == 1 { add = true }
            else { selectedTab = tab }
        })
    }
    private func routeNotification() {
        guard let id = route.documentID else { return }
        let descriptor = FetchDescriptor<HealthDocument>(predicate: #Predicate { $0.id == id })
        if let document = (try? context.fetch(descriptor))?.first { openedDocument = document }
        else { missingDocument = true }
        route.documentID = nil
    }
    var body: some View {
        TabView(selection: tabSelection) {
            NavigationStack { HealthHomeView(selectedMemberID: $selectedMemberID, reminderRefresh: reminderRefresh) }
                .tabItem { Label("首页", systemImage: "house") }.tag(0)
            Color.clear
                .tabItem { Label("扫描", systemImage: "plus.viewfinder") }.tag(1)
                .accessibilityIdentifier("addHealthDocument")
            NavigationStack { HealthSettingsView() }
                .tabItem { Label("设置", systemImage: "slider.horizontal.3") }.tag(2)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: add)
        .sheet(isPresented: $add, onDismiss: { reminderRefresh += 1 }) {
            DocumentEditorView(defaultMember: selectedMember)
        }
        .tint(HealthStyle.sage)
        .preferredColorScheme(.light)
        .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
        .onChange(of: route.documentID) { _, _ in routeNotification() }
        .task { routeNotification() }
        .sheet(item: $openedDocument) { document in
            NavigationStack {
                HealthDocumentDetailView(document: document)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { openedDocument = nil } } }
            }
        }
        .alert("资料已移除", isPresented: $missingDocument) { Button("好", role: .cancel) {} } message: { Text("这条提醒关联的药方已经被删除。") }
    }
}

struct HealthHomeView: View {
    @Binding var selectedMemberID: UUID?
    var reminderRefresh = 0
    @Namespace private var cards
    @Environment(\.scenePhase) private var scenePhase
    @State private var nextReminderDate: Date?
    @State private var nextReminderDocument: HealthDocument?
    @Query(sort: \HealthMember.createdAt) private var members: [HealthMember]
    @Query(sort: \HealthEpisode.updatedAt, order: .reverse) private var episodes: [HealthEpisode]
    @State private var search = ""
    @State private var archiveFilter: ArchiveFilter = .all
    @State private var showSearch = false
    @State private var showAddMember = false
    @State private var showBatchImport = false
    @State private var editingMember: HealthMember?
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum ArchiveFilter: String, CaseIterable, Identifiable {
        case active = "进行中"
        case all = "全部"
        case archived = "已归档"
        var id: String { rawValue }
    }

    private var selectedMember: HealthMember? {
        guard let selectedMemberID else { return nil }
        return members.first(where: { $0.id == selectedMemberID })
    }

    var filtered: [HealthEpisode] {
        episodes.filter { episode in
            if let selectedMemberID, episode.member?.id != selectedMemberID {
                return false
            }
            switch archiveFilter {
            case .active: if episode.archived { return false }
            case .archived: if !episode.archived { return false }
            case .all: break
            }
            if search.isEmpty { return true }
            return episode.name.localizedCaseInsensitiveContains(search) ||
                (episode.member?.name.localizedCaseInsensitiveContains(search) ?? false) ||
                episode.documentList.contains {
                    $0.title.localizedCaseInsensitiveContains(search) ||
                    $0.diagnosis.localizedCaseInsensitiveContains(search) ||
                    $0.institution.localizedCaseInsensitiveContains(search) ||
                    $0.extractedText.localizedCaseInsensitiveContains(search) ||
                    $0.medications.contains { $0.name.localizedCaseInsensitiveContains(search) }
                }
        }.sorted { $0.latestVisitDate > $1.latestVisitDate }
    }

    var body: some View {
        let displayedEpisodes = filtered
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("健康档案").font(.system(size: 28, weight: .bold))
                    Spacer()
                    Button {
                        showBatchImport = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.stack")
                                .font(.system(size: 14, weight: .semibold))
                            Text("批量导入")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(HealthStyle.sage)
                        .padding(.horizontal, 11).padding(.vertical, 8)
                        .background(HealthStyle.pale, in: Capsule())
                    }.buttonStyle(HealthPressStyle())

                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                            showSearch.toggle()
                            if !showSearch { search = "" }
                        }
                        searchFocused = showSearch
                    } label: {
                        Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44)
                    }.buttonStyle(HealthPressStyle()).accessibilityLabel(showSearch ? "关闭搜索" : "搜索档案")
                }

                memberSelectorBar

                if let member = selectedMember {
                    memberHealthCard(member)
                }

                if showSearch {
                    TextField("搜索就诊人、病症、药名或诊断内容", text: $search)
                        .focused($searchFocused).submitLabel(.search)
                        .padding(14).background(HealthStyle.background, in: RoundedRectangle(cornerRadius: 12))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let date = nextReminderDate, nextReminderDocument != nil {
                    NavigationLink { MedicationScheduleView(selectedMemberID: selectedMemberID) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.badge")
                                .foregroundStyle(HealthStyle.sage)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("下次用药 · " + HealthDate.time(date))
                                    .font(.subheadline.weight(.semibold))
                                Text("查看全部用药计划与今日时间线")
                                    .font(.caption)
                                    .foregroundStyle(HealthStyle.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(HealthStyle.muted)
                        }.padding(16).background(HealthStyle.pale, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(HealthPressStyle())
                }
                HStack(alignment: .center) {
                    Text(selectedMember == nil ? "病症记录" : "\(selectedMember!.name)的病症记录")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Menu {
                        ForEach(ArchiveFilter.allCases) { option in
                            Button {
                                archiveFilter = option
                            } label: {
                                if archiveFilter == option {
                                    Label(option.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(option.rawValue)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(archiveFilter.rawValue)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(HealthStyle.sage)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(HealthStyle.pale, in: Capsule())
                    }
                }.padding(.top, 8)
                if displayedEpisodes.isEmpty {
                    if !search.isEmpty {
                        ContentUnavailableView.search(text: search)
                    } else if archiveFilter == .archived {
                        Text("暂无已归档的病症记录。")
                            .font(.subheadline).foregroundStyle(HealthStyle.muted)
                            .padding(.vertical, 16)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("从一份病历或药方开始").font(.subheadline.weight(.medium))
                            Text("点击下方「扫描」拍照或导入照片，可按家人与病症自动归档，并支持用药提醒。")
                                .font(.subheadline).foregroundStyle(HealthStyle.muted)
                        }.padding(.vertical, 16)
                    }
                }
                LazyVStack(spacing: 0) {
                    ForEach(displayedEpisodes) { episode in
                        NavigationLink {
                            EpisodeDetailView(episode: episode)
                                .modifier(HealthNavigationDestination(id: episode.id, namespace: cards))
                        } label: {
                            episodeCard(episode)
                                .modifier(HealthNavigationSource(id: episode.id, namespace: cards))
                        }.buttonStyle(HealthPressStyle())
                        Divider()
                    }
                }
            }.padding(22)
        }
        .background(.white).foregroundStyle(HealthStyle.ink)
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.visible, for: .tabBar)
        .task(id: reminderRefresh) { await refreshNextReminder() }
        .onReceive(NotificationCenter.default.publisher(for: .healthRemindersDidChange)) { _ in
            Task { await refreshNextReminder() }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refreshNextReminder() } } }
        .sheet(isPresented: $showAddMember) {
            HealthMemberEditorView(member: nil) { created in
                selectedMemberID = created.id
            }
        }
        .sheet(isPresented: $showBatchImport) {
            BatchImportView(defaultMember: selectedMember)
        }
        .sheet(item: $editingMember) { member in
            HealthMemberEditorView(member: member)
        }
    }

    private var memberSelectorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                memberPill(title: "全部成员", subtitle: nil, selected: selectedMemberID == nil) {
                    selectedMemberID = nil
                }
                ForEach(members) { member in
                    memberPill(
                        title: member.name,
                        subtitle: member.relation.isEmpty || member.relation == member.name ? nil : member.relation,
                        selected: selectedMemberID == member.id
                    ) {
                        selectedMemberID = member.id
                    }
                }
                Button {
                    showAddMember = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                        Text("就诊人").font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(HealthStyle.sage)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(HealthStyle.pale, in: Capsule())
                }.buttonStyle(HealthPressStyle())
            }
        }
    }

    private func memberPill(title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 14, weight: selected ? .semibold : .medium))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).opacity(selected ? 0.85 : 0.7)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(selected ? HealthStyle.sage : HealthStyle.background, in: Capsule())
            .foregroundStyle(selected ? .white : HealthStyle.ink)
        }.buttonStyle(HealthPressStyle())
    }

    private func memberHealthCard(_ member: HealthMember) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(member.name).font(.system(size: 17, weight: .bold))
                        if !member.relation.isEmpty {
                            HealthBadge(text: member.relation)
                        }
                    }
                    let meta = [member.gender, member.ageText, member.bloodType.isEmpty ? nil : "\(member.bloodType)型"]
                        .compactMap { $0 }.filter { !$0.isEmpty }
                    if !meta.isEmpty {
                        Text(meta.joined(separator: " · ")).font(.caption).foregroundStyle(HealthStyle.muted)
                    }
                }
                Spacer()
                Button("编辑档案") { editingMember = member }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HealthStyle.sage)
            }
            if !member.allergies.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red)
                    Text("过敏史：\(member.allergies)").font(.caption.weight(.medium)).foregroundStyle(.red)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            if !member.chronicConditions.isEmpty {
                Label("既往/慢性病：\(member.chronicConditions)", systemImage: "heart.text.square")
                    .font(.caption).foregroundStyle(HealthStyle.muted)
            }
            if !member.medicalCardNumber.isEmpty {
                Label("医保/就诊卡：\(member.medicalCardNumber)", systemImage: "creditcard")
                    .font(.caption).foregroundStyle(HealthStyle.muted)
            }
        }
        .padding(16)
        .background(HealthStyle.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func refreshNextReminder() async {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let documents = episodes.flatMap(\.documentList)
        let upcoming = requests.compactMap { request -> (Date, HealthDocument)? in
            guard let id = request.content.userInfo["documentID"] as? String,
                  let document = documents.first(where: { $0.id.uuidString == id && !$0.historical }),
                  let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() else { return nil }
            return (date, document)
        }.sorted { $0.0 < $1.0 }.first
        nextReminderDate = upcoming?.0
        nextReminderDocument = upcoming?.1
    }

    private func episodeCard(_ episode: HealthEpisode) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 2)
                .fill(episode.archived ? HealthStyle.muted.opacity(0.25) : HealthStyle.sage)
                .frame(width: 3, height: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(episode.name).font(.system(size: 17, weight: .medium)).lineLimit(2)
                    if let memberName = episode.member?.name, !memberName.isEmpty, selectedMemberID == nil {
                        Text(memberName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(HealthStyle.sage)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(HealthStyle.pale, in: Capsule())
                    }
                }
                Text("\(episode.category.rawValue) · \(episode.documentList.count) 份资料 · \(HealthDate.short(episode.latestVisitDate))")
                    .font(.caption).foregroundStyle(HealthStyle.muted)
            }
            Spacer(minLength: 8)
            if episode.archived { Text("已归档").font(.caption).foregroundStyle(HealthStyle.muted) }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HealthStyle.muted)
        }.padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

struct EpisodeDetailView: View {
    @Namespace private var cards
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \HealthMember.createdAt) private var members: [HealthMember]
    @Bindable var episode: HealthEpisode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter = "全部"
    @State private var prescriptionFilter = "当前药方"
    @State private var add = false
    @State private var rename = false
    @State private var name = ""
    @State private var showMergePicker = false
    @State private var mergeTargets: [HealthEpisode] = []
    @State private var deleting = false
    @State private var error: String?

    private var filterOptions: [String] {
        ["全部"] + HealthDocumentKind.allCases.map(\.rawValue)
    }

    private var groupedDocuments: [(date: Date, items: [HealthDocument])] {
        let filteredDocs = episode.documentList.filter { document in
            guard filter == "全部" || document.kind.rawValue == filter else { return false }
            return filter != HealthDocumentKind.prescription.rawValue || document.historical == (prescriptionFilter == "历史药方")
        }.sorted { $0.date > $1.date }

        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredDocs) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { (date: $0, items: grouped[$0] ?? []) }
    }

    var body: some View {
        let sections = groupedDocuments
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(episode.name)
                            .font(.system(size: 28, weight: .bold))
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        if let member = episode.member {
                            HStack(spacing: 5) {
                                Image(systemName: "person.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(member.name)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(HealthStyle.sage)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(HealthStyle.pale, in: Capsule())
                        }
                    }
                    Text("\(episode.category.rawValue) · \(HealthDate.short(episode.createdAt))建立 · \(episode.documentList.count) 份资料")
                        .font(.subheadline).foregroundStyle(HealthStyle.muted)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filterOptions, id: \.self) { option in
                            Button {
                                filter = option
                            } label: {
                                Text(option)
                                    .font(.system(size: 13, weight: filter == option ? .semibold : .medium))
                                    .padding(.horizontal, 13).padding(.vertical, 7)
                                    .background(filter == option ? HealthStyle.sage : .white, in: Capsule())
                                    .foregroundStyle(filter == option ? .white : HealthStyle.ink)
                            }.buttonStyle(HealthPressStyle())
                        }
                    }
                }

                if filter == HealthDocumentKind.prescription.rawValue {
                    Picker("药方状态", selection: $prescriptionFilter) {
                        Text("当前药方").tag("当前药方")
                        Text("历史药方").tag("历史药方")
                    }.pickerStyle(.segmented)
                }
                if sections.isEmpty { ContentUnavailableView("还没有\(filter == "全部" ? "资料" : filter)", systemImage: "doc.badge.plus", description: Text("添加照片或手动填写，建立完整就诊记录。")) }
                ForEach(sections, id: \.date) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(HealthDate.section(section.date)).font(.subheadline).foregroundStyle(HealthStyle.muted)
                        ForEach(section.items) { document in
                            NavigationLink { HealthDocumentDetailView(document: document).modifier(HealthNavigationDestination(id: document.id, namespace: cards)) } label: {
                                HStack(spacing: 18) {
                                    DocumentThumbnail(document: document)
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(document.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(HealthStyle.ink)
                                        let sub = documentSubtitle(document)
                                        Text(sub)
                                            .font(.caption).foregroundStyle(HealthStyle.muted).lineLimit(1)
                                        HStack(spacing: 6) {
                                            HealthBadge(text: document.kind == .prescription ? (document.historical ? "历史药方" : "当前药方") : document.kind.rawValue)
                                            if document.recognizedByAI {
                                                HealthBadge(text: "智能识别")
                                            }
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(HealthStyle.muted)
                                }.healthCard().modifier(HealthNavigationSource(id: document.id, namespace: cards))
                            }.buttonStyle(HealthPressStyle())
                        }
                    }
                }
            }.padding(22)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: filter)
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: prescriptionFilter)
        .sensoryFeedback(.selection, trigger: filter)
        .background(HealthStyle.background).navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            Menu {
                ShareLink(item: HealthSummaryExporter.episodeSummary(episode)) {
                    Label("分享就诊摘要", systemImage: "square.and.arrow.up")
                }
                Button("重命名", systemImage: "pencil") { name = episode.name; rename = true }
                if !members.isEmpty {
                    Menu("更改就诊人") {
                        Button("未指定") { episode.member = nil; save() }
                        ForEach(members) { member in
                            Button(member.name) { episode.member = member; save() }
                        }
                    }
                }
                Menu("更改病症类型") {
                    ForEach(HealthEpisodeCategory.allCases) { category in
                        Button(category.rawValue) { episode.category = category; save() }
                    }
                }
                Button("合并到其他病症", systemImage: "arrow.triangle.merge") {
                    loadMergeTargets()
                    showMergePicker = true
                }
                Button(episode.archived ? "恢复档案" : "归档病症", systemImage: "archivebox") { episode.archived.toggle(); save() }
                Button("删除档案", systemImage: "trash", role: .destructive) { deleting = true }
            } label: { Image(systemName: "ellipsis").padding(8) }.accessibilityLabel("档案操作")
        }
        .safeAreaInset(edge: .bottom) { HealthAction(title: "添加资料") { add = true }.padding(22).background(HealthStyle.background.opacity(0.96)) }
        .sheet(isPresented: $add) { DocumentEditorView(episode: episode, defaultMember: episode.member) }
        .sheet(isPresented: $showMergePicker) {
            NavigationStack {
                List {
                    if mergeTargets.isEmpty {
                        Text("暂无其他可合并的病症档案。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(mergeTargets) { target in
                            Button {
                                showMergePicker = false
                                mergeInto(target)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(target.name).foregroundStyle(HealthStyle.ink)
                                    Text("\(target.category.rawValue) · \(target.documentList.count) 份资料")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("合并到其他病症")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showMergePicker = false } }
                }
            }
            .tint(HealthStyle.sage)
        }
        .alert("重命名档案", isPresented: $rename) {
            TextField("档案名称", text: $name)
            Button("取消", role: .cancel) { }
            Button("保存") { if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { episode.name = name; save() } }
        }
        .confirmationDialog("删除此档案及全部资料？此操作无法撤销。", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除全部资料", role: .destructive) {
                let ids = episode.documentList.map(\.id)
                context.delete(episode)
                do { try context.save(); Task { for id in ids { await HealthReminders.cancel(documentID: id) } }; dismiss() }
                catch { context.rollback(); self.error = error.localizedDescription }
            }
        }.healthError($error)
    }

    private func loadMergeTargets() {
        let currentID = episode.id
        let descriptor = FetchDescriptor<HealthEpisode>(
            predicate: #Predicate { $0.id != currentID },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        mergeTargets = (try? context.fetch(descriptor)) ?? []
    }

    private func documentSubtitle(_ document: HealthDocument) -> String {
        if document.kind == .prescription {
            return "\(document.medications.count) 种药品" + (document.institution.isEmpty ? "" : " · \(document.institution)")
        }
        let parts = [document.institution, document.department, document.diagnosis].filter { !$0.isEmpty }
        return parts.isEmpty ? "就诊记录" : parts.joined(separator: " · ")
    }

    private func mergeInto(_ target: HealthEpisode) {
        for document in episode.documentList {
            document.episode = target
        }
        target.updatedAt = max(target.updatedAt, episode.updatedAt)
        context.delete(episode)
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            self.error = error.localizedDescription
        }
    }

    private func save() { do { try context.save() } catch { context.rollback(); self.error = error.localizedDescription } }
}
