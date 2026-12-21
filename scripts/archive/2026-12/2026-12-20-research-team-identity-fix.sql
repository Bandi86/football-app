-- 2026-12-20 — Research identitas javitasok: libiai Al Hilal / Al Ittihad,
-- egyiptomi Al Ittihad, Charlotte 49ers, Kolos II es Coton Sport atkotese.
-- Policy: research-team-identity-fix-2026-12-20
--
-- HATTER
--   * A research fixture_seed refek nelkul a libiai Al Hilal (livescore:236301)
--     es Al Ittihad (livescore:203309) nevek a szaudi Al Hilal / Al Ittihad
--     entitasokra oldodtak; mindket libiai klub uj, orszaghoz kotott entitas.
--   * Az egyiptomi Premier League Al Ittihad (livescore:4165) sorai a szaudi
--     Al Ittihadra kerultek; a helyes entitas az Al-Ittihad Alexandria (EG).
--   * A NCAAM Soccer Charlotte (espn:5628) ugyanarra a Charlotte entitasra
--     kerult, mint az MLS Charlotte FC (fm:1323940); uj Charlotte 49ers (US)
--     entitas es a 20 NCAAM meccs atkotese.
--   * Persha Liga Kolos Kovalivka–Viktoriya Sumy (v1 date_only): valojaban a
--     tartalek Kolos Kovalivka II.
--   * Elite 1 Panthere–Coton Sport sor: a livescore:1906827 Panthere–Gazelle
--     3-2 valodi meccse; a Coton Sportos 1906856 scheduled fantom megfigyeles
--     nem valodi fixture, ezert a provenance sorai archivalva torlodnek.
--
-- HATOKOR
--   3 uj core.entity + core.team (Al Hilal Benghazi, Al Ittihad Tripoli,
--   Charlotte 49ers), 2 uj research team-ref, 1 ref atkotese (espn:5628),
--   34 core.match csapat-oldal atkotese, Coton 35 provenance sor archivalt
--   torlese, ops.audit_event sorok (old_row masolattal).
--
-- FUTTATAS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fajl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fajl> (ir)
-- VISSZAALLITAS
--   scripts/archive/2026-12/rollback-2026-12-20-research-team-identity-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE new_team (
  entity_id uuid PRIMARY KEY, team_id uuid NOT NULL, canonical_name text NOT NULL,
  country_code text NOT NULL, source_entity_id text NOT NULL,
  evidence_observation_id uuid NOT NULL, note text NOT NULL
) ON COMMIT DROP;
INSERT INTO new_team VALUES
  ('493e7d62-0285-456c-8749-7f80eb35c384'::uuid, '493e7d62-0285-456c-8749-7f80eb35c384'::uuid, 'Al Hilal Benghazi', 'LY', 'livescore:236301', '01a201f4-6ecc-7148-90e3-2f75310ec5ea'::uuid, 'Libyan Premier League Al Hilal (livescore:236301) uj LY entitas; a szaudi Al Hilal (fm:2529) kulon klub'),
  ('ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, 'ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, 'Al Ittihad Tripoli', 'LY', 'livescore:203309', '01a2076a-c631-77ad-9bb1-2fa946b44f21'::uuid, 'Libyan Premier League Al Ittihad (livescore:203309) uj LY entitas; a szaudi Al Ittihad (fm:8577) es az egyiptomi Al-Ittihad Alexandria kulon klub'),
  ('79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'Charlotte 49ers', 'US', 'espn:5628', '01a1f9ee-0dde-7261-a971-2d654b28017c'::uuid, 'NCAA Charlotte 49ers (espn:5628) uj US egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas');

CREATE TEMP TABLE relink (
  match_id uuid PRIMARY KEY, old_home_team_id uuid NOT NULL, old_away_team_id uuid NOT NULL,
  new_home_team_id uuid NOT NULL, new_away_team_id uuid NOT NULL, note text NOT NULL
) ON COMMIT DROP;
INSERT INTO relink VALUES
  ('01a201f5-58d6-715a-8a22-834452ee2905'::uuid, '01a201f5-58ca-76ab-be51-b9a840fbd0e1'::uuid, '01a1fc04-e78a-7008-b702-a3add14417b0'::uuid, '01a201f5-58ca-76ab-be51-b9a840fbd0e1'::uuid, '493e7d62-0285-456c-8749-7f80eb35c384'::uuid, 'Libyan Premier League Al Hilal (livescore:236301) -> uj Al Hilal Benghazi (LY) entitas; a szaudi Al Hilal teves linkjenek javitasa'),
  ('01a21bb4-7cc5-71ff-943b-b9df6f9e6492'::uuid, '01a1fc04-e78a-7008-b702-a3add14417b0'::uuid, '01a1fa06-73e6-7254-bb63-178b0dbe6f11'::uuid, '493e7d62-0285-456c-8749-7f80eb35c384'::uuid, '01a1fa06-73e6-7254-bb63-178b0dbe6f11'::uuid, 'Libyan Premier League Al Hilal (livescore:236301) -> uj Al Hilal Benghazi (LY) entitas; a szaudi Al Hilal teves linkjenek javitasa'),
  ('01a244e7-e687-725b-8d39-5f98074e4687'::uuid, '01a2076b-0157-73d3-a120-6e5db263f5da'::uuid, '01a1fc04-e78a-7008-b702-a3add14417b0'::uuid, '01a2076b-0157-73d3-a120-6e5db263f5da'::uuid, '493e7d62-0285-456c-8749-7f80eb35c384'::uuid, 'Libyan Premier League Al Hilal (livescore:236301) -> uj Al Hilal Benghazi (LY) entitas; a szaudi Al Hilal teves linkjenek javitasa'),
  ('01a263cc-9e92-777e-af1a-4a1412bdb236'::uuid, '01a1fc04-e78a-7008-b702-a3add14417b0'::uuid, '01a1fa06-73a5-70e6-991c-116722e2e12b'::uuid, '493e7d62-0285-456c-8749-7f80eb35c384'::uuid, '01a1fa06-73a5-70e6-991c-116722e2e12b'::uuid, 'Libyan Premier League Al Hilal (livescore:236301) -> uj Al Hilal Benghazi (LY) entitas; a szaudi Al Hilal teves linkjenek javitasa'),
  ('01a287d9-957f-72ee-9212-96b74d6700d7'::uuid, '01a2076b-02d5-726d-8ae2-73fb765019b1'::uuid, '01a1fc04-e78a-7008-b702-a3add14417b0'::uuid, '01a2076b-02d5-726d-8ae2-73fb765019b1'::uuid, '493e7d62-0285-456c-8749-7f80eb35c384'::uuid, 'Libyan Premier League Al Hilal (livescore:236301) -> uj Al Hilal Benghazi (LY) entitas; a szaudi Al Hilal teves linkjenek javitasa'),
  ('01a2076a-ffc3-73fd-8a58-9a614cafa36a'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a2076a-fe8f-704d-80f8-ec3d949843a6'::uuid, 'ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, '01a2076a-fe8f-704d-80f8-ec3d949843a6'::uuid, 'Libyan Premier League Al Ittihad (livescore:203309) -> uj Al Ittihad Tripoli (LY) entitas; a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a220db-2e39-75fd-9f78-126db032fbce'::uuid, '01a201f5-52eb-77b5-80de-d5b0e9269df3'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a201f5-52eb-77b5-80de-d5b0e9269df3'::uuid, 'ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, 'Libyan Premier League Al Ittihad (livescore:203309) -> uj Al Ittihad Tripoli (LY) entitas; a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a23a9a-d3ce-70d9-a32b-b4af42ed56d9'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a2076a-fd89-71f8-953c-df93eeae854f'::uuid, 'ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, '01a2076a-fd89-71f8-953c-df93eeae854f'::uuid, 'Libyan Premier League Al Ittihad (livescore:203309) -> uj Al Ittihad Tripoli (LY) entitas; a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a268f5-cbe9-71cb-83f6-1b1afcb27336'::uuid, '01a1fa06-735d-741e-85b6-f918baa4c5d3'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a1fa06-735d-741e-85b6-f918baa4c5d3'::uuid, 'ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, 'Libyan Premier League Al Ittihad (livescore:203309) -> uj Al Ittihad Tripoli (LY) entitas; a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a287d9-90c2-74c0-8f58-cb11fe7edc44'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a1f9ee-3b07-71d4-85f0-a2857f5b9598'::uuid, 'ca1e685c-3d9e-4411-96a0-06289355ab1b'::uuid, '01a1f9ee-3b07-71d4-85f0-a2857f5b9598'::uuid, 'Libyan Premier League Al Ittihad (livescore:203309) -> uj Al Ittihad Tripoli (LY) entitas; a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a24b6c-a749-72c1-80d8-958fdab97fc4'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a23573-adf6-7234-b38f-382ca589dabe'::uuid, '01a1fb4c-dcdd-703d-be7e-9c676cc9bfbc'::uuid, '01a23573-adf6-7234-b38f-382ca589dabe'::uuid, 'Egyptian Premier League Al Ittihad (livescore:4165) -> Al-Ittihad Alexandria (EG); a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a24b6c-a904-773b-a2c6-19b75c42bc25'::uuid, '01a24b6b-c8ea-7092-a307-dec41340b455'::uuid, '01a1fc04-e7b9-7100-b11b-617f5d0d3118'::uuid, '01a24b6b-c8ea-7092-a307-dec41340b455'::uuid, '01a1fb4c-dcdd-703d-be7e-9c676cc9bfbc'::uuid, 'Egyptian Premier League Al Ittihad (livescore:4165) -> Al-Ittihad Alexandria (EG); a szaudi Al Ittihad teves linkjenek javitasa'),
  ('01a1f9ee-1abc-71f3-b9a8-429a683837bb'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1f9ee-19d8-77fd-a666-7fcab43779e0'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a1f9ee-19d8-77fd-a666-7fcab43779e0'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a1fc04-d684-7154-8d7c-f24c8144a5da'::uuid, '01a1fc04-d542-7249-ae35-47c44843a997'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1fc04-d542-7249-ae35-47c44843a997'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a208e9-52ab-76da-953a-bbbd0c1f25a6'::uuid, '01a1f9ee-1995-74d1-8697-3049664d81ec'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1f9ee-1995-74d1-8697-3049664d81ec'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20c8f-f30a-70ce-8195-549755af1619'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20c8f-e727-72ab-965e-2ba5d44a55cd'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a20c8f-e727-72ab-965e-2ba5d44a55cd'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20ccc-af2c-745b-b00c-e0ff36a00d3f'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1f9ee-1995-74d1-8697-3049664d81ec'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a1f9ee-1995-74d1-8697-3049664d81ec'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20ced-f41b-7406-b56d-113f734e86b5'::uuid, '01a1f9ee-1887-70ab-bf58-c4856bda691a'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1f9ee-1887-70ab-bf58-c4856bda691a'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20d7f-0533-7694-9662-079dc4390b85'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20c8f-e727-72ab-965e-2ba5d44a55cd'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a20c8f-e727-72ab-965e-2ba5d44a55cd'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20dbc-5b68-7727-9a30-ddb6aa22c049'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20d21-4885-743c-b81c-7f82f9aeeffc'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a20d21-4885-743c-b81c-7f82f9aeeffc'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20ddd-443d-711e-808b-b09df27aada6'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20cc9-1ef1-736b-b3ab-5eda3ce3b82b'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a20cc9-1ef1-736b-b3ab-5eda3ce3b82b'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20df2-9e90-779c-8f57-0bd58c631449'::uuid, '01a20cc1-a9d1-72b4-a20b-66a215548fb5'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20cc1-a9d1-72b4-a20b-66a215548fb5'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a211f7-8b1a-75d9-afcf-e9ebf7de62db'::uuid, '01a20ccc-af27-76c1-b097-4af81b17b6a5'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20ccc-af27-76c1-b097-4af81b17b6a5'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a2120a-c088-7361-8be9-846b30ed4897'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20ccc-ae35-735d-ab04-bb7bcc2acfd8'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a20ccc-ae35-735d-ab04-bb7bcc2acfd8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a21234-dda0-7728-9484-1db9bd30a8fe'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20cc1-b7e1-70b5-a27a-876505311de8'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a20cc1-b7e1-70b5-a27a-876505311de8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a2124c-d8df-76ad-b8b5-450386873742'::uuid, '01a20c8f-eb16-7005-8a67-c7a8ef92c619'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a20c8f-eb16-7005-8a67-c7a8ef92c619'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a2127c-8115-76c2-b2ab-20e55731fc62'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1fc04-df10-72cc-8287-8b3fe31014ab'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a1fc04-df10-72cc-8287-8b3fe31014ab'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a212a1-e09f-77cc-8ba4-abe107421cec'::uuid, '01a1f9ee-193d-7041-82db-8cf9f5cc3642'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1f9ee-193d-7041-82db-8cf9f5cc3642'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a212b2-ee8f-76aa-a09c-ab23e17e4fd1'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a208f5-ba3a-73c5-9771-de15915ecf59'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a208f5-ba3a-73c5-9771-de15915ecf59'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a212cf-dfa8-766c-9d01-b70e51321bd1'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1fc04-d620-753c-8ea2-70f94785e468'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, '01a1fc04-d620-753c-8ea2-70f94785e468'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20d4f-2cef-7121-8699-2b21bfe70a92'::uuid, '01a1f9ee-1887-70ab-bf58-c4856bda691a'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a1f9ee-1887-70ab-bf58-c4856bda691a'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a20d25-d7f7-778b-a526-01375011bf55'::uuid, '01a208e0-5995-729a-8749-21061361fe08'::uuid, '01a1f9ee-18f9-721f-b702-48258525982c'::uuid, '01a208e0-5995-729a-8749-21061361fe08'::uuid, '79f0686b-3dec-40d3-a90a-6bd6e1848ca8'::uuid, 'NCAAM Soccer Charlotte (espn:5628) -> uj Charlotte 49ers (US) egyetemi csapat; az MLS Charlotte FC (fm:1323940) kulon entitas marad'),
  ('01a1f834-b2d5-764d-9fb4-66cc38887e4d'::uuid, '01a1f833-4d64-70ec-bea1-afc4864a2a33'::uuid, '01a1f833-4d22-72a3-912c-15cdf3b039cc'::uuid, '01a255d6-7784-7513-8d85-c2e5c4b22abe'::uuid, '01a1f833-4d22-72a3-912c-15cdf3b039cc'::uuid, 'Persha Liga 2026-11-21 Kolos Kovalivka II–Viktoriya Sumy: a date_only v1 sor hazai oldala a senior Kolos helyett a tartalek Kolos Kovalovka II entitasra'),
  ('01a23573-a9bc-77c1-b67b-2cba64262dd4'::uuid, '01a1fb4c-ff77-70a5-be96-434c2190d303'::uuid, '01a1fb4c-e0bd-76ce-87ee-ae3ff8a3c1d4'::uuid, '01a1fb4c-ff77-70a5-be96-434c2190d303'::uuid, '01a1fb4c-e045-7577-ae81-924279f1e18a'::uuid, 'Elite 1 2026-12-02 Panthere FC–Gazelle 3-2: a livescore:1906827 valodi parja Panthere–Gazelle; a Coton Sportra kotott sor javitasa (a 1906856 Panthere–Coton scheduled fantom sor nem valodi fixture)');

CREATE TEMP TABLE country_fix (
  team_id uuid PRIMARY KEY, new_country_code text NOT NULL, note text NOT NULL
) ON COMMIT DROP;
INSERT INTO country_fix VALUES
  ('01a1fdc9-8187-73c7-b877-f19614885e0e'::uuid, 'RO', 'Carpathians (Am.) = The Carpathians (ROU) UEFA Regions Cup amator regiocsapat; RO'),
  ('01a1fdc9-8193-7083-ba06-71b8248c7371'::uuid, 'PL', 'Dolnoslaski (Am.) = Dolnośląski (POL) UEFA Regions Cup amator regiocsapat; PL'),
  ('01a1fdc9-8190-73bc-bfe0-7ae71b711457'::uuid, 'TR', 'Istanbul B. (Am.) = Istanbul B. (TUR) UEFA Regions Cup amator regiocsapat; TR'),
  ('01a1fdc9-818c-720a-a55c-7eb9ff876983'::uuid, 'AZ', 'Zangazur (Am.) = Zangazur (AZE) UEFA Regions Cup amator regiocsapat; AZ'),
  ('01a1f823-968b-71eb-8748-71038fd279b9'::uuid, 'GB', 'Ipswich U21 = Ipswich Town U21 (GB) Premier League International Cup; GB'),
  ('01a1f823-968e-7129-a8c0-78348442c1d4'::uuid, 'PT', 'FC Porto U21 = FC Porto U21 (PT) Premier League International Cup; PT'),
  ('01a1f39f-a3e6-70b0-86f0-37968696e2dd'::uuid, 'VN', 'Ho Chi Minh = Ho Chi Minh City FC (VN) V-League; VN'),
  ('01a26999-594d-703b-bd1a-b2fd2e8f2c0d'::uuid, 'IR', 'Tractor Tabriz = Tractor SC Tabriz (IR) Persian Gulf Pro League; IR');

\echo '== UJ CSAPATOK =='
SELECT canonical_name, country_code, source_entity_id FROM new_team ORDER BY canonical_name;
\echo '== MECCS ATKOTESEK =='
SELECT r.match_id, m.home_team_id, r.old_home_team_id, r.new_home_team_id,
       m.away_team_id, r.old_away_team_id, r.new_away_team_id, r.note
  FROM relink r LEFT JOIN core.match m ON m.id = r.match_id ORDER BY r.match_id;
\echo '== ORSZAG JAVITASOK =='
SELECT t.name, t.country_id, c.team_id, c.new_country_code, c.note FROM country_fix c LEFT JOIN core.team t ON t.id=c.team_id ORDER BY c.new_country_code;

DO $$
DECLARE n integer; bad integer;
BEGIN
  SELECT count(*) INTO n FROM relink r JOIN core.match m ON m.id=r.match_id
   WHERE m.home_team_id=r.old_home_team_id AND m.away_team_id=r.old_away_team_id;
  IF n <> 34 THEN RAISE EXCEPTION 'elofeltetel: 34 relink cel helyett % (eltero allapot)', n; END IF;
  SELECT count(*) INTO n FROM core.match m JOIN relink r ON r.match_id=m.id WHERE m.id IS NULL;
  SELECT count(*) INTO bad FROM relink r LEFT JOIN core.match m ON m.id=r.match_id WHERE m.id IS NULL;
  IF bad <> 0 THEN RAISE EXCEPTION 'elofeltetel: % hianyzo meccs', bad; END IF;
  SELECT count(*) INTO n FROM country_fix c JOIN core.team t ON t.id=c.team_id WHERE t.country_id IS NULL;
  IF n <> 8 THEN RAISE EXCEPTION 'elofeltetel: 8 orszag nelkuli cel helyett %', n; END IF;
  IF EXISTS (SELECT 1 FROM identity.source_entity_ref r WHERE r.entity_kind='team' AND r.source_id=(SELECT id FROM ops.source WHERE code='research') AND r.source_entity_id IN ('livescore:236301','livescore:203309')) THEN
    RAISE EXCEPTION 'elofeltetel: libiai source ref mar letezik';
  END IF;
  IF (SELECT count(*) FROM identity.source_entity_ref r WHERE r.entity_kind='team' AND r.source_id=(SELECT id FROM ops.source WHERE code='research') AND r.source_entity_id='espn:5628' AND r.entity_id='01a1f9ee-18f9-721f-b702-48258525982c') <> 1 THEN
    RAISE EXCEPTION 'elofeltetel: espn:5628 ref nem a regi Charlotte entitasra mutat';
  END IF;
  IF (SELECT count(*) FROM fact.provenance p JOIN stage.observation o ON o.id=p.observation_id JOIN ops.source s ON s.id=o.source_id
       WHERE p.subject_kind='match' AND p.subject_id='01a23573-a9bc-77c1-b67b-2cba64262dd4'
         AND s.code='research' AND o.source_record_key='livescore:1906856') <> 35 THEN
    RAISE EXCEPTION 'elofeltetel: Coton fantom provenance sorok szama nem 35';
  END IF;
END $$;

\if :apply
-- 1) uj entitasok, csapatok, refek
INSERT INTO core.entity (id, kind, canonical_name, country_id)
SELECT entity_id, 'team', canonical_name, (SELECT id FROM core.country WHERE code = country_code) FROM new_team;

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
SELECT team_id, entity_id, (SELECT id FROM core.country WHERE code = country_code), canonical_name,
       'male', 'senior', 'senior', true FROM new_team;

