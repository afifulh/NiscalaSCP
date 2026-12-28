import Foundation
import Testing
@testable import MacSCPCore

@Suite("ProfileStore Persistence")
struct ProfileStoreTests {
    @Test("Create, update, load, and delete connection profiles")
    func profileStoreCRUD() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacSCPTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ProfileStore(fileURL: tempDir.appendingPathComponent("profiles.json"))
        #expect(try store.loadProfiles().isEmpty)

        let p1 = ConnectionProfile(
            name: "Prod SFTP",
            protocolType: .sftp,
            host: "10.0.0.10",
            port: 22,
            username: "deploy",
            authMethod: .privateKey(path: "~/.ssh/id_ed25519")
        )
        let afterAdd = try store.upsert(p1)
        #expect(afterAdd.count == 1)
        #expect(afterAdd[0].name == "Prod SFTP")

        var updated = p1
        updated.port = 2222
        let afterUpdate = try store.upsert(updated)
        #expect(afterUpdate.count == 1)
        #expect(afterUpdate[0].port == 2222)

        let afterDelete = try store.delete(id: p1.id)
        #expect(afterDelete.isEmpty)
    }
}
