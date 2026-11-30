use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::verification::Finding;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MatchStatus {
    Scheduled,
    Confirmed,
    Live,
    Halftime,
    Finished,
    Postponed,
    Canceled,
    Abandoned,
    Awarded,
}

impl MatchStatus {
    pub fn requires_result(self) -> bool {
        matches!(self, Self::Finished | Self::Awarded)
    }

    /// A `core.match.status` oszlopában tárolt érték.
    pub fn as_db_str(self) -> &'static str {
        match self {
            Self::Scheduled => "scheduled",
            Self::Confirmed => "confirmed",
            Self::Live => "live",
            Self::Halftime => "halftime",
            Self::Finished => "finished",
            Self::Postponed => "postponed",
            Self::Canceled => "canceled",
            Self::Abandoned => "abandoned",
            Self::Awarded => "awarded",
        }
    }

    /// A DB-ből vagy kérésből érkező szöveges státusz feloldása.
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "scheduled" => Some(Self::Scheduled),
            "confirmed" => Some(Self::Confirmed),
            "live" => Some(Self::Live),
            "halftime" => Some(Self::Halftime),
            "finished" => Some(Self::Finished),
            "postponed" => Some(Self::Postponed),
            "canceled" => Some(Self::Canceled),
            "abandoned" => Some(Self::Abandoned),
            "awarded" => Some(Self::Awarded),
            _ => None,
        }
    }
}

/// A rögzített eredmény érvényessége (`core.match_result.validity`).
/// A `void` sor semmisített eredmény: a gólszámok megmaradhatnak benne, de
/// nem eredményként, csak adminisztratív nyomként. Az `abandoned` a
/// félbeszakadásig rögzített (nem végleges) állást jelöli.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum StoredResultValidity {
    #[default]
    Valid,
    Void,
    Awarded,
    Abandoned,
}