INSERT INTO identity.source_entity_ref
  (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence, status, reviewed_by, evidence_observation_id, created_at)
SELECT gen_random_uuid(), (SELECT id FROM ops.source WHERE code='research'), 'team', source_entity_id, entity_id,
       'manual_review', 1.0, 'active', 'cli:2026-12-20-research-fix', evidence_observation_id, now()
  FROM new_team
 WHERE source_entity_id <> 'espn:5628';

UPDATE identity.source_entity_ref
   SET entity_id = (SELECT entity_id FROM new_team WHERE source_entity_id='espn:5628')
 WHERE entity_kind='team' AND source_id=(SELECT id FROM ops.source WHERE code='research') AND source_entity_id='espn:5628';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_create', 'team', n.entity_id,
       jsonb_build_object('policy','research-team-identity-fix-2026-12-20','canonical_name',n.canonical_name,'country_code',n.country_code,'source_entity_id',n.source_entity_id,'note',n.note), now()
  FROM new_team n;
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_link', 'source_entity_ref', r.id,
       jsonb_build_object('policy','research-team-identity-fix-2026-12-20','source_entity_id',r.source_entity_id,'entity_id',r.entity_id,'note','uj research team-ref'), now()
  FROM identity.source_entity_ref r JOIN new_team n ON n.entity_id=r.entity_id AND n.source_entity_id=r.source_entity_id
 WHERE r.reviewed_by='cli:2026-12-20-research-fix';
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_move', 'source_entity_ref', r.id,
       jsonb_build_object('policy','research-team-identity-fix-2026-12-20','source_entity_id','espn:5628','old_entity_id','01a1f9ee-18f9-721f-b702-48258525982c','new_entity_id',r.entity_id,'note','NCAAM Charlotte 49ers kulon entitas'), now()
  FROM identity.source_entity_ref r WHERE r.entity_kind='team' AND r.source_entity_id='espn:5628' AND r.source_id=(SELECT id FROM ops.source WHERE code='research');

