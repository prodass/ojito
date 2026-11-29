import Foundation
import Testing
@testable import OjitoCore

@Suite("AppIdentity")
struct AppIdentityTests {
    @Test func keychainUsaElBundleID() {
        #expect(AppIdentity.keychainService == "com.simix.ojito")
    }

    @Test func applicationSupportTerminaEnCarpetaDeLaApp() throws {
        let url = try AppIdentity.applicationSupportDirectory()
        #expect(url.lastPathComponent == "Ojito")
        #expect(url.deletingLastPathComponent().lastPathComponent == "Application Support")
    }
}
