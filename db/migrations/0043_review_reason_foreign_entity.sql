-- 0043 — S259: új identity-review ok engedélyezése.
-- A linker force_review ága `foreign_entity_in_domestic_context` okkal nyit
-- review-sort, de az 0005_identity_layer.sql check-korlátja csak az 5 régi
-- okot engedi. Emiatt a review-upsert megszegte a korlátot és a 2026-12-01-i
-- research/day jobok (Mjällby, Guadalajara, Sablé FC) failed állapotba kerültek.
-- Visszaállítás: az 5 elemű korlát visszaállítása az 0005-ös definíció szerint.

BEGIN;

ALTER TABLE identity.review_queue
    DROP CONSTRAINT IF EXISTS review_queue_reason_check;

ALTER TABLE identity.review_queue
    ADD CONSTRAINT review_queue_reason_check
    CHECK (reason IN (
        'no_exact_match',
        'multiple_candidates',
        'alias_conflict',
        'fuzzy_candidate',
        'name_mismatch',
        'foreign_entity_in_domestic_context'
    ));

COMMIT;
