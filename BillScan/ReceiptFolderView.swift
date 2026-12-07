import SwiftUI
import SwiftData
import UIKit
import VisionKit

// ── 筛选条件 ──

enum DateFilterOption: String, CaseIterable, Codable {
    case all = "全部时间"
    case last7 = "最近7天"
    case last30 = "最近30天"
    case last90 = "最近3个月"
    case thisYear = "今年"
    case lastYear = "去年"
    case custom = "自定义"
}

enum SortOption: String, CaseIterable, Codable {
    case newest = "最新在前"
    case oldest = "最旧在前"
    case amountDesc = "金额从高到低"
    case amountAsc = "金额从低到高"
}

enum GroupingOption: String, CaseIterable, Codable {
    case category = "按分类"
    case month = "按时间线"
}

struct ReceiptFilter: Codable, Equatable {
    var dateOption: DateFilterOption = .all
    var customStart: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var customEnd: Date = Date()
    var minAmount: String = ""
    var maxAmount: String = ""
    var sort: SortOption = .newest
    var grouping: GroupingOption = .category

    var isActive: Bool {
        dateOption != .all || !minAmount.isEmpty || !maxAmount.isEmpty || sort != .newest || grouping != .category
    }

    func dateInterval() -> DateInterval? {
        let cal = Calendar.current
        let now = Date()
        switch dateOption {
        case .all:
            return nil
        case .last7:
            return DateInterval(start: cal.date(byAdding: .day, value: -7, to: now) ?? now, end: now)
        case .last30:
            return DateInterval(start: cal.date(byAdding: .day, value: -30, to: now) ?? now, end: now)
        case .last90:
            return DateInterval(start: cal.date(byAdding: .month, value: -3, to: now) ?? now, end: now)
        case .thisYear:
            let start = cal.date(from: cal.dateComponents([.year], from: now)) ?? now
            return DateInterval(start: start, end: now)
        case .lastYear:
            let thisYearStart = cal.date(from: cal.dateComponents([.year], from: now)) ?? now
            let lastYearStart = cal.date(byAdding: .year, value: -1, to: thisYearStart) ?? now
            return DateInterval(start: lastYearStart, end: thisYearStart)
        case .custom:
            let start = cal.startOfDay(for: customStart)
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: customEnd)) ?? customEnd
            return DateInterval(start: start, end: max(start, end))
        }
    }
}

/// 保存的常用筛选（含成员/分类选择）
struct SavedFilter: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var filter: ReceiptFilter
    var category: String?
    var memberID: UUID?
}

struct ReceiptFolderView: View {
    @Query(sort: \Receipt.createdAt, order: .reverse) private var receipts: [Receipt]
    @Query(sort: \Category.createdAt) private var userCategories: [Category]
    @Query(sort: \Member.createdAt) private var members: [Member]
    @State private var selectedReceipt: Receipt?
    @State private var searchText = ""
    @State private var selectedCategory: String? = nil
    @State private var selectedMemberID: UUID? = nil
    @AppStorage("defaultMemberID") private var defaultMemberID = ""
    @State private var hasAppliedDefaultMember = false
    @State private var filter = ReceiptFilter()
    @State private var showFilterSheet = false
    @State private var savedFilters: [SavedFilter] = []
    @State private var showBatchShare = false
    @State private var batchShareItems: [Any] = []
    @Binding var showTabBar: Bool

    // 批量选择/删除
    @State private var isSelecting = false
    @State private var selectedIDs = Set<UUID>()
    @State private var showBatchDeleteConfirm = false
    @State private var pendingDeleteReceipt: Receipt?

    // 扫描相关状态
    @State private var showScanningOptions = false
    @State private var showImagePicker = false
    @State private var showDocumentScanner = false
    @State private var pickerSourceType: UIImagePickerController.SourceType = .camera
    @State private var selectedImage: UIImage?
    @State private var shouldAutoCropSelectedPhoto = false
    @State private var navigateToCapture = false

    // 悬浮按钮位置
    @State private var fabPosition: CGPoint = CGPoint(x: UIScreen.main.bounds.width - 50, y: UIScreen.main.bounds.height - 180)
    @GestureState private var dragOffset: CGSize = .zero

    // 滚动时隐藏悬浮按钮
    @State private var hideFab = false
    @State private var lastScrollOffset: CGFloat?
    @State private var fabShowTask: DispatchWorkItem?

    // ── 详情打开动画相关状态 ──
    @State private var showOpenAnimation = false
    @State private var showEnvelope = false
    @State private var envelopeIsOpen = false
    @State private var billInEnvelope = false
    @State private var animationOffset: CGSize = .zero
    @State private var animationScale: CGFloat = 1.0
    @State private var animationOpacity: Double = 0
    @State private var envelopeOffset: CGSize = .zero
    @State private var openingImage: UIImage? = nil

    @Environment(\.modelContext) private var modelContext

    // 所有分类 (包含图标)
    private var allCategoryItems: [CategoryItem] {
        if userCategories.isEmpty {
            return [
                CategoryItem(name: "医疗", iconName: "medical.thermometer"),
                CategoryItem(name: "购物", iconName: "cart"),
                CategoryItem(name: "餐饮", iconName: "fork.knife")
            ]
        }
        return userCategories.map { CategoryItem(name: $0.name, iconName: $0.iconName) }
    }

    // 应用成员/分类/搜索/时间/金额筛选并排序
    private var filteredReceipts: [Receipt] {
        let interval = filter.dateInterval()
        let minAmount = Double(filter.minAmount)
        let maxAmount = Double(filter.maxAmount)

        var list = receipts.filter { receipt in
            let matchesMember = selectedMemberID == nil || receipt.memberID == selectedMemberID
            let matchesCategory = selectedCategory == nil || receipt.category == selectedCategory
            let matchesSearch = searchText.isEmpty || matches(receipt, keyword: searchText)
            let matchesDate = interval.map { $0.contains(receipt.date) } ?? true
            let matchesMin = minAmount.map { (receipt.amount ?? -1) >= $0 } ?? true
            let matchesMax = maxAmount.map { (receipt.amount ?? .greatestFiniteMagnitude) <= $0 } ?? true
            return matchesMember && matchesCategory && matchesSearch && matchesDate && matchesMin && matchesMax
        }

        switch filter.sort {
        case .newest: list.sort { $0.date > $1.date }
        case .oldest: list.sort { $0.date < $1.date }
        case .amountDesc: list.sort { ($0.amount ?? 0) > ($1.amount ?? 0) }
        case .amountAsc: list.sort { ($0.amount ?? 0) < ($1.amount ?? 0) }
        }
        return list
    }

