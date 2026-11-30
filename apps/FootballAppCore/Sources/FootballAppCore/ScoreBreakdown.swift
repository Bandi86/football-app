import Foundation

/// S238: a lezárt meccs pontszámának teljes, egy helyen olvasható képe.
/// A félidő és a végeredmény nem két külön chip, hanem egyetlen blokk:
/// a nagy szám a döntő eredmény, alatta a félidő és — ha volt — a
/// hosszabbítás/tizenegyesállás. Minden szöveg a megjelenített számokból jön.
public struct ScoreBreakdown: Equatable, Sendable {
    public let finalText: String
    public let finishLabel: String?
    public let halfTimeText: String?
    public let extraText: String?
    public let note: String?

    public init(finalText: String, finishLabel: String?,
                halfTimeText: String?, extraText: String?, note: String?) {
        self.finalText = finalText; self.finishLabel = finishLabel
        self.halfTimeText = halfTimeText; self.extraText = extraText
        self.note = note
    }

    /// Csak lezárt meccsnél érvényes; törölt/elhalasztott meccs rögzített
    /// góljai nem eredmény, ezért ilyenkor `nil`.
    public static func make(
        status: String, homeFt: Int?, awayFt: Int?,
        homeHt: Int?, awayHt: Int?,
        homeEt: Int?, awayEt: Int?,
        homePens: Int?, awayPens: Int?, decidedBy: String?
    ) -> ScoreBreakdown? {
        guard status == "finished" || status == "awarded" else { return nil }
        let display = ScoreDisplay(homeFt: homeFt, awayFt: awayFt,
                                   homeEt: homeEt, awayEt: awayEt,
                                   homePens: homePens, awayPens: awayPens)
        guard let display else { return nil }

        var half: String?
        if let h = homeHt, let a = awayHt { half = "Félidő \(h)–\(a)" }

        var extra: String?
        if let h = homeEt, let a = awayEt { extra = "120' \(h)–\(a)" }
        if let h = homePens, let a = awayPens {
            extra = (extra.map { "\($0) · " } ?? "") + "11-esek \(h)–\(a)"
        }

        return ScoreBreakdown(
            finalText: display.text,
            finishLabel: ScoreDisplay.finishLabel(status: status,
                                                  display: display,
                                                  decidedBy: decidedBy),
            halfTimeText: half, extraText: extra, note: display.note)
    }

    /// VoiceOver: a félidő és a végkifejlet egy mondatban, jelzéssel.
    public var accessibilityText: String {
        var parts = [finalText]
        if let finishLabel { parts.append(finishLabel) }
        if let halfTimeText { parts.append(halfTimeText) }
        if let extraText { parts.append(extraText) }
        if let note { parts.append(note) }
        return parts.joined(separator: ", ")
    }
}
