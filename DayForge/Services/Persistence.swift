import Foundation
import SwiftData

enum Persistence {
    static let schema = Schema([TaskItem.self, Client.self, Invoice.self, VoiceNote.self])

    /// One container shared by the app UI and App Intents.
    static let shared: ModelContainer = make()

    static func make(inMemory: Bool = false) -> ModelContainer {
        if inMemory {
            return (try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
                ?? fatalError("Unable to create in-memory store")
        }
        // iCloud sync only when the user is signed in; otherwise stay local so the app never fails to launch.
        if FileManager.default.ubiquityIdentityToken != nil,
           let container = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)) {
            return container
        }
        if let container = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none)) {
            return container
        }
        return (try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
            ?? fatalError("Unable to create a data store")
    }
}