-- 2) meccs atkotetesek
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', r.match_id,
       jsonb_build_object('policy','research-team-identity-fix-2026-12-20','note',r.note,
                          'old_home_team_id',r.old_home_team_id,'old_away_team_id',r.old_away_team_id,
                          'new_home_team_id',r.new_home_team_id,'new_away_team_id',r.new_away_team_id,
                          'old_row',to_jsonb(m)), now()
  FROM relink r JOIN core.match m ON m.id=r.match_id;
UPDATE core.match m
   SET home_team_id = r.new_home_team_id, away_team_id = r.new_away_team_id, updated_at = now()
  FROM relink r WHERE m.id = r.match_id;

-- 3) orszag javitasok
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_context_fix', 'team', c.team_id,
       jsonb_build_object('policy','research-team-identity-fix-2026-12-20','note',c.note,'old_row',to_jsonb(t)), now()
  FROM country_fix c JOIN core.team t ON t.id=c.team_id;
UPDATE core.team t
   SET country_id = (SELECT id FROM core.country WHERE code=c.new_country_code)
  FROM country_fix c WHERE t.id=c.team_id;

-- 4) Coton fantom 1906856 provenance archivalt torlese
CREATE TEMP TABLE old_coton_prov ON COMMIT DROP AS
SELECT p.* FROM fact.provenance p
  JOIN stage.observation o ON o.id=p.observation_id
  JOIN ops.source s ON s.id=o.source_id
 WHERE p.subject_kind='match' AND p.subject_id='01a23573-a9bc-77c1-b67b-2cba64262dd4'
   AND s.code='research' AND o.source_record_key='livescore:1906856';
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'provenance_unlink', 'match', '01a23573-a9bc-77c1-b67b-2cba64262dd4',
       jsonb_build_object('policy','research-team-identity-fix-2026-12-20',
                          'note','livescore:1906856 Panthere–Coton scheduled fantom megfigyeles; a valodi 2026-12-02-i meccs Panthere–Gazelle 3-2 (livescore:1906827)',
                          'removed_provenance',(SELECT jsonb_agg(to_jsonb(x)) FROM old_coton_prov x)), now();
DELETE FROM fact.provenance p
 USING old_coton_prov o
 WHERE p.subject_kind=o.subject_kind AND p.subject_id=o.subject_id
   AND p.field_key=o.field_key AND p.observation_id=o.observation_id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
