-- 2026-12-19 — Real Sociedad 2 forrásnév reviewed alias a Real Sociedad B entitáson
-- (a tipplap által küldött senior kontextussal).
--
-- PROBLÉMA
--   A tipplap `real-sociedad-2` team_identity payloadja
--   branch=senior/gender=male/age_group=senior/ES kontextust küld. A kanonikus
--   Real Sociedad B (ce073baf-489b-4de6-83be-ffa824be84ad) szándékosan
--   branch=reserve (S48/S49), ezért a linker S318-as ref-őre kihagyja az aktív
--   tipplap refet, majd a név+kontextus lépés nem talál reviewed aliast
--   (a meglévő "Real Sociedad 2" alias branch=reserve kontextusú) és minden
--   napi ingestkor újra megnyitja a review-sort.
--
-- JAVÍTÁS
--   Felvesszük a hiányzó kontextus-változatot: "Real Sociedad 2"
--   ES/male/senior/senior reviewed aliasként a Real Sociedad B entitásra.
--   Így a 3. lépés (reviewed alias + kontextus) pontosan 1 entitásra old fel,
--   entitás-létrehozás és fuzzy merge nélkül. A reserve kontextusú alias-sor
--   változatlanul megmarad.
--   A pending review-sort ezután dokumentált indoklással elutasítjuk (a
--   kontextus-eltérés miatt az approve ContextConflict lenne).
--
-- Policy: real-sociedad-2-alias-2026-12-19
BEGIN;
SET LOCAL search_path = public, core, ops, identity;

DO $$
DECLARE
    n int;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM core.entity e JOIN core.team t ON t.entity_id = e.id
         WHERE e.id = 'ce073baf-489b-4de6-83be-ffa824be84ad'::uuid
           AND e.merged_into_id IS NULL
           AND t.gender = 'male' AND t.age_group = 'senior' AND t.branch = 'reserve'
           AND t.country_id = (SELECT id FROM core.country WHERE code = 'ES')
    ) THEN
        RAISE EXCEPTION 'előfeltétel: a Real Sociedad B entitás kontextusa nem ES/male/senior/reserve';
    END IF;
    IF EXISTS (
        SELECT 1 FROM identity.alias a
         WHERE a.entity_id = 'ce073baf-489b-4de6-83be-ffa824be84ad'::uuid
           AND a.alias = 'Real Sociedad 2'
           AND a.country_code = 'ES' AND a.gender = 'male'
           AND a.age_group = 'senior' AND a.branch = 'senior'
    ) THEN
        RAISE EXCEPTION 'előfeltétel: a Real Sociedad 2 (senior) alias már létezik';
    END IF;
END $$;

INSERT INTO identity.alias
       (id, entity_id, alias, lang, country_code, gender, age_group, branch,
        status, method, reviewed_by, reviewed_at)
VALUES (gen_random_uuid(), 'ce073baf-489b-4de6-83be-ffa824be84ad'::uuid,
        'Real Sociedad 2', 'en', 'ES', 'male', 'senior', 'senior',
        'reviewed', 'manual_review', 'alias-review-2026-12-19', now());

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_alias_add', 'entity',
       'ce073baf-489b-4de6-83be-ffa824be84ad'::uuid,
       jsonb_build_object(
         'policy', 'real-sociedad-2-alias-2026-12-19',
         'batch', 'alias-review-2026-12-19',
         'alias', 'Real Sociedad 2',
         'entity', 'Real Sociedad B',
         'scope', jsonb_build_object(
           'country_code', 'ES', 'gender', 'male',
           'age_group', 'senior', 'branch', 'senior'),
         'reason', 'a tipplap real-sociedad-2 payload branch=senior; a kanonikus Real Sociedad B branch=reserve (S48/S49); hiányzó senior kontextusú reviewed alias pótlása, hogy az S318-refőr után a név+kontextus lépés egzaktan feloldjon',
         'review_queue_id', '01a28d22-d98c-752d-b10c-ec858d18acb1'
       );

COMMIT;
