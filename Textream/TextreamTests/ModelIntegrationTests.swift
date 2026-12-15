import CryptoKit
import SwiftUI
import XCTest
@testable import Textream

/// All model requests in this suite use a private URLSession and tiny in-memory bodies.
private final class ModelFixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let key = url.lastPathComponent
        var status = Int(key) ?? 200
        var headers = [String: String]()
        var data = Data("GGUFdata".utf8)
        if url.path.hasPrefix("/api/models/") {
            let gated = key == "restricted" ? "\"manual\"" : "false"
            let files = key == "empty" ? "[]" : """
            [{"rfilename":"a-Q4.gguf","lfs":{"size":8,"sha256":"abc"}},
             {"rfilename":"b-Q8.gguf","lfs":{"size":16,"sha256":"def"}},
             {"rfilename":"readme.txt"},{"rfilename":"unknown.bin"}]
            """
            data = Data("""
            {"id":"fixture/\(key)","sha":"revision","gated":\(gated),"siblings":\(files),
             "cardData":{"license":"mit","base_model":["base/original"]}}
            """.utf8)
        } else if request.value(forHTTPHeaderField: "Range") == "bytes=0-3" {
            data = data.prefix(4)
        } else if request.value(forHTTPHeaderField: "Range") == "bytes=4-" {
            status = 206
            headers["Content-Range"] = key == "wrong" ? "bytes 2-7/8" : "bytes 4-7/8"
            data = data.suffix(4)
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class ModelIntegrationTests: XCTestCase {
    private func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ModelFixtureProtocol.self]
        return config
    }

    private func directory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testImportDiscoveryDuplicatesAndRemoval() async throws {
        let root = try directory()
        let store = LocalSpeechModelStore(directory: root.appendingPathComponent("installed"))
        for name in ["small_model.bin", "alpha-test.gguf", "unsupported.txt"] {
            let source = root.appendingPathComponent(name)
            try Data("fixture".utf8).write(to: source)
            do {
                let installed = try await store.importModel(from: source)
                XCTAssertEqual(installed.id, name)
                XCTAssertEqual(try Data(contentsOf: installed.url), Data("fixture".utf8))
                _ = try await store.importModel(from: source)
                XCTFail("Duplicate import succeeded")
            } catch LocalModelError.alreadyExists(let filename) {
                XCTAssertEqual(filename, name)
            } catch LocalModelError.unsupportedFileType {
                XCTAssertEqual(name, "unsupported.txt")
            }
        }
        XCTAssertEqual(store.models.map(\.displayName), ["Alpha Test", "Small Model"])
        for entry in store.models { try store.delete(entry) }
        XCTAssertTrue(store.models.isEmpty)
    }

    func testCatalogAndSettings() throws {
        XCTAssertFalse(SpeechModelCatalog.models.isEmpty)
        for model in SpeechModelCatalog.models {
            let file = model.defaultFile
            XCTAssertEqual(model.file(quant: file.quant), file)
            XCTAssertNotNil(SpeechModelCatalog.model(containing: file.filename))
            XCTAssertEqual(model.repoURL.host, "huggingface.co")
            XCTAssertTrue(model.attribution.contains(model.repoID))
            XCTAssertTrue(model.downloadURL(for: file).path.contains(model.revision))
            XCTAssertEqual(file.sha256.count, 64)
            XCTAssertGreaterThan(file.sizeMB, 0)
            XCTAssertFalse(model.isUserAdded)
            XCTAssertTrue((0...1).contains(model.normalizedAccuracy))
            XCTAssertTrue((0...1).contains(model.normalizedSpeed))
        }
        XCTAssertNil(SpeechModelCatalog.model(containing: "absent"))
        let defaults = UserDefaults.standard
        let saved = ["listeningMode", "speechEngine", "localModelFilename"].map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in saved { defaults.set(value, forKey: key) } }
        let settings = NotchSettings()
        settings.listeningMode = .wordTracking
        for engine in SpeechEngine.allCases {
            settings.speechEngine = engine
            XCTAssertEqual(NotchSettings().speechEngine, engine)
            XCTAssertEqual(ListeningMode.wordTracking.recognitionEngine(selected: engine), engine)
            XCTAssertNil(ListeningMode.classic.recognitionEngine(selected: engine))
            XCTAssertNil(ListeningMode.silencePaused.recognitionEngine(selected: engine))
            let host = NSHostingView(rootView: SettingsView(
                settings: settings,
                initialTab: .guidance,
                inputDevicesProvider: { [] }
            ))
            host.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThanOrEqual(host.fittingSize.height, 500)
        }
        let manager = NSHostingView(rootView: ModelManagerSheet(settings: settings))
        manager.frame = NSRect(x: 0, y: 0, width: 660, height: 560)
        manager.layoutSubtreeIfNeeded()
        XCTAssertEqual(manager.fittingSize.width, 660)
    }

    func testCustomRepositoryPersistenceAndResponseErrors() async throws {
        let url = try directory().appendingPathComponent("repositories.json")
        let session = URLSession(configuration: configuration())
        defer { session.invalidateAndCancel() }
        let store = ModelRepositoryStore(fileURL: url, session: session)
        let model = try await store.add(repoID: "https://huggingface.co/fixture/demo-model-gguf/tree/main")
        XCTAssertTrue(model.isUserAdded)
        XCTAssertEqual(model.files.map(\.quant), ["Q4", "Q8"])
        XCTAssertEqual(model.baseModelURL?.lastPathComponent, "original")
        XCTAssertEqual(model.name, "Demo Model")
        XCTAssertEqual(ModelRepositoryStore(fileURL: url, session: session).models, [model])
        for name in ["bad", "fixture/demo-model-gguf", "fixture/restricted", "fixture/empty",
                     "fixture/403", "fixture/404", "fixture/429", "fixture/500"] {
            do {
                _ = try await store.add(repoID: name)
                XCTFail("Unexpected repository \(name)")
            } catch let error as ModelRepositoryError {
                XCTAssertFalse(error.localizedDescription.isEmpty)
            }
        }
        store.remove(model)
        XCTAssertTrue(ModelRepositoryStore(fileURL: url, session: session).models.isEmpty)
    }

    func testDownloadResumeChecksumAndTransportFailures() async throws {
        let root = try directory()
        let model = try XCTUnwrap(SpeechModelCatalog.models.first)
        let data = Data("GGUFdata".utf8)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        for name in ["full", "resume", "wrong", "oversized", "corrupt", "short", "401", "404", "429", "500", "installed"] {
            let file = CatalogQuantFile(filename: name, quant: "test", sizeBytes: name == "short" ? 12 : 8,
                                        sha256: name == "corrupt" ? "bad" : digest)
            let partial = root.appendingPathComponent(name + ".partial")
            let target = root.appendingPathComponent(name)
            if name == "resume" || name == "wrong" { try data.prefix(4).write(to: partial) }
            if name == "oversized" { try Data(repeating: 0, count: 10).write(to: partial) }
            if name == "installed" { try data.write(to: target) }
            do {
                try await ModelDownloadManager.perform(model: model, file: file, directory: root, configuration: configuration(),
                                                       onProgress: { _, _, _ in }, onVerify: {})
                XCTAssertTrue(["full", "resume", "oversized"].contains(name))
                XCTAssertEqual(try Data(contentsOf: target), data)
                XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path))
            } catch let error as ModelDownloadError {
                XCTAssertFalse(["full", "resume", "oversized"].contains(name), error.localizedDescription)
                XCTAssertFalse(error.localizedDescription.isEmpty)
                XCTAssertEqual(FileManager.default.fileExists(atPath: target.path), name == "installed")
                if name == "corrupt" { XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path)) }
            }
        }
        let state = ModelDownloadState.downloading(received: 2, total: 4, bytesPerSecond: 3)
        XCTAssertEqual(state.percentage, 50)
        XCTAssertTrue(state.isActive)
        XCTAssertFalse(ModelDownloadState.failed("offline").isActive)
        XCTAssertTrue(ModelDownloadManager.byteRate(5000).hasSuffix("/s"))
    }
}

