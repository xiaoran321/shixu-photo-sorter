import ShixuUI
import SwiftUI

@main
struct ShixuApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("时序", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 690)
        }
        .defaultSize(width: 980, height: 770)
        .windowResizability(.contentMinSize)
    }
}
