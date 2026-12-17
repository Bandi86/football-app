-- Visszaállás: 2026-12-17 v1 manifest logó import
BEGIN;
DELETE FROM ops.asset
 WHERE (source = 'v1-megapack' AND attribution LIKE 'v1 megapack/assets manifest (%')
    OR (source = 'v1-league-manifest' AND attribution LIKE 'v1 league manifest (%');
DELETE FROM ops.audit_event WHERE action='logo_import_manifest' AND detail->>'policy'='v1-manifest-logos-2026-12-17';
COMMIT;
