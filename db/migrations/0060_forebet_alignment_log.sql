-- Forebet-adatok illeszkedésének naplózása és automatikus ellenőrzése
-- (2026-12-25): napi pillanatkép a forebet forrás-rekordok illeszkedéséről
-- (van-e kanonikus match-ref, match_insight.forebet, függő csapat-review,
-- lemondott/date_only sor), valamint az `ops.issue` kódbővítése a
-- `forebet_alignment` jellel (és a hiányzó `result_status_conflict` pótlása,
-- amelyet a domain és a detektor már használ).
--
-- Visszaállítás: DROP TABLE IF EXISTS ops.forebet_alignment_log; az
-- issue_code_check visszaállítása az eredeti 8 elemű listára; a 0060-es
-- migrációs sor törlése.

CREATE TABLE IF NOT EXISTS ops.forebet_alignment_log (
    captured_day DATE NOT NULL DEFAULT ((now() AT TIME ZONE 'UTC')::date),
    source_entity_id TEXT NOT NULL,
    canonical_match_id UUID,
    kickoff_at TIMESTAMPTZ,
    kickoff_precision TEXT,
    match_status TEXT,
    insight_present BOOLEAN NOT NULL DEFAULT false,
    pending_team_reviews INTEGER NOT NULL DEFAULT 0,
    problems TEXT[] NOT NULL DEFAULT '{}',
    detail JSONB NOT NULL DEFAULT '{}'::jsonb,
    first_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (captured_day, source_entity_id)
);

CREATE INDEX IF NOT EXISTS idx_forebet_alignment_match
    ON ops.forebet_alignment_log (canonical_match_id);

CREATE INDEX IF NOT EXISTS idx_forebet_alignment_problems
    ON ops.forebet_alignment_log (captured_day)
    WHERE cardinality(problems) > 0;

ALTER TABLE ops.issue DROP CONSTRAINT IF EXISTS issue_code_check;
ALTER TABLE ops.issue ADD CONSTRAINT issue_code_check CHECK (
    code = ANY (ARRAY[
        'missing_logo',
        'missing_odds',
        'open_past',
        'duplicate_suspect',
        'identity_review',
        'stale_status',
        'missing_result',
        'source_conflict',
        'result_status_conflict',
        'forebet_alignment'
    ])
);
