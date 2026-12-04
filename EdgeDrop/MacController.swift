#if os(macOS)
import SwiftUI
import Combine
import AppKit

@MainActor
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    let controller = MacController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
    }
}

/// Povezuje mrežu (PeerService) i prozore na rubu ekrana (EdgeWindows).
@MainActor
final class MacController: ObservableObject {
    let peer: PeerService

    /// Sa koje strane Maca stoji iPhone.
    @Published var phoneSide: EdgeSide {
        didSet {
            UserDefaults.standard.set(phoneSide.rawValue, forKey: "phoneSide")
            edges?.reposition(side: phoneSide)
            peer.advertisedPeerSide = phoneSide
        }
    }

    @Published private(set) var lastReceived: URL?

    private var edges: EdgeWindows?

    init() {
        let saved = UserDefaults.standard.string(forKey: "phoneSide").flatMap(EdgeSide.init(rawValue:)) ?? .right
        self.peer = PeerService(role: .host)
        self.phoneSide = saved
        peer.advertisedPeerSide = saved
    }

    func start() {
        let edges = EdgeWindows(side: phoneSide)
        edges.onDropFile = { [weak self] url, yFraction in
            self?.send(url: url, yFraction: yFraction)
        }
        edges.onDragHover = { [weak self] yFraction in
            guard let self, self.peer.isConnected else { return }
            if let yFraction {
                self.peer.sendDrag(yFraction: yFraction, progress: 0.8)
            } else {
                self.peer.sendDragEnd()
            }
        }
        self.edges = edges

        peer.onFile = { [weak self] header, data in
            self?.receive(header, data)
        }
        peer.onDrag = { [weak self] yFraction, progress in
            self?.edges?.flights.remoteDrag(y: yFraction, progress: progress)
        }
        peer.onDragEnd = { [weak self] in
            self?.edges?.flights.remoteDragEnded()
        }
        peer.start()
    }

    // MARK: - Mac → iPhone

    private func send(url: URL, yFraction: Double) {
        guard peer.isConnected else {
            NSSound.beep()
            return
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              let data = try? Data(contentsOf: url) else {
            NSSound.beep()
            return
        }
        let name = url.lastPathComponent
        edges?.flights.outgoing(name: name, image: previewImage(from: data), yFraction: yFraction)
        peer.sendFile(name: name, data: data, yFraction: yFraction, velocity: 900)
    }

    // MARK: - iPhone → Mac

    private func receive(_ header: WireHeader, _ data: Data) {
        let name = (header.fileName ?? "EdgeDrop-fajl").safeFileName
        let url = uniqueDownloadsURL(for: name)
        do {
            try data.write(to: url, options: .atomic)
            lastReceived = url
        } catch {
            print("EdgeDrop: ne mogu sačuvati \(name): \(error)")
        }
        edges?.flights.incoming(
            name: name,
            image: previewImage(from: data),
            yFraction: header.yFraction ?? 0.5,
            velocity: header.velocity ?? 1000
        )
    }

    private func uniqueDownloadsURL(for name: String) -> URL {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name)
        var index = 1
        while FileManager.default.fileExists(atPath: url.path) {
            let candidate = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            url = folder.appendingPathComponent(candidate)
            index += 1
        }
        return url
    }
}

/// Meni u menu baru.
struct MacMenuView: View {
    @ObservedObject var controller: MacController
    @ObservedObject var peer: PeerService

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(peer.status, systemImage: peer.isConnected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(peer.isConnected ? Color.green : Color.secondary)

            Picker("iPhone stoji:", selection: $controller.phoneSide) {
                ForEach(EdgeSide.allCases) { side in
                    Text(side.label).tag(side)
                }
            }
            .pickerStyle(.segmented)

            Text("Prevuci fajl do \(controller.phoneSide == .right ? "desnog" : "lijevog") ruba ekrana da ga pošalješ na iPhone. Primljeni fajlovi idu u Downloads.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let url = controller.lastReceived {
                Button("Prikaži zadnji primljeni: \(url.lastPathComponent)") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }

            Divider()

            Button("Zatvori EdgeDrop") {
                NSApp.terminate(nil)
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}
#endif
