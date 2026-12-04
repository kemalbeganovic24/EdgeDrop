import SwiftUI

@main
struct EdgeDropApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("EdgeDrop", systemImage: "iphone") {
            MacMenuView(controller: appDelegate.controller, peer: appDelegate.controller.peer)
        }
        .menuBarExtraStyle(.window)
    }
    #else
    @StateObject private var peer = PeerService(role: .client)
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PhoneView()
                .environmentObject(peer)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: peer.resume()
            case .background: peer.suspend()
            default: break
            }
        }
    }
    #endif
}
