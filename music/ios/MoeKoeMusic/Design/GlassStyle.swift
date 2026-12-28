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