    /// 分组：按分类（名称排序）或按时间线（保持排序顺序，按 年月 分段）
    private var sections: [(title: String, items: [Receipt])] {
        let list = filteredReceipts
        if filter.grouping == .category {
            let groups = Dictionary(grouping: list) { $0.category }
            return groups.keys.sorted().map { ($0, groups[$0] ?? []) }
        }
        var order: [String] = []
        var map: [String: [Receipt]] = [:]
        for receipt in list {
            let key = receipt.date.monthSectionString
            if map[key] == nil {
                order.append(key)
                map[key] = []
            }
            map[key]?.append(receipt)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    /// 全文搜索：标题、类型、分类、商家/医院、姓名、金额、OCR 原文
    private func matches(_ receipt: Receipt, keyword: String) -> Bool {
        if receipt.displayTitle.contains(keyword) { return true }
        if receipt.type.rawValue.contains(keyword) { return true }
        if receipt.category.contains(keyword) { return true }
        if receipt.merchantName?.contains(keyword) == true { return true }
        if receipt.patientName?.contains(keyword) == true { return true }
        if let amount = receipt.amount,
           String(format: "%.2f", amount).contains(keyword) || String(Int(amount)).contains(keyword) {
            return true
        }
        return receipt.extractedText.contains(keyword)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                AppTheme.bgSecondary.ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // ── 顶部标题
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("票夹")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(AppTheme.textPrimary)

                            if !receipts.isEmpty {
                                summaryLine
                                    .font(.system(size: 13))
                            }
                        }
                        Spacer()

                        if !members.isEmpty {
                            memberMenu
                        }

                        if !receipts.isEmpty {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isSelecting.toggle()
                                    selectedIDs.removeAll()
                                }
                            } label: {
                                Group {
                                    if isSelecting {
                                        Text("完成")
                                            .font(.system(size: 13, weight: .semibold))
                                    } else {
                                        Image(systemName: "checkmark.circle")
                                            .font(.system(size: 15, weight: .semibold))
                                    }
                                }
                                .foregroundColor(AppTheme.brandPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(AppTheme.brandPrimary.opacity(0.1))
                                .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 12)

                    // ── 搜索栏 + 筛选入口
                    HStack(spacing: 10) {
                        SearchBar(text: $searchText, placeholder: "搜索商家、金额、诊断或全文...")

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            showFilterSheet = true
                        } label: {
                            Image(systemName: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundColor(filter.isActive ? AppTheme.brandPrimary : AppTheme.textSecondary)
                                .frame(width: 40, height: 40)
                                .background(AppTheme.bgPrimary)
                                .clipShape(Circle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)

                    // ── 分类选择器
                    CategoryPicker(categories: allCategoryItems, selected: $selectedCategory)
                        .padding(.bottom, 14)

                    if receipts.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "folder")
                                .font(.system(size: 60, weight: .light))
                                .foregroundColor(AppTheme.textDisabled)
                            Text("暂无票据")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(AppTheme.textPrimary)
                            Text("点击右下角 + 扫描第一张票据")
                                .font(.system(size: 14))
                                .foregroundColor(AppTheme.textSecondary)
                        }
                        .frame(maxHeight: .infinity)
                    } else if sections.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 48, weight: .light))
                                .foregroundColor(AppTheme.textDisabled)
                            Text("没有找到匹配的票据")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(AppTheme.textPrimary)
                            Text("换个关键词，或清除分类筛选试试")
                                .font(.system(size: 14))
                                .foregroundColor(AppTheme.textSecondary)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(spacing: 20) {
                                ForEach(sections, id: \.title) { section in
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(alignment: .firstTextBaseline) {
                                            Text(section.title)
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundColor(AppTheme.textPrimary)
                                            Spacer()
                                            Text("\(section.items.count)张")
                                                .font(.system(size: 13))
                                                .foregroundColor(AppTheme.textDisabled)
                                        }
                                        .padding(.horizontal, 16)

                                        VStack(spacing: 10) {
                                            ForEach(section.items) { receipt in
                                                ReceiptRowCard(receipt: receipt)
                                                    .overlay(alignment: .topTrailing) {
                                                        if isSelecting {
                                                            Image(systemName: selectedIDs.contains(receipt.id) ? "checkmark.circle.fill" : "circle")
                                                                .font(.system(size: 22))
                                                                .foregroundColor(selectedIDs.contains(receipt.id) ? AppTheme.brandPrimary : AppTheme.textDisabled)
                                                                .padding(10)
                                                                .transition(.scale.combined(with: .opacity))
                                                        }
                                                    }
                                                    .onTapGesture {
                                                        if isSelecting {
                                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                            if selectedIDs.contains(receipt.id) {
                                                                selectedIDs.remove(receipt.id)
                                                            } else {
                                                                selectedIDs.insert(receipt.id)
                                                            }
                                                        } else {
                                                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                            startOpeningAnimation(for: receipt)
                                                        }
                                                    }
                                                    .contextMenu {
                                                        if !isSelecting {
                                                            Button(role: .destructive) {
                                                                pendingDeleteReceipt = receipt
                                                            } label: {
                                                                Label("删除", systemImage: "trash")
                                                            }
                                                        }
                                                    }
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }
                            .padding(.bottom, isSelecting ? 110 : 32)
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: ScrollOffsetKey.self,
                                        value: proxy.frame(in: .named("receiptScroll")).minY
                                    )
                                }
                            )
                        }
                        .coordinateSpace(name: "receiptScroll")
                        .onPreferenceChange(ScrollOffsetKey.self) { offset in
                            handleScroll(offset)
                        }
                    }
                }

                // ── 悬浮按钮
                if !isSelecting {
                Button(action: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    showScanningOptions = true
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 48, height: 48)
                        .background(
                            Circle()
                                .fill(AppTheme.brandPrimary)
                                .shadow(color: AppTheme.brandPrimary.opacity(0.4), radius: 12, x: 0, y: 6)
                        )
                }
                .position(x: fabPosition.x + dragOffset.width, y: fabPosition.y + dragOffset.height)
                .opacity(hideFab ? 0 : 1)
                .scaleEffect(hideFab ? 0.85 : 1)
                .allowsHitTesting(!hideFab)
                .gesture(
                    DragGesture()
                        .updating($dragOffset) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            let screen = UIScreen.main.bounds
                            let padding: CGFloat = 30
                            var newX = fabPosition.x + value.translation.width
                            var newY = fabPosition.y + value.translation.height
                            newX = min(max(newX, padding), screen.width - padding)
                            newY = min(max(newY, padding), screen.height - padding - 80)
                            fabPosition = CGPoint(x: newX, y: newY)
                        }
                )
                .confirmationDialog("选择图片来源", isPresented: $showScanningOptions, titleVisibility: .visible) {
                    if VNDocumentCameraViewController.isSupported {
                        Button("扫描文稿") { showDocumentScanner = true }
                    }
                    Button("拍照") {
                        shouldAutoCropSelectedPhoto = false
                        pickerSourceType = .camera
                        showImagePicker = true
                    }
                    Button("从相册选择") {
                        shouldAutoCropSelectedPhoto = true
                        pickerSourceType = .photoLibrary
                        showImagePicker = true
                    }
                    Button("取消", role: .cancel) {}
                }
                }
            }
            .overlay(alignment: .bottom) {
                // ── 批量删除操作栏
                if isSelecting {
                    HStack(spacing: 16) {
                        Button {
                            let visibleIDs = Set(filteredReceipts.map(\.id))
                            if selectedIDs == visibleIDs {
                                selectedIDs.removeAll()
                            } else {
                                selectedIDs = visibleIDs
                            }
                        } label: {
                            Text(selectedIDs == Set(filteredReceipts.map(\.id)) && !selectedIDs.isEmpty ? "取消全选" : "全选")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(AppTheme.textPrimary)
                        }

                        Text("已选 \(selectedIDs.count)")
                            .font(.system(size: 13))
                            .foregroundColor(AppTheme.textSecondary)

                        Spacer()

                        // 批量修改分类
                        Menu {
                            ForEach(allCategoryItems) { cat in
                                Button(cat.name) { batchAssignCategory(cat.name) }
                            }
                        } label: {
                            Image(systemName: "tag")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(selectedIDs.isEmpty ? AppTheme.textDisabled : AppTheme.textPrimary)
                        }
                        .disabled(selectedIDs.isEmpty)

                        // 批量修改成员
                        Menu {
                            Button("不指定") { batchAssignMember(nil) }
                            ForEach(members) { member in
                                Button(member.name) { batchAssignMember(member.id) }
                            }
                        } label: {
                            Image(systemName: "person")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(selectedIDs.isEmpty ? AppTheme.textDisabled : AppTheme.textPrimary)
                        }
                        .disabled(selectedIDs.isEmpty)

                        // 批量导出
                        Button {
                            batchExport()
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(selectedIDs.isEmpty ? AppTheme.textDisabled : AppTheme.textPrimary)
                        }
                        .disabled(selectedIDs.isEmpty)

                        // 批量删除
                        Button {
                            showBatchDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(selectedIDs.isEmpty ? AppTheme.textDisabled : .red)
                        }
                        .disabled(selectedIDs.isEmpty)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.1), radius: 12, x: 0, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .confirmationDialog(
                "将删除 \(selectedIDs.count) 张票据，删除后不可恢复",
                isPresented: $showBatchDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除 \(selectedIDs.count) 张", role: .destructive) {
                    deleteSelectedReceipts()
                }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog(
                "删除这张票据？删除后不可恢复",
                isPresented: Binding(
                    get: { pendingDeleteReceipt != nil },
                    set: { if !$0 { pendingDeleteReceipt = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let receipt = pendingDeleteReceipt {
                        deleteReceipt(receipt)
                    }
                    pendingDeleteReceipt = nil
                }
                Button("取消", role: .cancel) { pendingDeleteReceipt = nil }
            }
            .overlay {
                // 详情页覆盖层：与信封动画同层级，保证过渡连贯
                if let receipt = selectedReceipt {
                    ReceiptDetailView(receipt: receipt, onClose: closeDetail)
                        .transition(.asymmetric(
                            insertion: .opacity,
                            removal: .move(edge: .bottom).combined(with: .opacity)
                        ))
                        .zIndex(150)
                }
            }
            .overlay(
                ZStack {
                    if showOpenAnimation {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                            .onTapGesture {
                                // 防止误触关闭动画中的背景
                            }
                        
                        ZStack {
                            if showEnvelope {
                                EnvelopeView(isOpen: envelopeIsOpen)
                                    .offset(envelopeOffset)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .opacity
                                    ))
                            }
                            
                            if let image = openingImage {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 180)
                                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusMd))
                                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)
                                    .offset(animationOffset)
                                    .scaleEffect(animationScale)
                                    .opacity(animationOpacity)
                                    .zIndex(billInEnvelope ? -1 : 1)
                            }
                        }
                    }
                }
                .zIndex(200)
            )
            .toolbar(.hidden)
            .sheet(isPresented: $showImagePicker) {
                ImagePicker(image: $selectedImage, sourceType: pickerSourceType)
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showDocumentScanner) {
                DocumentScannerView { images in
                    selectedImage = DocumentScanComposer.compose(images: images)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showFilterSheet) {
                FilterSheetView(
                    filter: $filter,
                    selectedCategory: $selectedCategory,
                    selectedMemberID: $selectedMemberID,
                    savedFilters: $savedFilters,
                    categories: allCategoryItems,
                    members: members
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showBatchShare) {
                ShareSheet(items: batchShareItems)
            }
            .navigationDestination(isPresented: $navigateToCapture) {
                CaptureReceiptView(showTabBar: $showTabBar, initialImage: selectedImage, isPushed: true)
            }
            .onChange(of: selectedImage) { _, newValue in
                guard let image = newValue else { return }
                if shouldAutoCropSelectedPhoto {
                    shouldAutoCropSelectedPhoto = false
                    DocumentImageProcessor.autoCropIfNeeded(image: image) { processedImage in
                        selectedImage = processedImage
                    }
                    return
                }
                navigateToCapture = true
            }
            .onChange(of: savedFilters) { _, _ in
                persistSavedFilters()
            }
            .onAppear {
                showTabBar = true
                insertMockDataIfNeeded()
                loadSavedFilters()
                // 首次进入默认选中设置的默认成员，没设置则显示全部
                if !hasAppliedDefaultMember {
                    hasAppliedDefaultMember = true
                    if let uuid = UUID(uuidString: defaultMemberID), members.contains(where: { $0.id == uuid }) {
                        selectedMemberID = uuid
                    }
                }
                // 选中的成员被删除后回到“全部”
                if let selected = selectedMemberID, !members.contains(where: { $0.id == selected }) {
                    selectedMemberID = nil
                }
            }
        }
    }

    private func startOpeningAnimation(for receipt: Receipt) {
        openingImage = UIImage(data: receipt.imageData)
        showTabBar = false

        // 1. 信封带着票据升起（初始状态先摆好，再触发过渡）
        envelopeOffset = .zero
        billInEnvelope = true
        animationOffset = CGSize(width: 0, height: 40)
        animationScale = 0.5
        animationOpacity = 0
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            showOpenAnimation = true
            showEnvelope = true
            animationOpacity = 1.0
        }

        // 2. 打开封盖
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                envelopeIsOpen = true
            }
        }

        // 3. 票据钻出
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            billInEnvelope = false
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                animationOffset = CGSize(width: 0, height: -140)
                animationScale = 1.05
            }
        }

        // 4. 票据继续放大“变成”详情页头图，详情页同步淡入、信封淡出——一段动画直达详情
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            let screen = UIScreen.main.bounds
            withAnimation(.easeInOut(duration: 0.35)) {
                selectedReceipt = receipt
                animationOffset = CGSize(width: 0, height: -(screen.height / 2 - 200))
                animationScale = screen.width / 180
                animationOpacity = 0
                showEnvelope = false
            }

            // 5. 清理动画状态
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                showOpenAnimation = false
                envelopeIsOpen = false
                billInEnvelope = false
                openingImage = nil
                animationOffset = .zero
                animationScale = 1.0
                envelopeOffset = .zero
            }
        }
    }

    private func closeDetail() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
            selectedReceipt = nil
        }
        showTabBar = true
    }

    private func deleteReceipt(_ receipt: Receipt) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation {
            modelContext.delete(receipt)
            try? modelContext.save()
        }
    }

    private func deleteSelectedReceipts() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation {
            for receipt in receipts where selectedIDs.contains(receipt.id) {
                modelContext.delete(receipt)
            }
            try? modelContext.save()
            selectedIDs.removeAll()
            isSelecting = false
        }
    }

    private func batchAssignCategory(_ name: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        for receipt in receipts where selectedIDs.contains(receipt.id) {
            receipt.category = name
        }
        try? modelContext.save()
        withAnimation {
            selectedIDs.removeAll()
            isSelecting = false
        }
    }

    private func batchAssignMember(_ memberID: UUID?) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        for receipt in receipts where selectedIDs.contains(receipt.id) {
            receipt.memberID = memberID
        }
        try? modelContext.save()
        withAnimation {
            selectedIDs.removeAll()
            isSelecting = false
        }
    }

    private func batchExport() {
        let images = receipts
            .filter { selectedIDs.contains($0.id) }
            .compactMap { UIImage(data: $0.imageData) }
        guard !images.isEmpty else { return }
        batchShareItems = images
        showBatchShare = true
    }

    private func loadSavedFilters() {
        guard let data = UserDefaults.standard.data(forKey: "savedReceiptFilters"),
              let list = try? JSONDecoder().decode([SavedFilter].self, from: data) else { return }
        savedFilters = list
    }

    private func persistSavedFilters() {
        guard let data = try? JSONEncoder().encode(savedFilters) else { return }
        UserDefaults.standard.set(data, forKey: "savedReceiptFilters")
    }

    /// 顶部统计：数量灰色，合计金额用品牌色突出；跟随当前选中的成员
    private var summaryLine: Text {
        let visible = receipts.filter { selectedMemberID == nil || $0.memberID == selectedMemberID }
        let total = visible.compactMap(\.amount).reduce(0, +)
        let count = Text("\(visible.count)张票据").foregroundColor(AppTheme.textSecondary)
        guard total > 0 else { return count }
        return count
            + Text(" · ").foregroundColor(AppTheme.textSecondary)
            + Text("¥\(String(format: "%.2f", total))")
                .foregroundColor(AppTheme.brandPrimary)
                .fontWeight(.semibold)
    }

    private var memberMenu: some View {
        Menu {
            Button {
                selectedMemberID = nil
            } label: {
                if selectedMemberID == nil {
                    Label("全部成员", systemImage: "checkmark")
                } else {
                    Text("全部成员")
                }
            }
            ForEach(members) { member in
                Button {
                    selectedMemberID = member.id
                } label: {
                    if selectedMemberID == member.id {
                        Label(member.name, systemImage: "checkmark")
                    } else {
                        Text(member.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 14))
                Text(members.first { $0.id == selectedMemberID }?.name ?? "全部成员")
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundColor(selectedMemberID == nil ? AppTheme.textSecondary : AppTheme.brandPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selectedMemberID == nil ? AppTheme.bgPrimary : AppTheme.brandPrimary.opacity(0.1))
            .clipShape(Capsule())
        }
    }

    private func handleScroll(_ offset: CGFloat) {
        defer { lastScrollOffset = offset }
        guard let last = lastScrollOffset, abs(offset - last) > 5 else { return }
        if !hideFab {
            withAnimation(.easeOut(duration: 0.2)) { hideFab = true }
        }
        fabShowTask?.cancel()
        let task = DispatchWorkItem {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { hideFab = false }
        }
        fabShowTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: task)
    }

    private func insertMockDataIfNeeded() {
        // 初始化默认分类
        if userCategories.isEmpty {
            let defaults = ["医疗", "购物", "餐饮"]
            for name in defaults {
                modelContext.insert(Category(name: name))
            }
            try? modelContext.save()
        }
    }
}

