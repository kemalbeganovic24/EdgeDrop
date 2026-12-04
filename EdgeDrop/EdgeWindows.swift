#if os(macOS)
import SwiftUI
import Combine
import AppKit

/// Dva prozora na rubu Mac ekrana:
/// - dropPanel: uska traka (6 pt) koja prima fajlove prevučene do ruba
/// - flightPanel: širi providan prozor u kojem se crtaju sjaj i kartice (ne prima klikove)
@MainActor
final class EdgeWindows {
    let flights: FlightModel
    var onDropFile: ((URL, Double) -> Void)?
    /// Fajl se vuče iznad trake (y udio visine), ili nil kad je izašao.
    var onDragHover: ((Double?) -> Void)?

    private let dropPanel: NSPanel
    private let flightPanel: NSPanel

    private let dropWidth: CGFloat = 6
    private let flightWidth: CGFloat = 360

    init(side: EdgeSide) {
        flights = FlightModel()
        dropPanel = EdgeWindows.makePanel()
        flightPanel = EdgeWindows.makePanel()

        flightPanel.ignoresMouseEvents = true
        flightPanel.contentView = NSHostingView(rootView: EdgeFlightView(model: flights))

        dropPanel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        let dropView = DropZoneView(frame: .zero)
        dropPanel.contentView = dropView
        dropView.onDrop = { [weak self] url, yFraction in
            self?.onDropFile?(url, Double(yFraction))
        }
        dropView.onHover = { [weak self] yFraction in
            guard let self else { return }
            let y = yFraction.map { Double($0) }
            self.flights.localHover(y: y)
            self.onDragHover?(y)
        }

        reposition(side: side)
        flightPanel.orderFrontRegardless()
        dropPanel.orderFrontRegardless()
    }

    func reposition(side: EdgeSide) {
        flights.side = side
        guard let screen = NSScreen.main else { return }
        let frame = screen.frame

        let dropX = side == .right ? frame.maxX - dropWidth : frame.minX
        let flightX = side == .right ? frame.maxX - flightWidth : frame.minX

        dropPanel.setFrame(NSRect(x: dropX, y: frame.minY, width: dropWidth, height: frame.height), display: true)
        flightPanel.setFrame(NSRect(x: flightX, y: frame.minY, width: flightWidth, height: frame.height), display: true)
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }
}

/// Uska traka na rubu ekrana koja prima prevučene fajlove.
final class DropZoneView: NSView {
    /// URL fajla i visina ispuštanja (0 = vrh ekrana, 1 = dno).
    var onDrop: ((URL, CGFloat) -> Void)?
    /// Visina dok se fajl vuče iznad trake, nil kad izađe.
    var onHover: ((CGFloat?) -> Void)?

    // Potpuno providni pikseli propuštaju miš kroz prozor, zato traka ima blagu boju.
    private let idleColor = NSColor.controlAccentColor.withAlphaComponent(0.12)
    private let activeColor = NSColor.controlAccentColor.withAlphaComponent(0.8)
    private var lastHover = Date.distantPast

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = idleColor.cgColor
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) nije podržan")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        layer?.backgroundColor = activeColor.cgColor
        reportHover(sender, force: true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        reportHover(sender, force: false)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        layer?.backgroundColor = idleColor.cgColor
        onHover?(nil)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        layer?.backgroundColor = idleColor.cgColor
        let objects = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        guard let url = objects?.first as? URL else {
            onHover?(nil)
            return false
        }
        onDrop?(url, yFraction(of: sender))
        return true
    }

    private func yFraction(of sender: NSDraggingInfo) -> CGFloat {
        let point = convert(sender.draggingLocation, from: nil)
        let fraction = bounds.height > 0 ? 1 - point.y / bounds.height : 0.5
        return min(max(fraction, 0), 1)
    }

    /// Najviše ~60 puta u sekundi.
    private func reportHover(_ sender: NSDraggingInfo, force: Bool) {
        let now = Date()
        guard force || now.timeIntervalSince(lastHover) > 1.0 / 60.0 else { return }
        lastHover = now
        onHover?(yFraction(of: sender))
    }
}

// MARK: - Animacija

struct Flight: Identifiable {
    enum Phase {
        case outside   // iza ruba ekrana (na strani iPhonea)
        case landed    // unutra, vidljiva
        case gone      // nestaje
    }

