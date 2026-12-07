import SwiftUI

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 16) {
                    Image("AppIcon") // Assuming there's an app icon
                        .resizable()
                        .frame(width: 100, height: 100)
                        .cornerRadius(24)
                        .modernCardStyle()
                    
                    VStack(spacing: 4) {
                        Text("家庭病历")
                            .font(.system(size: 24, weight: .bold))
                        
                        Text("版本 1.0.0（构建 1）")
                            .font(.system(size: 14))
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
                .padding(.top, 40)
                
                VStack(alignment: .leading, spacing: 20) {
                    Text("家庭病历是一款简洁高效的医疗病历与单据管理工具。通过智能图像与文字识别技术，帮助您按就诊人与疾病整理病历、药方及检查单，让家人健康记录一目了然。")
                        .font(.system(size: 16))
                        .lineSpacing(6)
                        .foregroundColor(AppTheme.textPrimary)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        InfoRow(title: "官方网站", value: "www.billscan.app")
                        InfoRow(title: "联系我们", value: "support@billscan.app")
                        InfoRow(title: "官方小红书", value: "@家庭病历助手")
                    }
                }
                .padding(24)
                .modernCardStyle()
                .padding(.horizontal, 16)
                
                Text("© 2026 家庭病历团队 版权所有")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textDisabled)
                    .padding(.bottom, 20)
            }
        }
        .background(AppTheme.bgSecondary)
        .navigationTitle("关于我们")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct InfoRow: View {
    let title: String
    let value: String
    
    var body: some View {
        HStack {
            Text(title)
                .foregroundColor(AppTheme.textSecondary)
            Spacer()
            Text(value)
                .foregroundColor(AppTheme.textPrimary)
                .fontWeight(.medium)
        }
        .font(.system(size: 15))
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
}