// ── 滚动偏移监听（用于滚动时隐藏悬浮按钮）
private struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// ── 横向列表卡片
struct ReceiptRowCard: View {
    let receipt: Receipt
    @State private var uiImage: UIImage?
    
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let image = uiImage {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(AppTheme.bgSecondary)
                        .overlay(Image(systemName: "doc.text").foregroundColor(AppTheme.textDisabled))
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppTheme.divider, lineWidth: 0.5)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(receipt.displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
                    .lineLimit(1)

                if !receipt.displaySubtitle.isEmpty {
                    Text(receipt.displaySubtitle)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                HStack {
                    Text(receipt.date.compactDateString)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textDisabled)
                    Spacer()
                    if let amount = receipt.amount {
                        Text("¥\(String(format: "%.2f", amount))")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(AppTheme.textPrimary)
                    }
                }
            }
            Spacer()
        }
        .padding(12)
        .modernCardStyle()
        .onAppear {
            uiImage = UIImage(data: receipt.imageData)
        }
    }
}

// 票据详情页
struct ReceiptDetailView: View {
    let receipt: Receipt
    var onClose: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Category.createdAt) private var categories: [Category]
    @Query(sort: \Member.createdAt) private var members: [Member]
    @State private var uiImage: UIImage?
    @State private var showShareSheet = false
    @State private var shareItems: [Any] = []
    @State private var showFullScreen = false
    @State private var showRawText = false
    @State private var showAllFields = false
    @State private var showReRecognizeConfirm = false
    @State private var isReRecognizing = false
    @State private var showDeleteConfirm = false
    @State private var isSummarizing = false
    @State private var dragBackOffset: CGFloat = 0

    // ── 编辑状态 ──
    @State private var isEditing = false
    @State private var editKeys: [String] = []
    @State private var draftFields: [String: String] = [:]
    @State private var draftAmount = ""
    @State private var draftCategory = ""
    @State private var draftMemberID: UUID?
    @State private var draftItems = ""
    @State private var customDrafts: [CustomFieldDraft] = []

    struct CustomFieldDraft: Identifiable {
        let id = UUID()
        var key = ""
        var value = ""
    }

    /// 同一信息的别名字段组：编辑其一，同步更新组内其他已存在的键
    private static let aliasGroups: [[String]] = [
        ["商家名称", "医疗机构", "医院", "门店名称", "商户名称"],
        ["病人姓名", "姓名"]
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.bgPrimary.ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 0) {
                    // ── Hero 图区域（压缩高度，让详情首屏可见更多）
                    ZStack(alignment: .top) {
                        if let image = uiImage {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: UIScreen.main.bounds.width, height: 240)
                                .clipped()
                                .contentShape(Rectangle())
                                .onTapGesture { showFullScreen = true }
                                .overlay(alignment: .bottomTrailing) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                                            .font(.system(size: 10, weight: .semibold))
                                        Text("查看大图")
                                            .font(.system(size: 11, weight: .medium))
                                    }
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.35), in: Capsule())
                                    .padding(.trailing, 12)
                                    .padding(.bottom, 34)
                                    .allowsHitTesting(false)
                                }
                        } else {
                            ZStack {
                                Rectangle().fill(AppTheme.bgSecondary)
                                Image(systemName: "doc.text.fill")
                                    .font(.system(size: 60))
                                    .foregroundColor(AppTheme.brandPrimary.opacity(0.15))
                            }
                            .frame(width: UIScreen.main.bounds.width, height: 240)
                        }

                        // 顶部按钮
                        HStack(spacing: 10) {
                            Button {
                                if let onClose {
                                    onClose()
                                } else {
                                    dismiss()
                                }
                            } label: {
                                Image(systemName: "chevron.left")
                                    .foregroundColor(.white)
                                    .font(.system(size: 16, weight: .semibold))
                                    .frame(width: 36, height: 36)
                                    .background(Color.black.opacity(0.35))
                                    .clipShape(Circle())
                            }
                            Spacer()
                            if !isEditing {
                                Button { beginEdit() } label: {
                                    Image(systemName: "pencil")
                                        .foregroundColor(.white)
                                        .font(.system(size: 16, weight: .semibold))
                                        .frame(width: 36, height: 36)
                                        .background(Color.black.opacity(0.35))
                                        .clipShape(Circle())
                                }
                                Menu {
                                    Button { showFullScreen = true } label: {
                                        Label("查看大图", systemImage: "arrow.up.left.and.arrow.down.right")
                                    }
                                    Button { exportAsImage() } label: {
                                        Label("分享图片", systemImage: "square.and.arrow.up")
                                    }
                                    Button { exportAsPDF() } label: {
                                        Label("导出 PDF", systemImage: "doc.richtext")
                                    }
                                    Divider()
                                    Button { beginEdit() } label: {
                                        Label("编辑信息", systemImage: "pencil")
                                    }
                                    Menu {
                                        ForEach(categories) { cat in
                                            Button {
                                                receipt.category = cat.name
                                                try? modelContext.save()
                                            } label: {
                                                if receipt.category == cat.name {
                                                    Label(cat.name, systemImage: "checkmark")
                                                } else {
                                                    Text(cat.name)
                                                }
                                            }
                                        }
                                    } label: {
                                        Label("修改分类", systemImage: "tag")
                                    }
                                    if !members.isEmpty {
                                        Menu {
                                            Button {
                                                receipt.memberID = nil
                                                try? modelContext.save()
                                            } label: {
                                                if receipt.memberID == nil {
                                                    Label("不指定", systemImage: "checkmark")
                                                } else {
                                                    Text("不指定")
                                                }
                                            }
                                            ForEach(members) { member in
                                                Button {
                                                    receipt.memberID = member.id
                                                    try? modelContext.save()
                                                } label: {
                                                    if receipt.memberID == member.id {
                                                        Label(member.name, systemImage: "checkmark")
                                                    } else {
                                                        Text(member.name)
                                                    }
                                                }
                                            }
                                        } label: {
                                            Label("修改成员", systemImage: "person")
                                        }
                                    }
                                    Button { showReRecognizeConfirm = true } label: {
                                        Label("重新识别", systemImage: "arrow.triangle.2.circlepath")
                                    }
                                    Divider()
                                    Button(role: .destructive) { showDeleteConfirm = true } label: {
                                        Label("删除票据", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundColor(.white)
                                        .font(.system(size: 16, weight: .semibold))
                                        .frame(width: 36, height: 36)
                                        .background(Color.black.opacity(0.35))
                                        .clipShape(Circle())
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 52)
                    }
                    
                    // ── 信息卡片
                    VStack(alignment: .leading, spacing: 16) {
                        // 标签 + 日期
                        HStack(spacing: 8) {
                            Text(isEditing ? draftCategory : receipt.category)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(AppTheme.brandPrimary)
                                .cornerRadius(6)

                            if !isEditing, let memberName = memberName {
                                HStack(spacing: 3) {
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 10))
                                    Text(memberName)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                        .fixedSize()
                                }
                                .foregroundColor(AppTheme.brandPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AppTheme.brandPrimary.opacity(0.1))
                                .cornerRadius(6)
                            }

                            Spacer()

                            Text(receipt.date.chineseDateString)
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textDisabled)
                        }

                        // 标题 + 副标题
                        VStack(alignment: .leading, spacing: 4) {
                            Text(receipt.displayTitle)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(AppTheme.textPrimary)
                                .lineLimit(2)

                            if !receipt.displaySubtitle.isEmpty {
                                Text(receipt.displaySubtitle)
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.textSecondary)
                            }
                        }

                        // 金额（最重要的信息独占一行）
                        if isEditing {
                            TextField("金额", text: $draftAmount)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 20, weight: .bold))
                                .frame(width: 150)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppTheme.bgSecondary)
                                .cornerRadius(10)
                        } else if let amount = receipt.amount {
                            Text("¥\(String(format: "%.2f", amount))")
                                .font(.system(size: 30, weight: .heavy))
                                .foregroundColor(AppTheme.brandPrimary)
                        }

                        // AI 摘要
                        if !isEditing {
                            aiSummarySection
                        }

                        // 编辑模式下的分类选择
                        if isEditing {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(categories) { cat in
                                        Button {
                                            draftCategory = cat.name
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: cat.iconName)
                                                    .font(.system(size: 12))
                                                Text(cat.name)
                                                    .font(.system(size: 13))
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(draftCategory == cat.name ? AppTheme.brandPrimary : AppTheme.bgSecondary)
                                            .foregroundColor(draftCategory == cat.name ? .white : AppTheme.textPrimary)
                                            .cornerRadius(8)
                                        }
                                    }
                                }
                            }
                        }

                        // 编辑模式下的成员选择
                        if isEditing, !members.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    editMemberChip(title: "不指定", id: nil)
                                    ForEach(members) { member in
                                        editMemberChip(title: member.name, id: member.id)
                                    }
                                }
                            }
                        }

                        // 识别字段
                        if isEditing {
                            VStack(spacing: 16) {
                                ForEach(editKeys, id: \.self) { key in
                                    FieldRow(label: key, text: Binding(
                                        get: { draftFields[key] ?? "" },
                                        set: { draftFields[key] = $0 }
                                    ))
                                }

                                // 自定义字段
                                ForEach($customDrafts) { $field in
                                    HStack(spacing: 8) {
                                        TextField("字段名", text: $field.key)
                                            .font(.system(size: 15))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 12)
                                            .background(AppTheme.bgSecondary)
                                            .cornerRadius(10)
                                            .frame(width: 110)

                                        TextField("内容", text: $field.value)
                                            .font(.system(size: 15))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 12)
                                            .background(AppTheme.bgSecondary)
                                            .cornerRadius(10)

                                        Button {
                                            customDrafts.removeAll { $0.id == field.id }
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .font(.system(size: 20))
                                                .foregroundColor(.red.opacity(0.7))
                                        }
                                    }
                                }

                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation { customDrafts.append(CustomFieldDraft()) }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "plus.circle")
                                        Text("添加字段")
                                    }
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(AppTheme.brandPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(AppTheme.brandPrimary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5]))
                                    )
                                }
                            }
                        } else if !detailFields.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(visibleDetailFields.enumerated()), id: \.offset) { index, item in
                                    HStack(alignment: .top, spacing: 12) {
                                        Text(item.0)
                                            .font(.system(size: 13))
                                            .foregroundColor(AppTheme.textSecondary)
                                        Spacer()
                                        Text(item.1)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(AppTheme.textPrimary)
                                            .multilineTextAlignment(.trailing)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)

                                    if index < visibleDetailFields.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }

                                // 次要字段折叠
                                if detailFields.count > 6 {
                                    Divider().padding(.leading, 14)
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) { showAllFields.toggle() }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Text(showAllFields ? "收起" : "展开全部 \(detailFields.count) 项")
                                            Image(systemName: showAllFields ? "chevron.up" : "chevron.down")
                                                .font(.system(size: 10, weight: .semibold))
                                        }
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(AppTheme.brandPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                    }
                                }
                            }
                            .background(AppTheme.bgSecondary)
                            .cornerRadius(12)
                        }

                        // 检验项目
                        if isEditing {
                            if !draftItems.isEmpty || receipt.additionalFields?["检验项目详情"] != nil {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("检验项目（每行一条）")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(AppTheme.textSecondary)
                                    TextEditor(text: $draftItems)
                                        .font(.system(size: 13))
                                        .frame(minHeight: 120)
                                        .padding(8)
                                        .scrollContentBackground(.hidden)
                                        .background(AppTheme.bgSecondary)
                                        .cornerRadius(10)
                                }
                            }
                        } else if let items = receipt.additionalFields?["检验项目详情"], !items.isEmpty {
                            let lines = items.components(separatedBy: .newlines)
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("检验项目")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(AppTheme.textSecondary)
                                    Spacer()
                                    Text("\(lines.count)项")
                                        .font(.system(size: 12))
                                        .foregroundColor(AppTheme.textDisabled)
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 12)
                                .padding(.bottom, 4)

                                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                    labItemRow(line)
                                    if index < lines.count - 1 {
                                        Divider().padding(.leading, 14)
                                    }
                                }
                            }
                            .padding(.bottom, 4)
                            .background(AppTheme.bgSecondary)
                            .cornerRadius(12)
                        }

                        // 编辑操作按钮 / 识别原文
                        if isEditing {
                            VStack(spacing: 10) {
                                Button {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    saveEdit()
                                } label: {
                                    Text("保存修改")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(AppTheme.brandPrimary)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }

                                Button {
                                    withAnimation { isEditing = false }
                                } label: {
                                    Text("取消")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(AppTheme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                            }
                        } else if !receipt.extractedText.isEmpty {
                            Button { showRawText = true } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "doc.text.magnifyingglass")
                                        .font(.system(size: 16))
                                        .foregroundColor(AppTheme.brandPrimary)
                                    Text("查看识别原文")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(AppTheme.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(AppTheme.textDisabled)
                                }
                                .padding(14)
                                .background(AppTheme.bgSecondary)
                                .cornerRadius(12)
                            }
                        }

                        Spacer().frame(height: 60)
                    }
                    .padding(20)
                    .background(AppTheme.bgPrimary)
                    .cornerRadius(24, corners: [.topLeft, .topRight])
                    .offset(y: -24)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .navigationBarHidden(true)
        .offset(x: dragBackOffset)
        .simultaneousGesture(
            // 从左边缘右滑返回（自定义覆盖层没有系统返回手势）
            DragGesture(minimumDistance: 15, coordinateSpace: .global)
                .onChanged { value in
                    guard value.startLocation.x < 50,
                          value.translation.width > 0,
                          value.translation.width > abs(value.translation.height) else { return }
                    dragBackOffset = value.translation.width
                }
                .onEnded { value in
                    guard value.startLocation.x < 50 else { return }
                    if value.translation.width > 110 || value.predictedEndTranslation.width > 220 {
                        if let onClose {
                            onClose()
                        } else {
                            dismiss()
                        }
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
                            dragBackOffset = 0
                        }
                    }
                }
        )
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(items: shareItems)
        }
        .sheet(isPresented: $showRawText) {
            NavigationStack {
                ScrollView {
                    Text(receipt.extractedText)
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textPrimary)
                        .lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .navigationTitle("识别原文")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { showRawText = false }
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showFullScreen) {
            if let image = uiImage {
                FullScreenImageView(image: image)
            }
        }
        .confirmationDialog(
            "重新识别将覆盖当前的识别字段，图片不受影响",
            isPresented: $showReRecognizeConfirm,
            titleVisibility: .visible
        ) {
            Button("重新识别") { reRecognize() }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "删除这张票据？删除后不可恢复",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) { deleteSelf() }
            Button("取消", role: .cancel) {}
        }
        .overlay {
            if isReRecognizing {
                ZStack {
                    Color.black.opacity(0.15).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("重新识别中...")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AppTheme.textSecondary)
                    }
                    .padding(24)
                    .background(AppTheme.bgPrimary)
                    .cornerRadius(16)
                }
            }
        }
        .onAppear {
            uiImage = UIImage(data: receipt.imageData)
        }
    }

    /// 展示保存下来的识别字段：按常用顺序排列，隐藏内部字段，去掉值重复的别名字段（如 医院/医疗机构/商家名称）。
    private var detailFields: [(String, String)] {
        var fields = receipt.additionalFields ?? [:]

        // 旧数据键名归一（仅影响显示）：非医疗票据把医疗叫法换成通用叫法
        if receipt.type != .medical {
            if let value = fields.removeValue(forKey: "病人姓名") {
                fields["姓名"] = fields["姓名"] ?? value
            }
            for key in ["医疗机构", "医院"] {
                if let value = fields.removeValue(forKey: key) {
                    fields["商家名称"] = fields["商家名称"] ?? value
                }
            }
        }
        let hiddenKeys = Set(["分类", "票据类型", "AI结构化文本", "AI解析状态", "AI摘要", "模型版本", "解析模式", "明细信息", "项目数", "检验项目详情"])
        let preferredOrder = [
            "商家名称", "医疗机构", "医院", "门店名称", "商户名称",
            "总金额", "金额", "实付金额", "合计", "费用",
            "病人姓名", "姓名", "客户姓名", "乘客姓名",
            "性别", "年龄", "科室", "门诊号", "条码号",
            "时间", "日期", "开票时间",
            "临床诊断", "送检医生", "采集者",
            "单号", "票号", "订单号",
            "地址", "电话"
        ]
        let availableKeys = fields.keys.filter { !hiddenKeys.contains($0) }
        let orderedKeys = preferredOrder.filter { availableKeys.contains($0) }
            + availableKeys.filter { !preferredOrder.contains($0) }.sorted()

        var result: [(String, String)] = []
        var seenValues = Set<String>()
        for key in orderedKeys {
            guard let value = fields[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty, !seenValues.contains(value) else { continue }
            seenValues.insert(value)
            result.append((key, value))
        }
        return result
    }

    private var memberName: String? {
        members.first { $0.id == receipt.memberID }?.name
    }

    /// AI 摘要卡片：已有摘要直接展示（可重新生成），没有且配置了云模型时显示生成入口
    @ViewBuilder
    private var aiSummarySection: some View {
        if let summary = receipt.additionalFields?["AI摘要"], !summary.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.brandPrimary)
                    Text("AI 摘要")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.textSecondary)
                    Spacer()
                    if isSummarizing {
                        ProgressView().scaleEffect(0.7)
                    } else {
                        Button { generateSummary() } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(AppTheme.textDisabled)
                        }
                    }
                }
                Text(summary)
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textPrimary)
                    .lineSpacing(4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.brandPrimary.opacity(0.06))
            .cornerRadius(12)
        } else if LocalLLMService.shared.canProcessSelectedModel && !receipt.extractedText.isEmpty {
            Button { generateSummary() } label: {
                HStack(spacing: 6) {
                    if isSummarizing {
                        ProgressView().scaleEffect(0.8)
                        Text("正在生成摘要...")
                    } else {
                        Image(systemName: "sparkles")
                        Text("生成 AI 摘要")
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(AppTheme.brandPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AppTheme.brandPrimary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5]))
                )
            }
            .disabled(isSummarizing)
        }
    }

    private func generateSummary() {
        guard !isSummarizing, !receipt.extractedText.isEmpty else { return }
        isSummarizing = true
        LocalLLMService.shared.summarizeReceipt(receipt.extractedText) { summary in
            isSummarizing = false
            guard let summary, !summary.isEmpty else { return }
            var fields = receipt.additionalFields ?? [:]
            fields["AI摘要"] = summary
            receipt.additionalFields = fields
            try? modelContext.save()
        }
    }

    private func deleteSelf() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
        // 等关闭动画结束后再删除，避免详情页在过渡中访问已删除的模型
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            modelContext.delete(receipt)
            try? modelContext.save()
        }
    }

    private func exportAsPDF() {
        guard let image = uiImage else { return }
        let bounds = CGRect(origin: .zero, size: image.size)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { context in
            context.beginPage()
            image.draw(in: bounds)
        }
        let safeName = receipt.displayTitle.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pdf")
        do {
            try data.write(to: url)
            shareItems = [url]
            showShareSheet = true
        } catch {
            return
        }
    }

    /// 折叠状态下只显示前 6 个重要字段（detailFields 已按重要程度排序）
    private var visibleDetailFields: [(String, String)] {
        showAllFields ? detailFields : Array(detailFields.prefix(6))
    }

    private enum LabStatus {
        case high, low
    }

    private func labStatus(for line: String) -> LabStatus? {
        if line.contains("↑") || line.contains("偏高") { return .high }
        if line.contains("↓") || line.contains("偏低") { return .low }
        return nil
    }

    /// 检验项目行：异常项打偏高/偏低标签，参考值弱化显示
    private func labItemRow(_ line: String) -> some View {
        var main = line
        var reference: String?
        if let range = line.range(of: "参考") {
            main = String(line[..<range.lowerBound])
                .trimmingCharacters(in: CharacterSet(charactersIn: " ，,（("))
            reference = String(line[range.lowerBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: " ）)"))
        }
        let status = labStatus(for: line)

        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(main)
                    .font(.system(size: 13))
                    .foregroundColor(AppTheme.textPrimary)
                if let reference {
                    Text(reference)
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textDisabled)
                }
            }
            Spacer()
            if let status {
                Text(status == .high ? "偏高" : "偏低")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(status == .high ? .red : .blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((status == .high ? Color.red : Color.blue).opacity(0.1))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func reRecognize() {
        guard let image = uiImage, !isReRecognizing else { return }
        isReRecognizing = true
        OCRManager.shared.recognizeText(from: image) { text, type, fields in
            isReRecognizing = false
            receipt.extractedText = text
            receipt.type = type
            receipt.additionalFields = fields
            receipt.amount = Double(Self.firstValue(in: fields, keys: ["总金额", "金额", "实付金额", "合计", "费用"]) ?? "")
            receipt.merchantName = Self.firstValue(in: fields, keys: ["商家名称", "医疗机构", "医院", "门店名称", "商户名称"])
            receipt.patientName = Self.firstValue(in: fields, keys: ["病人姓名", "姓名", "客户姓名", "乘客姓名"])
            try? modelContext.save()
        }
    }

    private func editMemberChip(title: String, id: UUID?) -> some View {
        Button {
            draftMemberID = id
        } label: {
            HStack(spacing: 4) {
                Image(systemName: id == nil ? "person.slash" : "person.fill")
                    .font(.system(size: 12))
                Text(title)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(draftMemberID == id ? AppTheme.brandPrimary : AppTheme.bgSecondary)
            .foregroundColor(draftMemberID == id ? .white : AppTheme.textPrimary)
            .cornerRadius(8)
        }
    }

    private func beginEdit() {
        editKeys = detailFields.map(\.0)
        draftFields = Dictionary(uniqueKeysWithValues: detailFields)
        draftAmount = receipt.amount.map { String(format: "%.2f", $0) } ?? ""
        draftCategory = receipt.category
        draftMemberID = receipt.memberID
        draftItems = receipt.additionalFields?["检验项目详情"] ?? ""
        customDrafts = []
        withAnimation { isEditing = true }
    }

    private func saveEdit() {
        var fields = receipt.additionalFields ?? [:]

        for key in editKeys {
            let value = (draftFields[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // 别名字段（如 医院/医疗机构/商家名称）同步更新，避免详情与列表显示不一致
            let group = Self.aliasGroups.first { $0.contains(key) } ?? [key]
            for aliasKey in group where fields[aliasKey] != nil || aliasKey == key {
                if value.isEmpty {
                    fields.removeValue(forKey: aliasKey)
                } else {
                    fields[aliasKey] = value
                }
            }
        }

        let amountText = draftAmount.trimmingCharacters(in: .whitespacesAndNewlines)
        if let amount = Double(amountText) {
            receipt.amount = amount
            fields["总金额"] = amountText
        } else {
            receipt.amount = nil
            fields.removeValue(forKey: "总金额")
        }

        let items = draftItems.trimmingCharacters(in: .whitespacesAndNewlines)
        if items.isEmpty {
            fields.removeValue(forKey: "检验项目详情")
            fields.removeValue(forKey: "项目数")
        } else {
            let itemLines = items.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            fields["检验项目详情"] = itemLines.joined(separator: "\n")
            fields["项目数"] = "\(itemLines.count)"
        }

        // 用户自定义字段
        for custom in customDrafts {
            let key = custom.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = custom.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            fields[key] = value
        }

        receipt.category = draftCategory
        receipt.memberID = draftMemberID
        receipt.additionalFields = fields
        receipt.merchantName = Self.firstValue(in: fields, keys: ["商家名称", "医疗机构", "医院", "门店名称", "商户名称"])
        receipt.patientName = Self.firstValue(in: fields, keys: ["病人姓名", "姓名", "客户姓名", "乘客姓名"])
        try? modelContext.save()
        withAnimation { isEditing = false }
    }

    private static func firstValue(in fields: [String: String], keys: [String]) -> String? {
        for key in keys {
            if let value = fields[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private func exportAsImage() {
        guard let image = uiImage else { return }
        shareItems = [image]
        showShareSheet = true
    }
}

// ── 中文日期格式化
extension Date {
    var chineseDateString: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: self)
    }

    /// 列表卡片用的紧凑日期
    var compactDateString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: self)
    }

    /// 时间线分组的段落标题
    var monthSectionString: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter.string(from: self)
    }
}

// ── 筛选面板（Bottom Sheet）
struct FilterSheetView: View {
    @Binding var filter: ReceiptFilter
    @Binding var selectedCategory: String?
    @Binding var selectedMemberID: UUID?
    @Binding var savedFilters: [SavedFilter]
    let categories: [CategoryItem]
    let members: [Member]

    @Environment(\.dismiss) private var dismiss
    @State private var showSaveAlert = false
    @State private var saveName = ""

    private let chipColumns = [GridItem(.adaptive(minimum: 92), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // 常用筛选
                    if !savedFilters.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionTitle("常用筛选")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(savedFilters) { saved in
                                        Button {
                                            apply(saved)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "bookmark.fill")
                                                    .font(.system(size: 10))
                                                Text(saved.name)
                                                    .font(.system(size: 13, weight: .medium))
                                            }
                                            .foregroundColor(AppTheme.brandPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(AppTheme.brandPrimary.opacity(0.1))
                                            .clipShape(Capsule())
                                        }
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                savedFilters.removeAll { $0.id == saved.id }
                                            } label: {
                                                Label("删除", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                            Text("长按可删除常用筛选")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.textDisabled)
                        }
                    }

                    // 时间
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("时间")
                        LazyVGrid(columns: chipColumns, spacing: 8) {
                            ForEach(DateFilterOption.allCases, id: \.self) { option in
                                chip(option.rawValue, isSelected: filter.dateOption == option) {
                                    filter.dateOption = option
                                }
                            }
                        }
                        if filter.dateOption == .custom {
                            VStack(spacing: 0) {
                                DatePicker("开始日期", selection: $filter.customStart, displayedComponents: .date)
                                    .font(.system(size: 14))
                                    .padding(.vertical, 4)
                                DatePicker("结束日期", selection: $filter.customEnd, in: filter.customStart..., displayedComponents: .date)
                                    .font(.system(size: 14))
                                    .padding(.vertical, 4)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(AppTheme.bgSecondary)
                            .cornerRadius(12)
                        }
                    }

                    // 分类
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("分类")
                        LazyVGrid(columns: chipColumns, spacing: 8) {
                            chip("全部", isSelected: selectedCategory == nil) {
                                selectedCategory = nil
                            }
                            ForEach(categories) { cat in
                                chip(cat.name, isSelected: selectedCategory == cat.name) {
                                    selectedCategory = cat.name
                                }
                            }
                        }
                    }

                    // 成员
                    if !members.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionTitle("成员")
                            LazyVGrid(columns: chipColumns, spacing: 8) {
                                chip("全部", isSelected: selectedMemberID == nil) {
                                    selectedMemberID = nil
                                }
                                ForEach(members) { member in
                                    chip(member.name, isSelected: selectedMemberID == member.id) {
                                        selectedMemberID = member.id
                                    }
                                }
                            }
                        }
                    }

                    // 金额区间
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("金额区间")
                        HStack(spacing: 10) {
                            TextField("最低", text: $filter.minAmount)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 15))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppTheme.bgSecondary)
                                .cornerRadius(10)
                            Text("—")
                                .foregroundColor(AppTheme.textDisabled)
                            TextField("最高", text: $filter.maxAmount)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 15))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(AppTheme.bgSecondary)
                                .cornerRadius(10)
                        }
                    }

                    // 排序
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("排序")
                        LazyVGrid(columns: chipColumns, spacing: 8) {
                            ForEach(SortOption.allCases, id: \.self) { option in
                                chip(option.rawValue, isSelected: filter.sort == option) {
                                    filter.sort = option
                                }
                            }
                        }
                    }

                    // 分组方式
                    VStack(alignment: .leading, spacing: 10) {
                        sectionTitle("分组方式")
                        LazyVGrid(columns: chipColumns, spacing: 8) {
                            ForEach(GroupingOption.allCases, id: \.self) { option in
                                chip(option.rawValue, isSelected: filter.grouping == option) {
                                    filter.grouping = option
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 70)
            }
            .background(AppTheme.bgPrimary)
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("重置") {
                        filter = ReceiptFilter()
                        selectedCategory = nil
                        selectedMemberID = nil
                    }
                    .foregroundColor(AppTheme.textSecondary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(AppTheme.brandPrimary)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    saveName = ""
                    showSaveAlert = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bookmark")
                        Text("保存为常用筛选")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AppTheme.brandPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(AppTheme.brandPrimary.opacity(0.1))
                    .clipShape(Capsule())
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(AppTheme.bgPrimary)
            }
            .alert("保存筛选", isPresented: $showSaveAlert) {
                TextField("名称，如：今年医疗票据", text: $saveName)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let name = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    savedFilters.append(SavedFilter(
                        id: UUID(),
                        name: name,
                        filter: filter,
                        category: selectedCategory,
                        memberID: selectedMemberID
                    ))
                }
            }
        }
    }

    private func apply(_ saved: SavedFilter) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        filter = saved.filter
        selectedCategory = saved.category
        // 成员可能已被删除，回退到全部
        if let memberID = saved.memberID, members.contains(where: { $0.id == memberID }) {
            selectedMemberID = memberID
        } else {
            selectedMemberID = nil
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(AppTheme.textSecondary)
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(isSelected ? AppTheme.brandPrimary : AppTheme.bgSecondary)
                .foregroundColor(isSelected ? .white : AppTheme.textPrimary)
                .cornerRadius(10)
        }
    }
}

