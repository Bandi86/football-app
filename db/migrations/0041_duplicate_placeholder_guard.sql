-- S228: az S216 által tudatosan leállított date_only placeholder
-- meccsek tartós védelme. A forrás későbbi `canceled -> postponed`
-- korrekciója (S90) ugyanis visszaélesztette a duplikátumot, és a napi
-- integritás újra PIROS lett. A jelző csak a S216 által érintett sorokra
-- kerül true értékre; a sima forrásjavítás útja változatlan marad.
--
-- Visszaállás: az oszlop elhagyása (a rajta lévő adat elveszik, de a
-- kanonikus meccsadatok és a státuszok nem változnak).

BEGIN;

ALTER TABLE core.match
    ADD COLUMN IF NOT EXISTS duplicate_placeholder BOOLEAN NOT NULL DEFAULT FALSE;

COMMIT;
