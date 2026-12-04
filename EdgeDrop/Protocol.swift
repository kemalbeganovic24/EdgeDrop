import Foundation

enum EdgeDrop {
    /// Bonjour tip servisa. Mora biti upisan i u Info → "Bonjour services".
    static let serviceType = "_edgedrop._tcp"
}

/// Strana ekrana na kojoj se nalazi DRUGI uređaj.
enum EdgeSide: String, Codable, CaseIterable, Identifiable {
    case left, right

    var id: String { rawValue }
    var opposite: EdgeSide { self == .left ? .right : .left }
    var label: String { self == .left ? "Lijevo" : "Desno" }
}

/// Zaglavlje svake poruke.
/// Format na žici: [UInt32 dužina zaglavlja][JSON zaglavlje][payload bajtovi]
struct WireHeader: Codable {
    enum Kind: String, Codable {
        case hello
        case file
        case drag      // uživo: fajl se vuče prema rubu (yFraction + progress)
        case dragEnd   // povlačenje prekinuto
    }

    var kind: Kind
    var deviceName: String? = nil
    /// Šalje Mac u hello poruci: sa koje strane Maca stoji iPhone.
    var peerSide: EdgeSide? = nil
    var fileName: String? = nil
    var payloadLength: Int = 0
    /// 0...1, visina na kojoj je fajl prešao rub (0 = vrh ekrana).
    var yFraction: Double? = nil
    /// Brzina pokreta u trenutku izlaska (tačke/s), koristi se za animaciju na drugoj strani.
    var velocity: Double? = nil
    /// 0...1, koliko je fajl blizu ruba dok se vuče (za sjaj na drugom uređaju).
    var progress: Double? = nil
}

extension String {
    /// Uklanja putanju iz imena fajla, da poslano ime ne može pisati van foldera.
    var safeFileName: String {
        let last = (self as NSString).lastPathComponent
        if last.isEmpty || last == "." || last == ".." || last == "/" {
            return "EdgeDrop-fajl"
        }
        return last
    }
}
