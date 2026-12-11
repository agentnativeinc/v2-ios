import SwiftUI
import AVFoundation

@main
struct V2App: App {
    @State private var store = Store()

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        Fonts.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(V2.ink)
        }
    }
}
