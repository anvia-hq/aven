import CoreGraphics

/// 4 pt spacing scale and the Aven desktop radii (chip 6, card 12, bubble 14, composer 16).
enum AvenSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24

    static let screenInset: CGFloat = 16
    static let cardRadius: CGFloat = 12
    static let bubbleRadius: CGFloat = 14
    static let composerRadius: CGFloat = 16
    static let sheetRadius: CGFloat = 14
    static let chipRadius: CGFloat = 6
    static let glyphRadius: CGFloat = 4
    static let minTapTarget: CGFloat = 44
}
