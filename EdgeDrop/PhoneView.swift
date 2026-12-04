#if os(iOS)
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Payload: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
    let image: Image?
    var fileURL: URL? = nil
}

struct PhoneView: View {
    @EnvironmentObject private var peer: PeerService

    @State private var outgoing: Payload?
    @State private var incoming: Payload?
    @State private var incomingY: Double = 0.5
    @State private var incomingLanded = false
    @State private var drag: CGSize = .zero
    @State private var photoItem: PhotosPickerItem?
    @State private var showImporter = false
    @State private var sentCount = 0
    @State private var receivedCount = 0

    // Sjaj na rubu kad Mac vuče fajl prema telefonu (ili kad fajl stigne)
    @State private var remoteGlowY: Double = 0.5
    @State private var remoteGlowStrength: Double = 0

    // Talas preko ekrana
    @State private var rippleOrigin: CGPoint = .zero
    @State private var rippleCount = 0

    // Slanje pozicije prsta Macu uživo
    @State private var isStreaming = false
    @State private var lastDragSend = Date.distantPast

    @State private var screenSize: CGSize = .zero

    /// Strana na kojoj je Mac. Mac javlja sa koje strane je iPhone, pa uzimamo suprotnu.
    private var macSide: EdgeSide { peer.receivedPeerSide?.opposite ?? .left }
    private var direction: CGFloat { macSide == .right ? 1 : -1 }
    private let cardSize = CGSize(width: 220, height: 270)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                edgeGlow(in: geo.size)

                VStack {
                    statusBar
                    Spacer()
                    if outgoing == nil && incoming == nil {
                        pickers
                    } else if outgoing != nil {
                        Button("Odustani") {
                            withAnimation(.spring) {
                                outgoing = nil
                                drag = .zero
                            }
                            endStreaming()
                        }
                    }
                }
                .padding()

                if let outgoing {
                    outgoingCard(outgoing, in: geo.size)
                }

