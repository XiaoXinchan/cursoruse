import SwiftUI
import UIKit

enum MoeTheme {
    static var accent: Color { Color.accentColor }
    static var background: Color { Color(uiColor: .systemBackground) }
    static var groupedBackground: Color { Color(uiColor: .systemGroupedBackground) }
}

struct GlassBackground<S: Shape>: ViewModifier {
    var shape: S
    var tint: Color? = nil

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(tint == nil ? .regular : .regular.tint(tint!), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.12), lineWidth: 0.6))
        }
    }
}

extension View {
    func moeGlass<S: Shape>(in shape: S, tint: Color? = nil) -> some View {
        modifier(GlassBackground(shape: shape, tint: tint))
    }

    func moeGlassCard(cornerRadius: CGFloat = 18) -> some View {
        moeGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct CoverImage: View {
    let urlString: String
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            Color.accentColor.opacity(0.15)
            Image(systemName: "music.note")
                .foregroundColor(.accentColor)
        }
    }
}

final class PosterImageCache {
    static let shared = PosterImageCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for urlString: String) async -> UIImage? {
        let key = urlString as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let url = URL(string: urlString), !urlString.isEmpty else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

struct PosterBackgroundImage: View {
    let urlString: String
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color(red: 22 / 255, green: 22 / 255, blue: 22 / 255)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                        .clipped()
                }
            }
        }
        .task(id: urlString) {
            image = await PosterImageCache.shared.image(for: urlString)
        }
    }
}
