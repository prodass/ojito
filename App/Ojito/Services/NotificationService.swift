import Foundation
import OjitoCore
import UserNotifications

@MainActor
final class NotificationService {
    static let shared = NotificationService()

    private var authorization: Task<Bool, Never>?

    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    func post(_ events: [AlertEvent]) {
        guard let center, !events.isEmpty else { return }
        let requests = events.map(Self.request(for:))
        let authorization = authorization ?? Task {
            (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
        self.authorization = authorization
        Task {
            guard await authorization.value else { return }
            for request in requests {
                try? await center.add(request)
            }
        }
    }

    private static func request(for event: AlertEvent) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.body
        content.threadIdentifier = event.server.id.uuidString
        if case .serverDown = event { content.sound = .default }
        return UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    }
}
