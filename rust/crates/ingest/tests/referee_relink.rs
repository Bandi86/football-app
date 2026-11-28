//! Regressziós teszt: bíró-újra-linkelés pontos egyezés, nincs fuzzy/kitalálás.
//! Nem ír DB-t; a matching tiszta.

use football_ingest::referee_relink::{
    MatchRelinkInput, RelinkOutcome, ReviewedAliasIndex, ReviewedRefereeAlias, classify_match,
    dry_run,
};

fn alias(entity: &str, name: &str) -> ReviewedRefereeAlias {
    ReviewedRefereeAlias {
        entity_id: entity.into(),
        alias: name.into(),
    }
}

fn input(match_id: &str, names: &[&str], current: Option<&str>) -> MatchRelinkInput {
    MatchRelinkInput {
        match_id: match_id.into(),
        official_names: names.iter().map(|s| s.to_string()).collect(),
        current_referee_entity_id: current.map(str::to_string),
    }
}

fn index() -> ReviewedAliasIndex {
    // reviewed+import referee aliases (a hívó szűri status/method/kind).
    ReviewedAliasIndex::from_aliases([
        &alias("ref-daniel-quintero", "Daniel Quintero Huitrón"),
        &alias("ref-daniel-quintero", "Daniel Quintero Huitron"), // ugyanaz az entitás
        &alias("ref-anthony-taylor", "Anthony Taylor"),
        // két reviewed alias, két KÜLÖN entitásra, ugyanazzal a foldolt kulcsszóval → ambiguous
        &alias("ref-michael-olsen", "Michael Olsen"),
        &alias("ref-michael-olsen-2", "Michael Olsen"),
    ])
}

#[test]
fn exact_fold_match_single_entity_links() {
    let idx = index();
    // kis-/nagybetű + ékezet eltérés, pontos teljes név egyezés.
    let out = classify_match(&input("m1", &["daniel quintero huitron"], None), &idx);
    assert_eq!(
        out,
        RelinkOutcome::Link {
            entity_id: "ref-daniel-quintero".into()
        }
    );
    assert!(out.would_write_referee_entity_id());
    assert!(!out.opens_pending_review());
}

#[test]
fn multiple_official_names_same_single_entity_links() {
    let idx = index();
    // két névforma (két forrás), de egy entitás → pontosan egy.
    let out = classify_match(
        &input(
            "m1",
            &["Daniel Quintero Huitrón", "daniel quintero huitron"],
            None,
        ),
        &idx,
    );
    assert_eq!(
        out,
        RelinkOutcome::Link {
            entity_id: "ref-daniel-quintero".into()
        }
    );
}

#[test]
fn matching_official_plus_unknown_name_still_single_entity() {
    let idx = index();
    let out = classify_match(
        &input("m1", &["Anthony Taylor", "A. Taylor (unknown)"], None),
        &idx,
    );
    assert_eq!(
        out,
        RelinkOutcome::Link {
            entity_id: "ref-anthony-taylor".into()
        }
    );
}

#[test]
fn no_fuzzy_match_partial_name_is_no_match() {
    let idx = index();
    // részleges/prefix nem elég → no-match → NULL + review; nem kitalált egyezés.
    let out = classify_match(&input("m1", &["Anthony"], None), &idx);
    assert_eq!(out, RelinkOutcome::NoMatch);
    assert!(!out.would_write_referee_entity_id());
    assert!(out.opens_pending_review());
    // közeli, de nem pontos (pl. extra token) → no-match.
    assert_eq!(
        classify_match(&input("m1", &["Anthony Taylor Jr"], None), &idx),
        RelinkOutcome::NoMatch
    );
}

