import SwiftUI
import SwiftData

struct HealthSettingsView: View {
    @Query private var members: [HealthMember]
    @Query private var episodes: [HealthEpisode]
    @Query private var documents: [HealthDocument]
    @ObservedObject private var modelMgr = ModelManager.shared
    @ObservedObject private var cloudSync = CloudSyncManager.shared
    @State private var showLegacy = true

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "folder.badge.person.crop").font(.largeTitle).foregroundStyle(HealthStyle.sage)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("家庭健康资料").font(.title3.bold())
                        Text("\(members.count) 位成员 · \(episodes.count) 个病症 · \(documents.count) 份资料")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 12)
            }

            Section("档案与识别") {
                NavigationLink {
                    HealthMemberListView()
                } label: {
                    HStack {
                        Label("家庭成员档案", systemImage: "person.2")
                        Spacer()
                        Text("\(members.count) 人").foregroundStyle(.secondary)
                    }
                }

                NavigationLink {
                    MedicationScheduleView(selectedMemberID: nil)
                } label: {
                    Label("用药提醒计划", systemImage: "pills")
                }

                NavigationLink {
                    OfflineModelView()
                } label: {
                    HStack {
                        Label("智能识图引擎", systemImage: "sparkles")
                        Spacer()
                        Text(modelMgr.parsingModeLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Section {
                Toggle(isOn: $cloudSync.isEnabled) {
                    Label("iCloud 云同步", systemImage: "icloud")
                }

                NavigationLink {
                    CloudSyncSettingsView()
                } label: {
                    HStack {
                        Label("iCloud 同步状态与详情", systemImage: "arrow.triangle.2.circlepath.icloud")
                        Spacer()
                        Text(cloudSync.syncState.shortLabel)
                            .font(.caption)
                            .foregroundStyle(cloudSync.isCloudKitActive ? HealthStyle.sage : .secondary)
                    }
                }
            } header: {
                Text("iCloud 同步")
            } footer: {
                Text("开启后，成员档案、病症记录、病历和药方将通过个人 iCloud 私有空间在多设备间自动同步。")
            }

            Section("数据与隐私") {
                NavigationLink("资料保存说明") {
                    List {
                        Section("本机与 iCloud 同步") {
                            Text("家庭成员档案、病症记录、原始图片、识别文字和药品信息保存在本机数据库，并可按需通过你的个人 iCloud 私有空间在多设备间同步。默认使用本机识别，不上传图片；如你在「智能识图引擎」中配置并启用了云模型或扣子，仅在拍照识别时向你配置的接口发送图片。")
                        }
                        Section("删除与备份") {
                            Text("删除资料或档案时，关联的原图会一起删除，关联用药提醒也会停止；开启 iCloud 同步时，删除操作也会同步到其他设备。请保留重要纸质原件。")
                        }
                        Section("识别与提醒") {
                            Text("识别内容（含药名、用量、频次与疗程）均需逐项核对原药方。提醒按你确认后的计划执行，不能替代医嘱；通知显示受系统权限、专注模式及设备设置影响。")
                        }
                    }.navigationTitle("资料保存说明")
                }
                Link("通知设置", destination: URL(string: UIApplication.openSettingsURLString)!)
            }

            Section("原有资料") {
                NavigationLink("查看旧版票据") { ReceiptFolderView(showTabBar: $showLegacy) }
            }

            Section { HStack { Text("版本"); Spacer(); Text(appVersionText).foregroundStyle(.secondary) } }
        }
        .navigationTitle("我的")
        .toolbar(.visible, for: .tabBar)
        .tint(HealthStyle.sage)
    }
}
