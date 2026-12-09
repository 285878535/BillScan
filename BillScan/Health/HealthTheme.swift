import SwiftUI
import ImageIO

enum HealthImageCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 80
        c.totalCostLimit = 60 * 1024 * 1024 // 60 MB 上限，避免大图列表 OOM
        return c
    }()

    private static func cacheKey(for data: Data, maxPixelSize: CGFloat) -> NSString {
        var hasher = Hasher()
        hasher.combine(data.count)
        hasher.combine(data.prefix(64))
        hasher.combine(data.suffix(32))
        hasher.combine(Int(maxPixelSize))
        return NSString(string: "\(hasher.finalize())")
    }

    static func cachedThumbnail(for data: Data, maxPixelSize: CGFloat = 600) -> UIImage? {
        guard !data.isEmpty else { return nil }
        return cache.object(forKey: cacheKey(for: data, maxPixelSize: maxPixelSize))
    }

    static func thumbnail(for data: Data, maxPixelSize: CGFloat = 600) -> UIImage? {
        guard !data.isEmpty else { return nil }
        let key = cacheKey(for: data, maxPixelSize: maxPixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let img = UIImage(cgImage: cgImage)
            let cost = cgImage.bytesPerRow * cgImage.height
            cache.setObject(img, forKey: key, cost: cost)
            return img
        }
        if let fallback = UIImage(data: data) {
            let cost = Int(fallback.size.width * fallback.size.height * fallback.scale * fallback.scale * 4)
            cache.setObject(fallback, forKey: key, cost: max(1, cost))
            return fallback
        }
        return nil
    }

    static func thumbnailAsync(for data: Data, maxPixelSize: CGFloat = 600) async -> UIImage? {
        guard !data.isEmpty else { return nil }
        if let cached = cachedThumbnail(for: data, maxPixelSize: maxPixelSize) {
            return cached
        }
        return await Task.detached(priority: .userInitiated) {
            thumbnail(for: data, maxPixelSize: maxPixelSize)
        }.value
    }

    /// 统一缩放并压缩图片用于持久存储或云端上传，显式使用 scale = 1 避免 3x 屏幕放大 9 倍。
    static func compressedJPEG(from image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.8) -> Data? {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longestSide = max(pixelWidth, pixelHeight)
        guard longestSide > maxDimension else {
            return image.jpegData(compressionQuality: quality)
        }
        let ratio = maxDimension / longestSide
        let targetSize = CGSize(width: floor(pixelWidth * ratio), height: floor(pixelHeight * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    /// 将相册/扫描导入的图片压缩至合理尺寸（长边 <= 2048px）后再入库，兼顾清晰度与 iCloud 同步体积。
    static func prepareForStorage(_ data: Data) async -> Data? {
        guard !data.isEmpty else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let maxPixel: CGFloat = 2048
            // 若原图已经很小（< 400KB）且是有效图片，直接保留
            if data.count < 400_000, UIImage(data: data) != nil {
                return data
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ]
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.82) ?? data
            }
            guard let image = UIImage(data: data) else { return nil }
            return compressedJPEG(from: image, maxDimension: maxPixel, quality: 0.82) ?? data
        }.value
    }
}

/// 异步解码并缓存缩略图的轻量组件，彻底避免列表滚动与页面切换时的主线程解码卡顿。
struct AsyncThumbnailImage<Placeholder: View>: View {
    let data: Data
    var maxPixelSize: CGFloat = 300
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let display = image ?? HealthImageCache.cachedThumbnail(for: data, maxPixelSize: maxPixelSize) {
                Image(uiImage: display)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: data.count ^ Int(maxPixelSize)) {
            if let cached = HealthImageCache.cachedThumbnail(for: data, maxPixelSize: maxPixelSize) {
                image = cached
            } else {
                image = await HealthImageCache.thumbnailAsync(for: data, maxPixelSize: maxPixelSize)
            }
        }
    }
}

struct HealthStyle {
    static let sage = Color(hex: "2563EB")
    static let ink = Color(hex: "182235")
    static let muted = Color(hex: "68758A")
    static let background = Color(hex: "F7F9FC")
    static let pale = Color(hex: "EEF4FF")
}

struct HealthPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

extension View {
    func healthCard() -> some View {
        self.padding(20)
            .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.black.opacity(0.035)))
    }
    func healthError(_ error: Binding<String?>) -> some View {
        alert("未能完成操作", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("好", role: .cancel) { error.wrappedValue = nil }
        } message: { Text(error.wrappedValue ?? "") }
    }
}

struct HealthAction: View {
    var title: String
    var icon: String = "plus"
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 17)
                .foregroundStyle(.white)
                .background(HealthStyle.sage, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(HealthPressStyle())
    }
}

struct HealthBadge: View {
    var text: String
    var warning = false
    var body: some View {
        Text(text).font(.system(size: 12, weight: .medium))
            .foregroundStyle(warning ? Color.brown : HealthStyle.sage)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(warning ? Color.orange.opacity(0.10) : HealthStyle.pale, in: Capsule())
    }
}

struct DocumentThumbnail: View {
    var document: HealthDocument
    var width: CGFloat = 54
    var body: some View {
        Group {
            if let data = document.images.first, !data.isEmpty {
                AsyncThumbnailImage(data: data, maxPixelSize: 240, contentMode: .fill) {
                    placeholderView
                }
            } else {
                placeholderView
            }
        }
        .frame(width: width, height: width * 1.35).clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.black.opacity(0.04)))
        .accessibilityHidden(true)
    }

    private var placeholderView: some View {
        ZStack {
            Color(hex: "F3F4F6")
            VStack(spacing: 5) {
                Image(systemName: document.kind.iconName)
                    .font(.system(size: 23, weight: .light)).foregroundStyle(HealthStyle.muted)
                Text(document.kind.rawValue).font(.system(size: 8)).foregroundStyle(HealthStyle.muted)
            }
        }
    }
}

/// Standard native push navigation avoids iOS zoom-transition + hidden tabBar glitches.
struct HealthNavigationSource: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    func body(content: Content) -> some View {
        content
    }
}

struct HealthNavigationDestination: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    func body(content: Content) -> some View {
        content
    }
}

struct HealthDate {
    private static let zhLocale = Locale(identifier: "zh_CN")
    private static let shortStyle = Date.FormatStyle(locale: zhLocale).month().day()
    private static let sectionStyle = Date.FormatStyle(locale: zhLocale).month().day().weekday(.wide)
    private static let timeStyle = Date.FormatStyle(locale: zhLocale).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    private static let fullStyle = Date.FormatStyle(locale: zhLocale).year().month().day()

    static func short(_ date: Date) -> String {
        date.formatted(shortStyle)
    }
    static func section(_ date: Date) -> String {
        date.formatted(sectionStyle)
    }
    static func time(_ date: Date) -> String {
        date.formatted(timeStyle)
    }
    static func full(_ date: Date) -> String {
        date.formatted(fullStyle)
    }
}
