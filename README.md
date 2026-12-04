# EdgeDrop

Prebaci fajl s iPhonea na Mac tako što ga povučeš preko ruba ekrana, kao da su dva uređaja jedan ekran. Radi i obrnuto, s Maca na iPhone.

- **Bez servera i interneta:** uređaji se pronađu preko Bonjoura i komuniciraju direktno preko lokalne mreže (Network.framework, TCP).
- **Uživo:** dok vučeš karticu na iPhoneu, rub Mac ekrana zasvijetli na istoj visini i prati prst.
- **Animacije:** Metal shaderi za sjaj na rubu, usisavanje kartice i talas preko ekrana.
- **Mac:** menu bar aplikacija s providnim panelima na rubu ekrana; primljeni fajlovi idu u Downloads.

Napravljeno u SwiftUI-ju (iOS 17+, macOS 14+). Inspiracija: demo Tornikea Gomarelija.


## Fajlovi

| Fajl | Platforma | Šta radi |
|---|---|---|
| `EdgeDropApp.swift` | obje | Ulazna tačka: menu bar na Macu, prozor na iPhoneu |
| `Protocol.swift` | obje | Format poruka (`WireHeader`), `EdgeSide` |
| `PeerConnection.swift` | obje | Jedna TCP veza: slanje i čitanje poruka |
| `PeerService.swift` | obje | Bonjour oglašavanje i pretraga, ponovno spajanje |
| `FileCard.swift` | obje | Kartica fajla i sličica slike |
| `MacController.swift` | macOS | Logika na Macu i meni |
| `EdgeWindows.swift` | macOS | Prozori na rubu ekrana, drop zona, animacija |
| `PhoneView.swift` | iOS | Cijeli iPhone ekran: povlačenje, slanje i primanje |
| `EdgeEffects.swift` | obje | SwiftUI modifikatori za shadere (usisavanje, sjaj, talas) |
| `EdgeEffects.metal` | obje | Metal shaderi `edgeSuck`, `edgeGlow`, `ripple` |

Fajlovi za jednu platformu su umotani u `#if os(macOS)` / `#if os(iOS)`, pa je sve u jednom multiplatform targetu.

## Pokretanje

1. Otvori `EdgeDrop.xcodeproj` u Xcodeu.
2. Target **EdgeDrop → Signing & Capabilities**: izaberi svoj Team.
3. Pokreni na **My Mac**, pa na iPhoneu. Oba uređaja moraju biti na istoj Wi-Fi mreži.
4. Kad iOS i macOS pitaju za pristup lokalnoj mreži, odobri.

Potrebne postavke su već u projektu: `Info.plist` sa `NSLocalNetworkUsageDescription` i `NSBonjourServices` (`_edgedrop._tcp`), te App Sandbox na Macu (Incoming/Outgoing Connections, Downloads Read/Write).

## Testiranje

1. Mac i iPhone moraju biti na **istoj Wi-Fi mreži**. Kad iPhone prvi put pita za lokalnu mrežu, odobri. macOS 15+ to pita i na Macu.
2. U Mac meniju (ikonica iPhonea u menu baru) izaberi sa koje strane stoji telefon. iPhone tu stranu dobije automatski.
3. **iPhone → Mac**: izaberi fotografiju i odlučnim pokretom povuci karticu prema rubu. Na Macu uleti kartica na istoj visini, a fajl je u Downloads.
4. **Mac → iPhone**: prevuci fajl iz Findera skroz do ruba ekrana (tanka plava traka zasvijetli) i pusti.

## Poznata ograničenja

- iPhone aplikacija mora biti otvorena. Kad ode u pozadinu, veza se prekine, a po povratku se sama ponovo spoji.
- Fajl se cijeli učitava u memoriju, što je OK za slike, a za velike videe bi trebalo slanje u dijelovima sa progress barom.
- Veza nije šifrovana niti uparena. Za pravu upotrebu dodaj TLS (`NWProtocolTLS` sa PSK ili certifikatom) i uparivanje kodom.
- Strana se podešava ručno, jer Mac nema UWB čip pa ne može izmjeriti gdje je telefon.
- Radi samo sa glavnim ekranom Maca (`NSScreen.main`).

## Ideje za dalje

- Share Extension na iPhoneu, za slanje direktno iz Photos ili Files
- Više fajlova odjednom i progress za velike fajlove
- Šifrovana veza (TLS) i uparivanje kodom
