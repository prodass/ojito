import Foundation

enum AppSurface: Hashable {
    case dashboard
    case menuBar
    case terminal(UUID)
}