impl StoredResultValidity {
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "valid" => Some(Self::Valid),
            "void" => Some(Self::Void),
            "awarded" => Some(Self::Awarded),
            "abandoned" => Some(Self::Abandoned),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MatchResultSnapshot {
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub home_ht: Option<i16>,
    pub away_ht: Option<i16>,
    pub home_et: Option<i16>,
    pub away_et: Option<i16>,
    pub home_pens: Option<i16>,
    pub away_pens: Option<i16>,
    /// A sor érvényessége; `void`/`abandoned` mellett a gólszám nem eredmény.
    #[serde(default)]
    pub validity: StoredResultValidity,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MatchSnapshot {
    pub id: Uuid,
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub status: MatchStatus,
    pub result: Option<MatchResultSnapshot>,
}

/// A meccs jogerős végeredménye: hosszabbításnál az ET állás (a forrás
/// gyakran csak ezt közli, FT nélkül), egyébként a rendes játékidejű állás.
/// Tizenegyespárbajnál az ET állás a döntő (a tizenegyesek külön mező).
pub fn final_score(result: &MatchResultSnapshot) -> Option<(i16, i16)> {
    if let (Some(home), Some(away)) = (result.home_et, result.away_et) {
        Some((home, away))
    } else {
        result.home_ft.zip(result.away_ft)
    }
}

pub fn result_consistency_findings(snapshot: &MatchSnapshot) -> Vec<Finding> {
    let Some(result) = snapshot.result.as_ref() else {
        if snapshot.status.requires_result() {
            return vec![Finding::blocker(
                "MATCH_RESULT_REQUIRED",
                "result",
                "Lezárt meccshez hiányzik az érvényes eredmény.",
            )];
        }
        return vec![];
    };

    let mut findings = vec![];

    if snapshot.status.requires_result() && final_score(result).is_none() {
        findings.push(Finding::blocker(
            "MATCH_RESULT_REQUIRED",
            "result",
            "Lezárt meccshez hiányzik az érvényes eredmény (rendes játékidő vagy hosszabbítás).",
        ));
    }

    if let (Some(home_ht), Some(home_ft)) = (result.home_ht, result.home_ft)
        && home_ht > home_ft
    {
        findings.push(Finding::blocker(
            "HT_GREATER_THAN_FT",
            "home_ht",
            "A hazai félidőeredmény nem lehet nagyobb a rendes játékidejű eredménynél.",
        ));
    }

    if let (Some(away_ht), Some(away_ft)) = (result.away_ht, result.away_ft)
        && away_ht > away_ft
    {
        findings.push(Finding::blocker(
            "HT_GREATER_THAN_FT",
            "away_ht",
            "A vendég félidőeredmény nem lehet nagyobb a rendes játékidejű eredménynél.",
        ));
    }

    if (result.home_pens.is_some() || result.away_pens.is_some())
        && (result.home_et.is_none() || result.away_et.is_none())
    {
        findings.push(Finding::blocker(
            "PENS_WITHOUT_ET",
            "penalties",
            "Tizenegyeseredmény hosszabbítási eredmény nélkül nem értelmezhető.",
        ));
    }

    findings
}

/// Van-e bármilyen rögzített gólérték az eredmény-sorban (akár részleges).
/// Ez a `detect_day` SQL-jének a párja: nem a sor létezése számít, hanem hogy
/// tartalmaz-e gólszámot.
pub fn result_has_value(result: &MatchResultSnapshot) -> bool {
    result.home_ft.is_some()
        || result.away_ft.is_some()
        || result.home_ht.is_some()
        || result.away_ht.is_some()
        || result.home_et.is_some()
        || result.away_et.is_some()
        || result.home_pens.is_some()
        || result.away_pens.is_some()
}

/// A sor eredményként értelmezhető-e: van gólszám ÉS nem semmisített
/// (`void`) / félbeszakadt (`abandoned`) érvényességű. A `void` sor
/// gólszámai csak adminisztratív nyomok, nem eredmény.
pub fn result_is_claimed(result: &MatchResultSnapshot) -> bool {
    result_has_value(result)
        && !matches!(
            result.validity,
            StoredResultValidity::Void | StoredResultValidity::Abandoned
        )
}

/// Állapot–eredmény invariáns (`RESULT_STATUS_INVARIANT`): az eredmény és a
/// meccsállapot csak együtt értelmezhető. Két mért adathiba-osztály:
///
/// - lezárt (`finished`/`awarded`) meccs jövőbeli kezdéssel — a forrás korábban
///   lezárta, mint ahogy a naptár szerint elkezdődhetett volna;
/// - nem lezárt (`scheduled`/`confirmed`/`postponed`/`canceled`/`abandoned`)
///   meccshez rögzített **eredményként értelmezhető** sor — törölt vagy
///   elhalasztott meccs góljai.
///
/// Az élő (`live`/`halftime`) meccs részeredménye legitim; a `void` /
/// `abandoned` érvényességű sor (pl. félbeszakadt meccs megmaradt részeredménye)
/// szintén nem tüzel, mert az nem végleges eredmény. A lezárt státusz eredmény
/// nélkül a `result_consistency_findings` dolga.
pub fn result_status_findings(snapshot: &MatchSnapshot, now: DateTime<Utc>) -> Vec<Finding> {
    let mut findings = vec![];
    if snapshot.status.requires_result() && snapshot.kickoff_at > now {
        findings.push(Finding::blocker(
            "RESULT_STATUS_INVARIANT",
            "kickoff_at",
            "Lezárt meccs kezdési időpontja a jövőben van.",
        ));
    }
    if !snapshot.status.requires_result()
        && !matches!(snapshot.status, MatchStatus::Live | MatchStatus::Halftime)
        && snapshot.result.as_ref().is_some_and(result_is_claimed)
    {
        findings.push(Finding::blocker(
            "RESULT_STATUS_INVARIANT",
            "status",
            format!(
                "„{}” státuszú meccshez eredmény van rögzítve.",
                snapshot.status.as_db_str()
            ),
        ));
    }
    findings
}

#[cfg(test)]
mod tests {
    use super::*;

    fn snapshot(
        status: MatchStatus,
        kickoff_at: DateTime<Utc>,
        result: Option<(i16, i16)>,
    ) -> MatchSnapshot {
        MatchSnapshot {
            id: Uuid::nil(),
            home_team_id: Uuid::nil(),
            away_team_id: Uuid::nil(),
            kickoff_at,
            status,
            result: result.map(|(home, away)| MatchResultSnapshot {
                home_ft: Some(home),
                away_ft: Some(away),
                home_ht: None,
                away_ht: None,
                home_et: None,
                away_et: None,
                home_pens: None,
                away_pens: None,
                validity: StoredResultValidity::Valid,
            }),
        }
    }

    fn at(y: i32, m: u32, d: u32, h: u32) -> DateTime<Utc> {
        chrono::TimeZone::with_ymd_and_hms(&Utc, y, m, d, h, 0, 0).unwrap()
    }

    #[test]
    fn final_status_with_future_kickoff_is_blocker() {
        let s = snapshot(MatchStatus::Finished, at(2026, 11, 30, 20), None);
        let findings = result_status_findings(&s, at(2026, 11, 30, 9));
        assert!(
            findings
                .iter()
                .any(|f| f.rule_key == "RESULT_STATUS_INVARIANT"
                    && f.field == "kickoff_at"
                    && f.severity == crate::verification::Severity::Blocker)
        );
    }

    #[test]
    fn final_status_with_past_kickoff_is_clean() {
        let s = snapshot(MatchStatus::Finished, at(2026, 11, 29, 20), Some((1, 0)));
        assert!(result_status_findings(&s, at(2026, 11, 30, 9)).is_empty());
    }

    #[test]
    fn non_final_status_with_result_is_blocker() {
        let s = snapshot(MatchStatus::Canceled, at(2026, 11, 29, 20), Some((2, 1)));
        let findings = result_status_findings(&s, at(2026, 11, 30, 9));
        assert!(
            findings
                .iter()
                .any(|f| f.rule_key == "RESULT_STATUS_INVARIANT" && f.field == "status")
        );
    }

    #[test]
    fn non_final_status_without_result_is_clean() {
        for status in [
            MatchStatus::Scheduled,
            MatchStatus::Confirmed,
            MatchStatus::Postponed,
            MatchStatus::Canceled,
            MatchStatus::Abandoned,
        ] {
            let s = snapshot(status, at(2026, 11, 29, 20), None);
            assert!(
                result_status_findings(&s, at(2026, 11, 30, 9)).is_empty(),
                "{status:?}"
            );
        }
    }

    #[test]
    fn live_partial_result_is_legitimate() {
        for status in [MatchStatus::Live, MatchStatus::Halftime] {
            let s = snapshot(status, at(2026, 11, 30, 8), Some((1, 1)));
            assert!(
                result_status_findings(&s, at(2026, 11, 30, 9)).is_empty(),
                "{status:?}"
            );
        }
    }

    #[test]
    fn empty_result_row_does_not_trip_the_rule() {
        let s = MatchSnapshot {
            id: Uuid::nil(),
            home_team_id: Uuid::nil(),
            away_team_id: Uuid::nil(),
            kickoff_at: at(2026, 11, 29, 20),
            status: MatchStatus::Canceled,
            result: Some(MatchResultSnapshot {
                home_ft: None,
                away_ft: None,
                home_ht: None,
                away_ht: None,
                home_et: None,
                away_et: None,
                home_pens: None,
                away_pens: None,
                validity: StoredResultValidity::Valid,
            }),
        };
        assert!(result_status_findings(&s, at(2026, 11, 30, 9)).is_empty());
    }

    #[test]
    fn void_or_abandoned_validity_is_not_a_claimed_result() {
        use crate::match_state::StoredResultValidity;
        for validity in [StoredResultValidity::Void, StoredResultValidity::Abandoned] {
            let s = MatchSnapshot {
                id: Uuid::nil(),
                home_team_id: Uuid::nil(),
                away_team_id: Uuid::nil(),
                kickoff_at: at(2026, 11, 29, 20),
                status: MatchStatus::Canceled,
                result: Some(MatchResultSnapshot {
                    home_ft: Some(1),
                    away_ft: Some(1),
                    home_ht: Some(1),
                    away_ht: Some(0),
                    home_et: None,
                    away_et: None,
                    home_pens: None,
                    away_pens: None,
                    validity,
                }),
            };
            assert!(
                result_status_findings(&s, at(2026, 11, 30, 9)).is_empty(),
                "{validity:?}: a semmisített/félbeszakadt sor nem eredmény"
            );
        }
    }

    #[test]
    fn awarded_validity_on_a_canceled_match_is_still_a_conflict() {
        use crate::match_state::StoredResultValidity;
        let s = MatchSnapshot {
            id: Uuid::nil(),
            home_team_id: Uuid::nil(),
            away_team_id: Uuid::nil(),
            kickoff_at: at(2026, 11, 29, 20),
            status: MatchStatus::Canceled,
            result: Some(MatchResultSnapshot {
                home_ft: Some(3),
                away_ft: Some(0),
                home_ht: None,
                away_ht: None,
                home_et: None,
                away_et: None,
                home_pens: None,
                away_pens: None,
                validity: StoredResultValidity::Awarded,
            }),
        };
        assert!(!result_status_findings(&s, at(2026, 11, 30, 9)).is_empty());
    }
}
