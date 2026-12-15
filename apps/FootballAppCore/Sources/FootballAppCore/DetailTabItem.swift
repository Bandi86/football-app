import Foundation

/// Részletező nézetek közös fül-eleme (S284).
///
/// Csak a tartalmat írja le (cím, opcionális ikon és darabszám, letiltott
/// állapot); a megjelenítést a kliens végzi. Így a fül-sáv szövegei és a
/// VoiceOver-címke egy helyen, tesztelhetően élnek, nem szóródnak szét a
/// nézetekben.
public struct DetailTabItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String?
    /// Ismert darabszám; „nil” esetén a fül nem mutat jelvényt (nem 0-t!).
    public let count: Int?
    public let isEnabled: Bool

    public init(id: String,
                title: String,
                symbol: String? = nil,
                count: Int? = nil,
                isEnabled: Bool = true) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.count = count
        self.isEnabled = isEnabled
    }

    /// A darabszám megjelenített szövege; ismeretlen számnál nincs jelvény.
    public var countText: String? {
        count.map(String.init)
    }

    /// A VoiceOver-címke: a darabszám csak akkor kerül bele, ha ismert.
    public var accessibilityLabel: String {
        guard let count else { return title }
        return "\(title), \(count) elem"
    }
}