#[test]
fn ambiguous_multi_entity_nulls_and_reviews() {
    let idx = index();
    let out = classify_match(&input("m1", &["Michael Olsen"], None), &idx);
    match &out {
        RelinkOutcome::Ambiguous { candidates } => {
            assert_eq!(
                candidates.as_slice(),
                [
                    "ref-michael-olsen".to_string(),
                    "ref-michael-olsen-2".to_string()
                ]
            );
        }
        other => panic!("ambiguous expected, got {other:?}"),
    }
    assert!(out.opens_pending_review());
    assert!(!out.would_write_referee_entity_id());
}

#[test]
fn no_match_nulls_and_reviews() {
    let idx = index();
    let out = classify_match(&input("m1", &["Nobody Known"], None), &idx);
    assert_eq!(out, RelinkOutcome::NoMatch);
    assert!(out.opens_pending_review());
}

#[test]
fn no_match_official_evidence_is_no_evidence_not_review_here() {
    let idx = index();
    let out = classify_match(&input("m1", &[], None), &idx);
    assert_eq!(out, RelinkOutcome::NoEvidence);
    assert!(!out.opens_pending_review());
    let out2 = classify_match(&input("m1", &["", "   "], None), &idx);
    assert_eq!(out2, RelinkOutcome::NoEvidence);
}

#[test]
fn already_linked_same_entity_unchanged() {
    let idx = index();
    let out = classify_match(
        &input("m1", &["Anthony Taylor"], Some("ref-anthony-taylor")),
        &idx,
    );
    assert_eq!(
        out,
        RelinkOutcome::AlreadyLinked {
            entity_id: "ref-anthony-taylor".into()
        }
    );
    assert!(!out.would_write_referee_entity_id());
    assert!(!out.opens_pending_review());
}

#[test]
fn currently_linked_but_matches_other_entity_is_conflict_not_write() {
    let idx = index();
    let out = classify_match(
        &input("m1", &["Anthony Taylor"], Some("ref-someone-else")),
        &idx,
    );
    match &out {
        RelinkOutcome::Conflict { current, matched } => {
            assert_eq!(current, "ref-someone-else");
            assert_eq!(matched, "ref-anthony-taylor");
        }
        other => panic!("conflict expected, got {other:?}"),
    }
    // NEM ír; pending review.
    assert!(!out.would_write_referee_entity_id());
    assert!(out.opens_pending_review());
}

#[test]
fn match_official_names_are_not_mutated_we_only_decide_entity_id() {
    let idx = index();
    let inp = input("m1", &["Anthony Taylor"], None);
    let before = inp.clone();
    let _ = classify_match(&inp, &idx);
    assert_eq!(inp, before); // bemenet változatlan
}

#[test]
fn dry_run_counters_and_zero_writes() {
    let idx = index();
    let inputs = vec![
        input("m1", &["Anthony Taylor"], None), // exactly_one
        input("m2", &["Anthony Taylor"], Some("ref-anthony-taylor")), // already_linked
        input("m3", &["Anthony Taylor"], Some("ref-x")), // conflict
        input("m4", &["Michael Olsen"], None),  // ambiguous
        input("m5", &["Nobody Known"], None),   // no_match
        input("m6", &[], None),                 // no_evidence
    ];
    let r = dry_run(&inputs, &idx);
    assert_eq!(r.candidates_seen, 6);
    assert_eq!(r.exactly_one_entity, 1);
    assert_eq!(r.already_linked, 1);
    assert_eq!(r.conflict_current_vs_matched, 1);
    assert_eq!(r.ambiguous_multi_entity, 1);
    assert_eq!(r.no_match, 1);
    assert_eq!(r.no_evidence, 1);
    assert_eq!(r.pending_review_would_open, 3); // ambiguous + no_match + conflict
    assert_eq!(r.changed_referee_entity_id_rows, 0); // nem írtunk
}

#[test]
fn deterministic() {
    let idx = index();
    let inputs = vec![
        input("m1", &["Anthony Taylor"], None),
        input("m2", &["Michael Olsen"], None),
    ];
    assert_eq!(dry_run(&inputs, &idx), dry_run(&inputs, &idx));
}
