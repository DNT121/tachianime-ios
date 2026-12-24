import SwiftUI

@main
struct TachiAnimeApp: App {
    @StateObject private var vm = AppViewModel()

    var body: some Scene {
        WindowGroup {
            RootTabView(vm: vm)
                .preferredColorScheme(.dark)
        }
    }
}
