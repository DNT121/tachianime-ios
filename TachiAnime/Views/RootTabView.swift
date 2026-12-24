import SwiftUI

struct RootTabView: View {
    @ObservedObject var vm: AppViewModel
    @State private var selectedTab: Int = 2 // Default to Browse on fresh launch

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                LibraryTabView(vm: vm, onGoToBrowse: { selectedTab = 2 })
                    .tabItem { Label("Library", systemImage: "bookmark.fill") }
                    .tag(0)

                UpdatesTabView(vm: vm)
                    .tabItem { Label("Updates", systemImage: "bell.fill") }
                    .tag(1)

                BrowseView(vm: vm)
                    .tabItem { Label("Browse", systemImage: "safari.fill") }
                    .tag(2)

                HistoryTabView(vm: vm)
                    .tabItem { Label("History", systemImage: "clock.fill") }
                    .tag(3)

                SettingsTabView(vm: vm)
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(4)
            }
            .tint(TachiTheme.cyan)
            .onAppear {
                if !vm.library.isEmpty {
                    selectedTab = 0
                }
            }

            if let toast = vm.toastMessage {
                Text(toast)
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(TachiTheme.card.opacity(0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(TachiTheme.cyan.opacity(0.45), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.bottom, 68)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}
