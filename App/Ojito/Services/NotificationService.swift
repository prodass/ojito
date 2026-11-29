import AppKit
import Observation
import OjitoCore
import os
import UserNotifications

@MainActor
@Observable
final class NotificationService {
    enum Authorization: Equatable {
        case unknown
        case notDetermined
        case denied
        case authorized

        init(_ status: UNAuthorizationStatus) {
            switch status {
            case .notDetermined: self = .notDetermined
            case .denied: self = .denied
            case .authorized, .provisional: self = .authorized
            @unknown default: self = .unknown
            }
        }
    }

    static let shared = NotificationService()

    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "notifications")
    private static let systemSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(AppIdentity.bundleIdentifier)")

    private(set) var authorization = Authorization.unknown
    private(set) var requestFailure: String?

    @ObservationIgnored private var pendingRequest: Task<Void, Never>?
    @ObservationIgnored private let presenter = ForegroundPresenter()

    enum TestOutcome: Equatable {
        case sent
        case blocked
        case failed(String)
    }

    private init() {
        center?.delegate = presenter
    }

    var isBlocked: Bool {
        authorization == .denied || authorization == .notDetermined
    }

    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    func refresh() async {
        guard let center else { return }
        let next = Authorization(await center.notificationSettings().authorizationStatus)
        if next != authorization {
            Self.logger.info("Permiso de notificaciones: \(String(describing: next), privacy: .public)")
            authorization = next
        }
    }

    func requestAuthorization() async {
        guard let center else { return }
        let request = pendingRequest ?? Task { await performRequest(center) }
        pendingRequest = request
        await request.value
        pendingRequest = nil
    }

    func openSystemSettings() {
        guard let url = Self.systemSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    func post(_ events: [AlertEvent]) {
        guard let center, !events.isEmpty else { return }
        let requests = events.map(Self.request(for:))
        Task {
            guard await ensureAuthorized() else {
                Self.logger.notice("Sin permiso de notificaciones: se descartan \(requests.count, privacy: .public) avisos")
                return
            }
            for request in requests {
                do {
                    try await center.add(request)
                } catch {
                    Self.logger.error("No se pudo publicar la notificación: \(Self.describe(error), privacy: .public)")
                }
            }
        }
    }

    func postTest() async -> TestOutcome {
        guard let center else { return .failed("Esta compilación no puede enviar notificaciones.") }
        guard await ensureAuthorized() else { return .blocked }
        let content = UNMutableNotificationContent()
        content.title = "Notificación de prueba"
        content.body = "Así te van a llegar las alertas de \(AppIdentity.name)."
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            return .sent
        } catch {
            Self.logger.error("No se pudo publicar la notificación de prueba: \(Self.describe(error), privacy: .public)")
            return .failed("macOS no aceptó la notificación: \(error.localizedDescription)")
        }
    }

    private func ensureAuthorized() async -> Bool {
        await refresh()
        if authorization == .notDetermined {
            await requestAuthorization()
        }
        return authorization == .authorized
    }

    private func performRequest(_ center: UNUserNotificationCenter) async {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            requestFailure = nil
            if !granted {
                Self.logger.notice("macOS negó el permiso de notificaciones")
            }
        } catch {
            Self.logger.error("Falló el pedido de permiso de notificaciones: \(Self.describe(error), privacy: .public)")
            requestFailure = "macOS no pudo pedir el permiso: \(error.localizedDescription)"
        }
        await refresh()
    }

    private static func describe(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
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

private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