    let id = UUID()
    let name: String
    let image: Image?
    let yFraction: Double
    var phase: Phase
}

@MainActor
final class FlightModel: ObservableObject {
    @Published var flights: [Flight] = []
    @Published var side: EdgeSide = .right
    @Published var glowY: Double = 0.5
    @Published var glowStrength: Double = 0

    // MARK: Sjaj

    /// iPhone uživo vuče karticu prema Macu.
    func remoteDrag(y: Double, progress: Double) {
        withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.85)) {
            glowY = y
            glowStrength = 0.3 + 0.7 * progress
        }
    }

    func remoteDragEnded() {
        withAnimation(.easeOut(duration: 0.4)) {
            glowStrength = 0
        }
    }

    /// Fajl se na Macu vuče iznad trake na rubu.
    func localHover(y: Double?) {
        if let y {
            withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.85)) {
                glowY = y
                glowStrength = 0.75
            }
        } else {
            remoteDragEnded()
        }
    }

    private func burst(at y: Double) {
        glowY = y
        withAnimation(.easeOut(duration: 0.12)) {
            glowStrength = 1
        }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(.easeOut(duration: 1.0)) {
                glowStrength = 0
            }
        }
    }

    // MARK: Kartice

    /// Fajl stiže sa iPhonea: bljesak na rubu, pa kartica izađe iz njega.
    func incoming(name: String, image: Image?, yFraction: Double, velocity: Double) {
        burst(at: yFraction)

        let flight = Flight(name: name, image: image, yFraction: yFraction, phase: .outside)
        let id = flight.id
        flights.append(flight)

        // Brži pokret na telefonu = brži ulazak na Macu.
        let response = min(max(0.75 - velocity / 8000, 0.35), 0.75)

        Task {
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.spring(response: response, dampingFraction: 0.65)) {
                setPhase(.landed, for: id)
            }
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.easeIn(duration: 0.35)) {
                setPhase(.gone, for: id)
            }
            try? await Task.sleep(for: .seconds(0.4))
            flights.removeAll { $0.id == id }
        }
    }

    /// Fajl ide na iPhone: kartica se usisa u rub.
    func outgoing(name: String, image: Image?, yFraction: Double) {
        let flight = Flight(name: name, image: image, yFraction: yFraction, phase: .landed)
        let id = flight.id
        flights.append(flight)

        Task {
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.easeIn(duration: 0.35)) {
                setPhase(.outside, for: id)
            }
            try? await Task.sleep(for: .milliseconds(250))
            burst(at: yFraction)
            withAnimation(.easeOut(duration: 0.15)) {
                flights.removeAll { $0.id == id }
            }
        }
    }

    private func setPhase(_ phase: Flight.Phase, for id: UUID) {
        guard let index = flights.firstIndex(where: { $0.id == id }) else { return }
        flights[index].phase = phase
    }
}

struct EdgeFlightView: View {
    @ObservedObject var model: FlightModel

    private let cardSize = CGSize(width: 150, height: 180)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                EdgeGlow(side: model.side, y: model.glowY, strength: model.glowStrength, baseline: 0)

                ForEach(model.flights) { flight in
                    FileCard(name: flight.name, image: flight.image)
                        .frame(width: cardSize.width, height: cardSize.height)
                        .modifier(EdgeSuck(
                            progress: flight.phase == .outside ? 1 : 0,
                            direction: model.side == .right ? 1 : -1,
                            size: cardSize
                        ))
                        .opacity(flight.phase == .gone ? 0 : 1)
                        .position(
                            x: xPosition(for: flight.phase, width: geo.size.width),
                            y: yPosition(for: flight.yFraction, height: geo.size.height)
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipped()
    }

    private func xPosition(for phase: Flight.Phase, width: CGFloat) -> CGFloat {
        let distanceFromEdge: CGFloat
        switch phase {
        case .outside: distanceFromEdge = cardSize.width / 2 - 40
        case .landed: distanceFromEdge = 40 + cardSize.width / 2
        case .gone: distanceFromEdge = 70 + cardSize.width / 2
        }
        return model.side == .right ? width - distanceFromEdge : distanceFromEdge
    }

    private func yPosition(for fraction: Double, height: CGFloat) -> CGFloat {
        let y = CGFloat(fraction) * height
        return min(max(y, cardSize.height / 2 + 40), height - cardSize.height / 2 - 20)
    }
}
#endif