struct FullScreenImageView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var rotation: Double = 0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private let minScale: CGFloat = 1.0
    private let maxScale: CGFloat = 6.0
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            VStack {
                HStack {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .foregroundColor(.white)
                            .font(.system(size: 20, weight: .bold))
                            .padding(12)
                            .background(Color.white.opacity(0.2))
                            .clipShape(Circle())
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        withAnimation(.spring()) {
                            rotation += 90
                        }
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "rotate.right.fill")
                            Text("旋转")
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.2))
                        .cornerRadius(20)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                
                Spacer()
                
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .rotationEffect(.degrees(rotation))
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = lastScale * value
                            }
                            .onEnded { _ in
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    scale = min(max(scale, minScale), maxScale)
                                    if scale <= minScale {
                                        offset = .zero
                                        lastOffset = .zero
                                    } else {
                                        offset = clampedOffset(offset)
                                        lastOffset = offset
                                    }
                                }
                                lastScale = max(scale, minScale)
                            }
                            .simultaneously(with:
                                DragGesture()
                                    .onChanged { value in
                                        guard scale > minScale else { return }
                                        offset = CGSize(
                                            width: lastOffset.width + value.translation.width,
                                            height: lastOffset.height + value.translation.height
                                        )
                                    }
                                    .onEnded { _ in
                                        guard scale > minScale else { return }
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                            offset = clampedOffset(offset)
                                        }
                                        lastOffset = clampedOffset(offset)
                                    }
                            )
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            if scale > minScale {
                                scale = minScale
                                offset = .zero
                                lastOffset = .zero
                            } else {
                                scale = 2.5
                            }
                            lastScale = scale
                        }
                    }

                Spacer()

                Text("双指缩放 · 双击放大 · 放大后可拖动")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.6))
                    .padding(.bottom, 30)
            }
        }
    }

    /// 限制拖动范围，避免图片被拖出屏幕太远回不来
    private func clampedOffset(_ offset: CGSize) -> CGSize {
        let screen = UIScreen.main.bounds
        let maxX = screen.width * (scale - 1) / 2 + 40
        let maxY = screen.height * (scale - 1) / 2 + 40
        return CGSize(
            width: min(max(offset.width, -maxX), maxX),
            height: min(max(offset.height, -maxY), maxY)
        )
    }
}
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
