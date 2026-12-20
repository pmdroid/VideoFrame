import SwiftUI

enum PictureFrame: String, CaseIterable {
    case none = "None"
    case narrow = "Narrow"
    case medium = "Medium"
    case wide = "Wide"

    var depth: CGFloat {
        switch self {
        case .none: 0
        case .narrow: 32
        case .medium: 64
        case .wide: 96
        }
    }
}

enum MatColor: String, CaseIterable {
    case eggshell = "Eggshell"
    case white = "White"
    case sand = "Sand"
    case sage = "Sage"
    case slate = "Slate"
    case charcoal = "Charcoal"

    var color: Color {
        switch self {
        case .eggshell: Color(red: 0.95, green: 0.93, blue: 0.88)
        case .white: .white
        case .sand: Color(red: 0.86, green: 0.78, blue: 0.67)
        case .sage: Color(red: 0.68, green: 0.74, blue: 0.66)
        case .slate: Color(red: 0.32, green: 0.39, blue: 0.46)
        case .charcoal: Color(red: 0.16, green: 0.16, blue: 0.17)
        }
    }
}

struct PlaybackButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
