-- Állapot–eredmény invariáns szabály (2026-11-30-i mérés nyomán: 23 törölt
-- meccs rögzített góllal, 1 jövőbeli kezdésű `finished`). Új verifikációs
-- szabály: a lezárt státusz és a rögzített eredmény csak együtt érvényes.
INSERT INTO ops.validation_rule (id, rule_key, version, default_severity, active, description)
VALUES (
    gen_random_uuid(),
    'RESULT_STATUS_INVARIANT',
    '1.0',
    'blocker',
    true,
    'A meccs állapota és a rögzített eredmény konzisztens: lezárt meccs nem kezdődik a jövőben, nem lezárt meccshez nincs eredmény.'
)
ON CONFLICT (rule_key) DO NOTHING;
