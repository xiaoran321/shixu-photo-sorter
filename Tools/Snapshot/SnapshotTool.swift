import AppKit
import Foundation
import PhotoSorterCore
import ShixuUI
import SwiftUI

/// Development-only renderer for README screenshots. It renders ContentView
/// offscreen with ImageRenderer and never uses screen capture.
@main
struct SnapshotTool {
    @MainActor
    static func main() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3 else {
            fputs("Usage: SnapshotTool <welcome|ready|hierarchy|complete|history> <fixture-folder> [output.png]\n", stderr)
            exit(2)
        }

        let mode = arguments[1]
        let fixture = URL(fileURLWithPath: arguments[2], isDirectory: true)
        let output = URL(
            fileURLWithPath: arguments.count >= 4 ? arguments[3] : "shixu-\(mode).png"
        )

        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)

        let suiteName = "app.shixu.snapshot.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("Could not create snapshot preferences")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let historyFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("shixu-snapshot-history-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: historyFile) }

        let model = AppModel(
            defaults: defaults,
            timeZone: TimeZone(identifier: "Asia/Shanghai")!,
            choice: .oneHour,
            customMinutes: 30,
            historyFileURL: historyFile
        )
        if mode == "hierarchy" {
            // The fixture has 16 dates spread across seven months, so a daily
            // interval produces year/month/date folders.
            model.setChoice(.oneDay)
            model.setDayStartMinutes(120)
        }
        if mode != "welcome" {
            // README previews show the opt-in XMP companion switch enabled.
            model.setMoveXMPCompanions(true)
        }
        if mode != "welcome" {
            model.selectFolder(fixture)
            try await waitUntil { !model.isScanning && (model.plan != nil || model.errorMessage != nil) }
            if let error = model.errorMessage {
                fatalError("Fixture scan failed: \(error)")
            }
        }
        if mode == "complete" || mode == "history" {
            model.startSorting()
            try await waitUntil { !model.isSorting && (model.result != nil || model.errorMessage != nil) }
            if let error = model.errorMessage {
                fatalError("Fixture sort failed: \(error)")
            }
        }

        let view: AnyView
        if mode == "history" {
            view = AnyView(
                HistoryView(
                    model: model,
                    onClose: {},
                    onRequestUndo: { _ in }
                )
                .frame(width: 760, height: 590)
                .environment(\.colorScheme, .light)
                .environment(\.shixuSnapshotRendering, true)
            )
        } else {
            view = AnyView(
                ContentView(model: model)
                    .frame(width: 980, height: 770)
                    .environment(\.colorScheme, .light)
                    .environment(\.shixuSnapshotRendering, true)
            )
        }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        renderer.isOpaque = true
        guard let cgImage = renderer.cgImage else {
            fatalError("ImageRenderer did not produce an image")
        }
        let representation = NSBitmapImageRep(cgImage: cgImage)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            fatalError("Could not encode the rendered image as PNG")
        }
        try data.write(to: output, options: .atomic)
        print("Wrote \(output.path) (\(cgImage.width)x\(cgImage.height))")
    }

    @MainActor
    private static func waitUntil(
        timeoutSeconds: Double = 15,
        _ condition: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() {
            if Date() > deadline {
                throw NSError(
                    domain: "Shixu.Snapshot",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for model state"]
                )
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}
