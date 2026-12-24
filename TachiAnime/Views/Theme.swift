import SwiftUI

enum TachiTheme {
    static let bg = Color(red: 11 / 255, green: 15 / 255, blue: 23 / 255)
    static let surface = Color(red: 18 / 255, green: 24 / 255, blue: 38 / 255)
    static let card = Color(red: 22 / 255, green: 30 / 255, blue: 46 / 255)
    static let accent = Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)
    static let cyan = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
    static let textPrimary = Color(red: 241 / 255, green: 245 / 255, blue: 249 / 255)
    static let textMuted = Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255)
    static let green = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
    static let amber = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let red = Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)

    private static let avatarColors: [Color] = [
        accent,
        Color(red: 6 / 255, green: 182 / 255, blue: 212 / 255),
        Color(red: 236 / 255, green: 72 / 255, blue: 153 / 255),
        Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255),
        green,
        amber,
    ]

    static func avatarColor(for seed: String) -> Color {
        var hash = 0
        for scalar in seed.unicodeScalars {
            hash = (hash &* 31 &+ Int(scalar.value)) & 0x7fffffff
        }
        return avatarColors[hash % avatarColors.count]
    }
}

struct LangPill: View {
    let text: String
    var color: Color = TachiTheme.cyan

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct AnimePosterCard: View {
    let title: String
    let coverUrl: String
    var badgeTopLeft: String? = nil
    var badgeTopRight: String? = nil
    var subtitle: String? = nil
    var unwatchedCount: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(TachiTheme.card)

                Text(String(title.prefix(2)).uppercased())
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundColor(TachiTheme.textMuted.opacity(0.35))

                if let url = URL(string: coverUrl), !coverUrl.isEmpty {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .scaledToFill()
                        }
                    }
                }
            }
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topLeading) {
                if unwatchedCount > 0 {
                    Text("\(unwatchedCount)")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(TachiTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(6)
                } else if let rating = badgeTopLeft, !rating.isEmpty {
                    Text("★ \(rating)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(TachiTheme.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.78))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let right = badgeTopRight, !right.isEmpty {
                    Text(right)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(TachiTheme.accent.opacity(0.9))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(6)
                }
            }

            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(TachiTheme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(TachiTheme.textMuted)
                    .lineLimit(1)
            }
        }
    }
}

func isVerificationError(_ message: String?) -> Bool {
    guard let m = message?.lowercased(), !m.isEmpty else { return false }
    return m.contains("403")
        || m.contains("503")
        || m.contains("429")
        || m.contains("cloudflare")
        || m.contains("captcha")
        || m.contains("challenge")
}
