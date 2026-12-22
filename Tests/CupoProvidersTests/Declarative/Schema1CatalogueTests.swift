import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// Every checked-in schema-1 definition is shipped through `DeclarativeProvider` and listed in the add-agent catalogue.
@Suite struct Schema1CatalogueTests {
    @Test func everyCheckedInDefinitionIsConstructedAndListed() throws {
        let directory = repositoryRoot.appendingPathComponent("providers/definitions", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        #expect(files.count == DeclarativeProvider.shippedSpecs.count)

        let specsByID = Dictionary(uniqueKeysWithValues: DeclarativeProvider.shippedSpecs.map { ($0.definitionID, $0) })
        let registry = LiveProviders.registry()
        for file in files {
            let id = file.deletingPathExtension().lastPathComponent
            let spec = try #require(specsByID[id], "\(id) is not on the production declarative path")
            let fileBytes = try Data(contentsOf: file)
            #expect(spec.definitionData == fileBytes, "\(id) embedded bytes drifted from the checked-in file")

            let provider = try DeclarativeProvider(spec: spec)
            #expect(provider.definition.id == id)
            let registered = try #require(registry.provider(for: spec.kind))
            #expect(registered is DeclarativeProvider)
            #expect(registered.kind == spec.kind)

            let descriptor = ProviderCatalog.descriptor(for: spec.kind)
            #expect(descriptor.definitionID == id, "\(id) is missing from the add-agent catalogue")
            #expect(descriptor.isManuallyTracked == false)
            #expect(ProviderCatalog.all.contains(where: { $0.kind == spec.kind && $0.definitionID == id }))

            let text = String(decoding: fileBytes, as: UTF8.self).lowercased()
            #expect(!text.contains("cookie"))
            #expect(!text.contains("password"))
            for request in provider.definition.requests {
                let url = request.urlTemplate.lowercased()
                #expect(url.hasPrefix("https://"))
                #expect(!url.contains("oauth"))
                #expect(!url.contains("refresh_token"))
                #expect(!url.contains("/token"))
                #expect(!request.urlTemplate.contains("{{secret}}"))
                for (name, value) in request.headers {
                    #expect(!name.lowercased().contains("cookie"))
                    if !value.contains("{{secret}}") {
                        #expect(!value.lowercased().contains("bearer"))
                    }
                }
            }
        }
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
