import Foundation
import Testing
@testable import EstranCore
@testable import EstranRender

/// Checks what ships in Resources: a broken shader or manifest would otherwise only show on a user's desktop.
struct ContentTests {
    private static let resources = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")

    private static var packages: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: resources.appending(path: "Wallpapers"), includingPropertiesForKeys: nil)) ?? []
    }

    @Test func everyPackageLoads() throws {
        #expect(Self.packages.count >= 10)
        for package in Self.packages { #expect(throws: Never.self) { try Manifest.read(from: package) } }
    }

    @Test(arguments: packages.filter { FileManager.default.fileExists(atPath: $0.appending(path: "shader.metal").path) })
    func everyShaderDraws(_ package: URL) async throws {
        let image = try await ShaderProgram.snapshot(package.appending(path: "shader.metal"), width: 64, height: 40, time: 3).image
        #expect(image != nil)
    }

    @Test func everyLanguageOfferedIsTranslated() {
        for language in AppLanguage.all {
            let table = Self.resources.appending(path: "\(language.code).lproj/Localizable.strings")
            #expect(FileManager.default.fileExists(atPath: table.path), "\(language.code)")
        }
    }
}
