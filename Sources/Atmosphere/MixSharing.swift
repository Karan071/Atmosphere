import AppKit
import UniformTypeIdentifiers
import AtmosphereCore

/// Saves and opens `.atmosphere` files.
@MainActor enum MixSharing {
    /// Declared in the packaged app's Info.plist; `swift run` falls back to the file extension.
    private static let type = UTType("io.github.atmosphere-app.mix")
        ?? UTType(filenameExtension: MixFile.fileExtension, conformingTo: .json) ?? .json

    static func export(_ mix: Mix) {
        do {
            let file = try MixFile(sharing: mix)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [type]
            panel.nameFieldStringValue = mix.name.replacingOccurrences(of: "/", with: "-")
            panel.message = "Shares the sounds, levels and scene. Imported audio is left out."
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try file.data().write(to: url, options: .atomic)
        } catch {
            report("The mix could not be exported.", error)
        }
    }

    static func chooseImport(into model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        open(panel.urls, into: model)
    }

    static func open(_ urls: [URL], into model: AppModel) {
        var added: [String] = []
        for url in urls {
            do { added.append(try model.importMix(from: url)) }
            catch { report("“\(url.lastPathComponent)” could not be imported.", error) }
        }
        guard !added.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = added.count == 1 ? "“\(added[0])” was added." : "\(added.count) mixes were added."
        alert.informativeText = "Find it in Saved, under My Atmospheres."
        if added.count > 1 { alert.informativeText = "Find them in Saved, under My Atmospheres." }
        alert.runModal()
    }

    private static func report(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