extension ModelIntegrationTests {
    func testModelRowsRenderDownloadAndSelectionStates() throws {
        let states: [ModelDownloadState?] = [
            nil, .queued, .downloading(received: 5, total: 10, bytesPerSecond: 42),
            .verifying, .failed("offline")
        ]
        for model in SpeechModelCatalog.models {
            let file = model.defaultFile
            for (index, state) in states.enumerated() {
                let row = CatalogModelRow(model: model, quant: file.quant, selectedFilename: file.filename,
                                          isInstalled: false, state: state, onQuantChange: { _ in },
                                          onDownload: {}, onCancel: {}, onDelete: {}, onSelect: {},
                                          onRemoveRepository: index == 0 ? {} : nil)
                XCTAssertGreaterThan(NSHostingView(rootView: row).fittingSize.height, 0)
            }
        }
        let entry = LocalSpeechModel(filename: "custom.bin", url: try directory(), sizeMB: 12)
        for active in [true, false] {
            let row = ImportedModelRow(model: entry, isActive: active, onSelect: {}, onDelete: {})
            XCTAssertGreaterThan(NSHostingView(rootView: row).fittingSize.height, 0)
        }
        for error in [LocalModelError.unsupportedFileType, .alreadyExists("test"), .notFound("test")] {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }
}
