import Foundation

/// One shared route for Finder/Dock opens and window drops. Never treat a project as a mesh.
public enum DocumentFiles {
    public static let projectExtensions = ["resin","resinroom"]
    public enum Route: Equatable { case project(URL), models([URL]) }
    public static func route(_ urls: [URL]) throws -> Route {
        guard !urls.isEmpty,urls.allSatisfy(\.isFileURL) else { throw ModelError.invalid("Open local project or model files.") }
        let projects = urls.filter { projectExtensions.contains($0.pathExtension.lowercased()) }
        if !projects.isEmpty {
            guard urls.count == 1,let project = projects.first else {
                throw ModelError.invalid("Open one project at a time, separately from model imports.")
            }
            return .project(project)
        }
        guard urls.allSatisfy({ MeshImporter.supportedExtensions.contains($0.pathExtension.lowercased()) }) else {
            throw ModelError.invalid("Open a .resin project or an STL, OBJ, FBX, STEP or STP model.")
        }
        return .models(urls)
    }
}
