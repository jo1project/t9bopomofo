import Foundation

enum KeyboardTheme: String, CaseIterable, Identifiable, Codable {
    case classic
    case y2kPixel

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: return "經典（跟隨系統）"
        case .y2kPixel: return "Y2K 紫粉像素"
        }
    }

    var subtitle: String {
        switch self {
        case .classic: return "簡潔現代外觀，自動跟隨淺色／深色模式。"
        case .y2kPixel: return "復古實體電話按鍵、紫粉立體像素框與點陣字體，候選字保持清晰系統字。"
        }
    }
}
