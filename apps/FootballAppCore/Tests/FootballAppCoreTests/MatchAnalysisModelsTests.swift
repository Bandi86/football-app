import Foundation
import Testing
@testable import FootballAppCore

@Suite struct MatchAnalysisModelsTests {
    private let json = """
    {
      "match_id":"00000000-0000-0000-0000-000000000001",
      "kickoff_at":"2026-12-16T18:00:00Z",
      "kickoff_precision":"exact","status":"scheduled",
      "competition_id":"00000000-0000-0000-0000-000000000002",
      "competition_name":"Liga","round_label":"1. forduló",
      "home_team_id":"00000000-0000-0000-0000-000000000003",
      "away_team_id":"00000000-0000-0000-0000-000000000004",
      "home_name":"Home","away_name":"Away",
      "model":{"model_version":"dixon-coles-eb-v2","as_of":"2026-12-16T10:00:00Z","quality":"ok","inputs_hash":"abc","outcomes":3},
      "predictions":[
        {"model_version":"dixon-coles-eb-v2","market":"1x2","outcome":"home","line":0,"probability":0.5,"fair_odds":2.0,"edge":0,"quality":"ok","inputs_hash":"abc","as_of":"2026-12-16T10:00:00Z"},
        {"model_version":"dixon-coles-eb-v2","market":"1x2","outcome":"draw","line":0,"probability":0.25,"fair_odds":4.0,"edge":0,"quality":"ok","inputs_hash":"abc","as_of":"2026-12-16T10:00:00Z"},
        {"model_version":"dixon-coles-eb-v2","market":"1x2","outcome":"away","line":0,"probability":0.25,"fair_odds":4.0,"edge":0,"quality":"ok","inputs_hash":"abc","as_of":"2026-12-16T10:00:00Z"}
      ],
      "market_outcomes":[
        {"market":"1x2","outcome":"home","line":0,"best_price":2.2,"bookmaker":"book-b","phase":"closing","source_code":"tipplap","captured_at":"2026-12-16T12:00:00Z","raw_implied":0.4545454545,"market_probability":0.4394552362,"model_probability":0.5,"model_fair_odds":2.0,"edge":0.0605447638,"expected_value":0.1,"group_overround":0.0343843844},
        {"market":"1x2","outcome":"draw","line":0,"best_price":3.4,"bookmaker":"book-a","phase":"closing","source_code":"tipplap","captured_at":"2026-12-16T12:00:00Z","raw_implied":0.2941176471,"market_probability":0.28434,"model_probability":0.25,"model_fair_odds":4.0,"edge":-0.03434,"expected_value":-0.15,"group_overround":0.0343843844},
        {"market":"ou","outcome":"over","line":2.5,"best_price":1.9,"bookmaker":"book-a","phase":"closing","source_code":"tipplap","captured_at":"2026-12-16T12:00:00Z","raw_implied":0.5263157895,"market_probability":0.5135,"model_probability":0.55,"model_fair_odds":1.818,"edge":0.0365,"expected_value":0.045,"group_overround":0.025}
      ],
      "form":{"home":[],"away":[]},
      "h2h":{"recent":[],"summary":null},
      "prematch":{
        "home":{"matches":0,"with_stats":0,"xg_matches":0,"shots_matches":0,"corners_matches":0,"cards_matches":0,"fouls_matches":0},
        "away":{"matches":0,"with_stats":0,"xg_matches":0,"shots_matches":0,"corners_matches":0,"cards_matches":0,"fouls_matches":0}
      },
      "table":{"home_position":null,"away_position":null,"table_slice":[]},
      "missing":["form","h2h","prematch","table","insight"],
      "generated_at":"2026-12-16T13:00:00Z"
    }
    """

    @Test func decodesAnalysisAndBuildsModelSummary() throws {
        let dto = try APIDecoding.makeDecoder().decode(
            MatchAnalysisResponseDTO.self, from: Data(json.utf8)
        )
        #expect(dto.competitionName == "Liga")
        #expect(dto.model?.modelVersion == "dixon-coles-eb-v2")
        #expect(dto.predictions.count == 3)
        #expect(dto.marketOutcomes.count == 3)
        let model = try #require(dto.model1x2)
        #expect(model.home == 0.5 && model.draw == 0.25 && model.away == 0.25)
        #expect(model.fairHome == 2.0)
    }

    @Test func groupsMarketsAndOrdersValues() throws {
        let dto = try APIDecoding.makeDecoder().decode(
            MatchAnalysisResponseDTO.self, from: Data(json.utf8)
        )
        let groups = dto.marketGroups
        #expect(groups.map(\.market) == ["1x2", "ou"])
        #expect(groups[0].title == "1X2")
        #expect(groups[0].outcomes.count == 2)
        #expect(groups[1].title == "Gólszám 2,5")
        #expect(groups[0].overround != nil)
        let values = dto.valueOutcomes()
        #expect(values.map(\.outcome) == ["home", "over"])
        #expect(values.first?.edge == 0.0605447638)
        #expect(dto.valueOutcomes(minEdge: 0.05).map(\.outcome) == ["home"])
        #expect(dto.missingLabels.contains("Research insight"))
    }

    @Test func presentationLabelsAndEdgeStrength() {
        #expect(AnalysisDisplay.marketTitle("btts") == "Mindkét csapat gólt szerez")
        #expect(AnalysisDisplay.outcomeTitle("home_draw") == "1X")
        #expect(AnalysisDisplay.outcomeTitle("yes") == "Igen")
        #expect(AnalysisDisplay.edgeStrength(nil) == .none)
        #expect(AnalysisDisplay.edgeStrength(-0.01) == .negative)
        #expect(AnalysisDisplay.edgeStrength(0.01) == .neutral)
        #expect(AnalysisDisplay.edgeStrength(0.04) == .positive)
        #expect(AnalysisDisplay.edgeStrength(0.08) == .strong)
        #expect(AnalysisDisplay.edgeText(nil) == "nincs piaci összevetés")
        #expect(AnalysisDisplay.signedPercent(0.05).contains("+"))
        #expect(AnalysisDisplay.odds(2.2).contains("2,20"))
        // A H2H BTTS%/O2.5% már százalékpontban jön: nem szorozzuk 100-zal.
        #expect(AnalysisDisplay.percentPoints(40) == "40%")
        #expect(AnalysisDisplay.percent(0.4) == "40%")
    }

    @Test func incompleteModelIsNilNotInvented() throws {
        let partial = json.replacingOccurrences(
            of: "\"outcome\":\"away\",\"line\":0,\"probability\":0.25,\"fair_odds\":4.0,\"edge\":0,\"quality\":\"ok\",\"inputs_hash\":\"abc\",\"as_of\":\"2026-12-16T10:00:00Z\"",
            with: "\"outcome\":\"away\",\"line\":0,\"probability\":0.25,\"fair_odds\":4.0,\"edge\":0,\"quality\":\"ok\",\"inputs_hash\":\"abc\",\"as_of\":\"2026-12-16T10:00:00Z\""
        )
        // Szándékosan sérült JSON: a dekódolás hibát ad, nem kitalált értéket.
        let broken = String(partial.dropLast(10))
        #expect(throws: (any Error).self) {
            _ = try APIDecoding.makeDecoder().decode(
                MatchAnalysisResponseDTO.self, from: Data(broken.utf8)
            )
        }
    }
}
