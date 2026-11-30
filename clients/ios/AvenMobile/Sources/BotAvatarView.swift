import AvenKit
import SwiftUI

enum BotMood {
    case idle
    case working
}

struct BotAvatarSetting: Codable, Equatable {
    var seed: String?
    var family: String?
    var color: String?
    var accessory: String?
}

enum BotAvatarStyle {
    static let paletteHex: [String] = [
        "#ff6eb4",
        "#ff2d92",
        "#9d4dff",
        "#c06bff",
        "#00b2ff",
        "#0a5cff",
        "#00a84f",
        "#00d46a",
        "#ff3b0a",
        "#ff6a00",
        "#ff9500",
        "#ffc400",
    ]

    static func parseSetting(_ raw: String) -> BotAvatarSetting? {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(BotAvatarSetting.self, from: data)
    }

    static func look(for botId: String, avatar: String) -> AvatarLook {
        let setting = parseSetting(avatar)
        let seed = setting?.seed ?? botId
        var state = fnv1a(seed)
        func nextRandom() -> Double {
            state = state &+ 0x6d2b79f5
            var value = (state ^ (state >> 15)) &* (1 | state)
            value = value ^ (value &+ ((value ^ (value >> 7)) &* (61 | value)))
            let result = value ^ (value >> 14)
            return Double(result) / 4294967296.0
        }

        let randomFamily = BotAvatarSDF.families[Int(nextRandom() * Double(BotAvatarSDF.families.count)) % BotAvatarSDF.families.count]
        let randomColor = paletteHex[Int(nextRandom() * Double(paletteHex.count)) % paletteHex.count]
        let delayMs = Int(nextRandom() * 4000.0)

        let family = BotAvatarSDF.families.first { $0 == setting?.family } ?? randomFamily
        let color = setting?.color ?? randomColor
        let accessory = setting?.accessory.flatMap { cand in
            BotAvatarSDF.accessories.contains(cand) ? cand : nil
        } ?? "none"

        return AvatarLook(family: family, color: color, accessory: accessory, delayMs: delayMs)
    }

    static func hexColor(for botId: String, avatar: String) -> String {
        look(for: botId, avatar: avatar).color
    }

    static func color(for bot: Bot) -> Color {
        color(hex: hexColor(for: bot.id, avatar: bot.avatar))
    }

    static func color(hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return Color(red: 0.0, green: 0.70, blue: 1.0)
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    static func isLightTint(hex: String) -> Bool {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return false }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.56
    }

    private static func fnv1a(_ seed: String) -> UInt32 {
        var value: UInt32 = 0x811c9dc5
        for scalar in seed.unicodeScalars {
            value ^= scalar.value & 0xFFFF
            value = value &* 0x01000193
        }
        value ^= value >> 15
        value = value &* 0x2c1b3c6d
        value ^= value >> 12
        return value
    }
}

struct BotAvatarView: View {
    let botId: String
    let avatar: String
    var mood: BotMood = .idle
    var size: CGFloat = 48

    private var isPlainText: Bool {
        BotAvatarStyle.parseSetting(avatar) == nil && !avatar.isEmpty && !avatar.hasPrefix("{")
    }

    var body: some View {
        if isPlainText {
            Text(avatar)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(Theme.primaryForeground)
                .frame(width: size, height: size)
                .background(Theme.primary, in: Circle())
        } else {
            let look = BotAvatarStyle.look(for: botId, avatar: avatar)
            BotAvatarSceneView(look: look, mood: mood, size: size)
                .frame(width: size, height: size)
        }
    }
}
