import SwiftUI
import SwiftData
import UserNotifications

struct HealthRootView: View {
    @ObservedObject private var route = HealthNotificationRoute.shared
    @Query private var documents: [HealthDocument]
    @State private var openedDocument: HealthDocument?
    @State private var missingDocument = false
    @State private var selectedTab = 0
    @State private var add = false
    @State private var reminderRefresh = 0
    private var tabSelection: Binding<Int> {
        Binding(get: { selectedTab }, set: { tab in
            if tab == 1 { add = true }
            else { selectedTab = tab }
        })
    }
    private func routeNotification() {
        guard let id = route.documentID else { return }
        if let document = documents.first(where: { $0.id == id }) { openedDocument = document }
        else { missingDocument = true }
        route.documentID = nil
    }
    var body: some View {
        TabView(selection: tabSelection) {
            NavigationStack { HealthHomeView(reminderRefresh: reminderRefresh) }
                .tabItem { Label("首页", systemImage: "house") }.tag(0)
            Color.clear
                .tabItem { Label("扫描", systemImage: "plus.viewfinder") }.tag(1)
                .accessibilityIdentifier("addHealthDocument")
            NavigationStack { HealthSettingsView() }
                .tabItem { Label("设置", systemImage: "slider.horizontal.3") }.tag(2)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: add)
        .sheet(isPresented: $add, onDismiss: { reminderRefresh += 1 }) { DocumentEditorView() }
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
    var reminderRefresh = 0
    @Namespace private var cards
    @Environment(\.scenePhase) private var scenePhase
    @State private var nextReminderDate: Date?
    @State private var nextReminderDocument: HealthDocument?
    @Query(sort: \HealthEpisode.updatedAt, order: .reverse) private var episodes: [HealthEpisode]
    @State private var search = ""
    @State private var showSearch = false
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var filtered: [HealthEpisode] {
        episodes.filter { episode in
            search.isEmpty || episode.name.localizedCaseInsensitiveContains(search) ||
            episode.documents.contains { $0.title.localizedCaseInsensitiveContains(search) || $0.extractedText.localizedCaseInsensitiveContains(search) || $0.medications.contains { $0.name.localizedCaseInsensitiveContains(search) } }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("健康助手").font(.system(size: 28, weight: .bold))
                    Spacer()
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
                if showSearch {
                    TextField("搜索病症、药名或资料内容", text: $search)
                        .focused($searchFocused).submitLabel(.search)
                        .padding(14).background(HealthStyle.background, in: RoundedRectangle(cornerRadius: 12))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let date = nextReminderDate, let document = nextReminderDocument {
                    NavigationLink { HealthDocumentDetailView(document: document) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bell")
                            Text(HealthDate.time(date) + " 用药提醒").font(.subheadline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(HealthStyle.muted)
                        }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 19))
                    }.buttonStyle(HealthPressStyle())
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("最近记录").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("按病症整理").font(.caption).foregroundStyle(HealthStyle.muted)
                }.padding(.top, 14)
                if episodes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("从一份病历或药方开始").font(.subheadline)
                        Text("扫描、导入照片或手动记录，保存后在这里查找。")
                            .font(.subheadline).foregroundStyle(HealthStyle.muted)
                    }.padding(.vertical, 16)
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { episode in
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
        .task(id: reminderRefresh) { await refreshNextReminder() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refreshNextReminder() } } }
    }
    private func refreshNextReminder() async {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let documents = episodes.flatMap(\.documents)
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
                .frame(width: 3, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(episode.name).font(.system(size: 17, weight: .medium)).lineLimit(2)
                Text("\(episode.documents.count) 份资料 · \(HealthDate.short(episode.updatedAt))")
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
    @Bindable var episode: HealthEpisode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter = "全部"
    @State private var prescriptionFilter = "当前药方"
    @State private var add = false
    @State private var rename = false
    @State private var name = ""
    @State private var deleting = false
    @State private var error: String?
    private var documents: [HealthDocument] {
        episode.documents.filter { document in
            guard filter == "全部" || document.kind.rawValue == filter else { return false }
            return filter != "药方" || document.historical == (prescriptionFilter == "历史药方")
        }.sorted { $0.date > $1.date }
    }
    private var dates: [Date] { Array(Set(documents.map { Calendar.current.startOfDay(for: $0.date) })).sorted(by: >) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(episode.name).font(.system(size: 31, weight: .bold))
                    Text("\(HealthDate.short(episode.createdAt))建立 · \(episode.documents.count) 份资料")
                        .font(.subheadline).foregroundStyle(HealthStyle.muted)
                }
                Picker("资料类型", selection: $filter) { ForEach(["全部", "病历", "药方"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
                if filter == "药方" {
                    Picker("药方状态", selection: $prescriptionFilter) {
                        Text("当前药方").tag("当前药方")
                        Text("历史药方").tag("历史药方")
                    }.pickerStyle(.segmented)
                }
                if documents.isEmpty { ContentUnavailableView("还没有\(filter == "全部" ? "资料" : filter)", systemImage: "doc.badge.plus", description: Text("添加照片或手动填写，建立完整就诊记录。")) }
                ForEach(dates, id: \.self) { date in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(HealthDate.section(date)).font(.subheadline).foregroundStyle(HealthStyle.muted)
                        ForEach(documents.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }) { document in
                            NavigationLink { HealthDocumentDetailView(document: document).modifier(HealthNavigationDestination(id: document.id, namespace: cards)) } label: {
                                HStack(spacing: 18) {
                                    DocumentThumbnail(document: document)
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(document.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(HealthStyle.ink)
                                        Text(document.kind == .prescription ? "\(document.medications.count) 种药品" : document.institution.isEmpty ? "就诊记录" : document.institution)
                                            .font(.caption).foregroundStyle(HealthStyle.muted)
                                        HealthBadge(text: document.kind == .prescription ? document.historical ? "历史药方" : "当前药方" : document.extractedText.isEmpty ? "手动记录" : "已识别")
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
                Button("重命名", systemImage: "pencil") { name = episode.name; rename = true }
                Button(episode.archived ? "恢复档案" : "归档病症", systemImage: "archivebox") { episode.archived.toggle(); save() }
                Button("删除档案", systemImage: "trash", role: .destructive) { deleting = true }
            } label: { Image(systemName: "ellipsis").padding(8) }.accessibilityLabel("档案操作")
        }
        .safeAreaInset(edge: .bottom) { HealthAction(title: "添加资料") { add = true }.padding(22).background(HealthStyle.background.opacity(0.96)) }
        .sheet(isPresented: $add) { DocumentEditorView(episode: episode) }
        .alert("重命名档案", isPresented: $rename) {
            TextField("档案名称", text: $name)
            Button("取消", role: .cancel) { }
            Button("保存") { if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { episode.name = name; save() } }
        }
        .confirmationDialog("删除此档案及全部资料？此操作无法撤销。", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除全部资料", role: .destructive) {
                let ids = episode.documents.map(\.id)
                context.delete(episode)
                do { try context.save(); Task { for id in ids { await HealthReminders.cancel(documentID: id) } }; dismiss() }
                catch { context.rollback(); self.error = error.localizedDescription }
            }
        }.healthError($error)
    }
    private func save() { do { try context.save() } catch { context.rollback(); self.error = error.localizedDescription } }
}
