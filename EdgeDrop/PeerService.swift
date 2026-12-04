import Foundation
import Network
import Combine
#if os(iOS)
import UIKit
#else
import SystemConfiguration
#endif

extension EdgeDrop {
    /// Zajednički mrežni parametri za listener, browser i konekciju.
    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 4          // ne čekaj vječno na TCP handshake
        tcp.enableKeepalive = true         // brzo otkrij "mrtvu" vezu
        tcp.keepaliveIdle = 2
        tcp.keepaliveInterval = 1
        tcp.keepaliveCount = 3

        let parameters = NWParameters(tls: nil, tcp: tcp)
        // Dozvoli direktnu vezu uređaj–uređaj (AWDL, ista tehnologija kao AirDrop).
        // Brže je i radi i kad router loše propušta Bonjour.
        parameters.includePeerToPeer = true
        return parameters
    }
}

/// Otkrivanje uređaja i veza.
/// Mac je "host" (oglašava se preko Bonjoura), iPhone je "client" (traži Mac i spaja se).
@MainActor
final class PeerService: ObservableObject {
    enum Role {
        case host
        case client
    }

    @Published private(set) var status: String
    @Published private(set) var isConnected = false
    @Published private(set) var peerName: String?
    /// Samo na iPhoneu: sa koje strane Maca stoji iPhone (to javlja Mac).
    @Published private(set) var receivedPeerSide: EdgeSide?

    /// Samo na Macu: sa koje strane stoji iPhone. Šalje se iPhoneu u hello poruci.
    var advertisedPeerSide: EdgeSide? {
        didSet {
            if isConnected { sendHello() }
        }
    }

    /// Poziva se kad stigne fajl.
    var onFile: (@MainActor (WireHeader, Data) -> Void)?
    /// Drugi uređaj uživo vuče fajl prema rubu: (yFraction, progress).
    var onDrag: (@MainActor (Double, Double) -> Void)?
    /// Drugi uređaj je prekinuo povlačenje.
    var onDragEnd: (@MainActor () -> Void)?

    private let role: Role
    private let deviceName: String
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var peer: PeerConnection?
    private var started = false
    private var suspended = false

    /// Koliko dugo čekamo da veza postane spremna prije novog pokušaja.
    private let connectTimeout: Duration = .seconds(3)

    init(role: Role) {
        self.role = role
        self.status = role == .host ? "Čekam iPhone…" : "Tražim Mac…"
        #if os(iOS)
        self.deviceName = UIDevice.current.name
        #else
        // Brzo čitanje imena računara. (Host.current() zna blokirati i po nekoliko sekundi.)
        self.deviceName = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
        #endif
    }

    func start() {
        guard !started else { return }
        started = true
        switch role {
        case .host: startListener()
        case .client: startBrowser()
        }
    }

    /// iPhone: aplikacija ide u pozadinu. Odmah zatvori vezu, iOS bi je ionako ubio.
    func suspend() {
        guard role == .client, started, !suspended else { return }
        suspended = true
        browser?.cancel()
        browser = nil
        dropPeer()
        status = "Pauzirano"
    }

    /// iPhone: aplikacija je opet aktivna. Odmah kreni tražiti Mac.
    func resume() {
        guard role == .client, suspended else { return }
        suspended = false
        status = "Tražim Mac…"
        startBrowser()
    }

    func sendFile(name: String, data: Data, yFraction: Double, velocity: Double) {
        let header = WireHeader(kind: .file, fileName: name, yFraction: yFraction, velocity: velocity)
        peer?.send(header, payload: data)
    }

    func sendDrag(yFraction: Double, progress: Double) {
        peer?.send(WireHeader(kind: .drag, yFraction: yFraction, progress: progress))
    }

    func sendDragEnd() {
        peer?.send(WireHeader(kind: .dragEnd))
    }

    // MARK: - Mac: oglašavanje

    private func startListener() {
        do {
            let listener = try NWListener(using: EdgeDrop.parameters())
            listener.service = NWListener.Service(name: deviceName, type: EdgeDrop.serviceType)
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    self?.attach(connection)
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    if case .failed(let error) = state {
                        self?.status = "Greška: \(error.localizedDescription)"
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            status = "Ne mogu pokrenuti server: \(error.localizedDescription)"
        }
    }

    // MARK: - iPhone: traženje Maca

    private func startBrowser() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: EdgeDrop.serviceType, domain: nil), using: EdgeDrop.parameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                guard let self, self.peer == nil, let first = results.first else { return }
                self.connect(to: first.endpoint)
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                if case .failed(let error) = state {
                    self?.status = "Greška pretrage: \(error.localizedDescription)"
                    self?.retryFromScratch()
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func connect(to endpoint: NWEndpoint) {
        status = "Spajam se…"
        let connection = NWConnection(to: endpoint, using: EdgeDrop.parameters())
        attach(connection)

        // Ako veza ne proradi brzo (npr. stari Bonjour zapis), odustani i pokušaj ispočetka.
        guard let candidate = peer else { return }
        Task { [weak self, weak candidate] in
            try? await Task.sleep(for: self?.connectTimeout ?? .seconds(3))
            guard let self, let candidate, self.peer === candidate, !self.isConnected else { return }
            self.status = "Spajanje traje predugo, pokušavam ponovo…"
            self.retryFromScratch()
        }
    }

    /// Zatvori sve i kreni tražiti Mac ponovo (samo iPhone).
    private func retryFromScratch() {
        guard role == .client, !suspended else { return }
        dropPeer()
        browser?.cancel()
        browser = nil
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !self.suspended, self.browser == nil else { return }
            self.startBrowser()
        }
    }

    // MARK: - Veza

    private func attach(_ connection: NWConnection) {
        peer?.cancel()
        let newPeer = PeerConnection(connection: connection)
        newPeer.onStateChange = { [weak self, weak newPeer] state in
            // Ignoriši događaje stare veze koja je zamijenjena novom.
            guard let self, let newPeer, self.peer === newPeer else { return }
            self.handleState(state)
        }
        newPeer.onMessage = { [weak self] header, payload in
            self?.handleMessage(header, payload)
        }
        peer = newPeer
        newPeer.start()
    }

    private func dropPeer() {
        let old = peer
        peer = nil
        old?.cancel()
        isConnected = false
        peerName = nil
    }

    private func handleState(_ state: NWConnection.State) {
        switch state {
        case .ready:
            isConnected = true
            status = "Povezano"
            sendHello()
        case .failed, .cancelled:
            dropPeer()
            status = role == .host ? "Čekam iPhone…" : "Tražim Mac…"
            if role == .client { retryFromScratch() }
        case .waiting(let error):
            // "waiting" znači da trenutno ne može doći do drugog uređaja.
            // Na iPhoneu ne čekamo, nego odmah tražimo ponovo.
            status = "Čekam mrežu: \(error.localizedDescription)"
            if role == .client { retryFromScratch() }
        default:
            break
        }
    }

    private func handleMessage(_ header: WireHeader, _ payload: Data) {
        switch header.kind {
        case .hello:
            peerName = header.deviceName
            if let name = header.deviceName { status = "Povezano: \(name)" }
            if role == .client { receivedPeerSide = header.peerSide }
        case .file:
            onFile?(header, payload)
        case .drag:
            onDrag?(header.yFraction ?? 0.5, header.progress ?? 0)
        case .dragEnd:
            onDragEnd?()
        }
    }

    private func sendHello() {
        let side = role == .host ? advertisedPeerSide : nil
        peer?.send(WireHeader(kind: .hello, deviceName: deviceName, peerSide: side))
    }
}