                if let incoming {
                    incomingCard(incoming, in: geo.size)
                }
            }
            .modifier(RippleEffect(origin: rippleOrigin, trigger: rippleCount))
            .onAppear { screenSize = geo.size }
            .onChange(of: geo.size) { _, newSize in screenSize = newSize }
        }
        .onAppear {
            peer.onFile = { header, data in
                receive(header, data)
            }
            peer.onDrag = { y, progress in
                withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.85)) {
                    remoteGlowY = y
                    remoteGlowStrength = 0.3 + 0.7 * progress
                }
            }
            peer.onDragEnd = {
                withAnimation(.easeOut(duration: 0.4)) {
                    remoteGlowStrength = 0
                }
            }
            peer.start()
        }
        .onChange(of: photoItem) { _, item in
            loadPhoto(item)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
            loadFile(result)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: sentCount)
        .sensoryFeedback(.success, trigger: receivedCount)
    }

    // MARK: - Dijelovi ekrana

    private var statusBar: some View {
        VStack(spacing: 4) {
            Label(peer.status, systemImage: peer.isConnected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(peer.isConnected ? Color.green : Color.secondary)
            if peer.isConnected {
                Text("Mac je \(macSide == .right ? "desno" : "lijevo") – prevuci karticu prema tom rubu")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var pickers: some View {
        VStack(spacing: 12) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("Izaberi fotografiju", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                showImporter = true
            } label: {
                Label("Izaberi fajl", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
    }

    /// Sjaj na rubu prema Macu: raste dok vučeš karticu, ili dok Mac vuče fajl prema telefonu.
    private func edgeGlow(in size: CGSize) -> some View {
        let local = localDragProgress(in: size)
        let localY = Double((size.height / 2 + drag.height) / size.height)
        let useLocal = local > remoteGlowStrength
        return HStack(spacing: 0) {
            if macSide == .right { Spacer(minLength: 0) }
            EdgeGlow(
                side: macSide,
                y: useLocal ? localY : remoteGlowY,
                strength: useLocal ? local : remoteGlowStrength
            )
            .frame(width: 160)
            if macSide == .left { Spacer(minLength: 0) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func outgoingCard(_ item: Payload, in size: CGSize) -> some View {
        FileCard(name: item.name, image: item.image)
            .frame(width: cardSize.width, height: cardSize.height)
            .modifier(EdgeSuck(progress: suckProgress(in: size), direction: Double(direction), size: cardSize))
            .rotationEffect(.degrees(Double(drag.width) / 40))
            .offset(drag)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        drag = value.translation
                        streamDrag(in: size)
                    }
                    .onEnded { value in
                        finishDrag(value, item: item, size: size)
                    }
            )
            .transition(.scale.combined(with: .opacity))
    }

    private func incomingCard(_ item: Payload, in size: CGSize) -> some View {
        let startX = macSide == .right ? size.width + cardSize.width / 2 : -cardSize.width / 2
        return VStack(spacing: 16) {
            FileCard(name: item.name, image: item.image)
                .frame(width: cardSize.width, height: cardSize.height)
                .modifier(EdgeSuck(progress: incomingLanded ? 0 : 1, direction: Double(direction), size: cardSize))

            if incomingLanded, let url = item.fileURL {
                HStack {
                    ShareLink(item: url) {
                        Label("Podijeli / sačuvaj", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Zatvori") {
                        withAnimation(.spring) { incoming = nil }
                    }
                    .buttonStyle(.bordered)
                }
                .transition(.opacity)
            }
        }
        .position(
            x: incomingLanded ? size.width / 2 : startX,
            y: incomingLanded ? size.height / 2 : incomingY * size.height
        )
    }

    // MARK: - Pomoćne vrijednosti

    /// 0...1 koliko je kartica povučena prema Macu.
    private func localDragProgress(in size: CGSize) -> Double {
        guard outgoing != nil else { return 0 }
        return Double(min(max(drag.width * direction / (size.width * 0.5), 0), 1))
    }

    /// Usisavanje počinje kad je kartica blizu ruba.
    private func suckProgress(in size: CGSize) -> Double {
        Double(min(max((drag.width * direction - size.width * 0.12) / (size.width * 0.4), 0), 1))
    }

    // MARK: - Logika

    /// Šalje Macu poziciju kartice ~60 puta u sekundi, da Mac uživo pokaže sjaj na svom rubu.
    private func streamDrag(in size: CGSize) {
        guard peer.isConnected else { return }
        let progress = localDragProgress(in: size)
        guard progress > 0 else {
            endStreaming()
            return
        }
        let now = Date()
        guard now.timeIntervalSince(lastDragSend) > 1.0 / 60.0 else { return }
        lastDragSend = now
        isStreaming = true
        let y = min(max(Double((size.height / 2 + drag.height) / size.height), 0), 1)
        peer.sendDrag(yFraction: y, progress: progress)
    }

    private func endStreaming() {
        guard isStreaming else { return }
        isStreaming = false
        peer.sendDragEnd()
    }

    private func finishDrag(_ value: DragGesture.Value, item: Payload, size: CGSize) {
        // Gledamo gdje bi kartica završila (sa inercijom), ne samo gdje je prst pušten.
        let predicted = value.predictedEndTranslation.width * direction
        guard peer.isConnected, predicted > size.width * 0.5 else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { drag = .zero }
            endStreaming()
            return
        }

        let y = min(max((size.height / 2 + value.translation.height) / size.height, 0), 1)
        let velocity = abs(value.predictedEndTranslation.width - value.translation.width) * 4
        peer.sendFile(name: item.name, data: item.data, yFraction: Double(y), velocity: Double(velocity))
        isStreaming = false
        sentCount += 1
        rippleOrigin = CGPoint(x: macSide == .right ? size.width : 0, y: y * size.height)

        withAnimation(.easeIn(duration: 0.25)) {
            drag.width = direction * (size.width / 2 + cardSize.width)
        } completion: {
            outgoing = nil
            drag = .zero
            rippleCount += 1
        }
    }

    private func receive(_ header: WireHeader, _ data: Data) {
        let name = (header.fileName ?? "EdgeDrop-fajl").safeFileName
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? data.write(to: url, options: .atomic)

        incomingLanded = false
        incomingY = header.yFraction ?? 0.5
        incoming = Payload(name: name, data: data, image: previewImage(from: data), fileURL: url)
        receivedCount += 1

        // Bljesak na rubu odakle fajl dolazi
        remoteGlowY = incomingY
        withAnimation(.easeOut(duration: 0.12)) { remoteGlowStrength = 1 }

        Task {
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.spring(response: 0.65, dampingFraction: 0.7)) {
                incomingLanded = true
            }
            withAnimation(.easeOut(duration: 1.0)) {
                remoteGlowStrength = 0
            }
            try? await Task.sleep(for: .milliseconds(380))
            rippleOrigin = CGPoint(x: screenSize.width / 2, y: screenSize.height / 2)
            rippleCount += 1
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self) {
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                let name = "Foto-\(Self.timestamp()).\(ext)"
                withAnimation(.spring) {
                    outgoing = Payload(name: name, data: data, image: previewImage(from: data))
                }
            }
            photoItem = nil
        }
    }

    private func loadFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: url) else { return }
        withAnimation(.spring) {
            outgoing = Payload(name: url.lastPathComponent, data: data, image: previewImage(from: data))
        }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
#endif
