# Logoimport idempotencia (2026-12-15)

A scripts/import-luukhopman-logos.py eddig minden csapatra keresett logót, még
akkor is, ha a csapatnak már volt bármely forrásból team-logo assetje. Ez
ismételt futásnál párhuzamos URL-referenciákat hozhatott volna létre.

## Változás

- A SQL-csapatlista csak azokat a csapatokat adja vissza, amelyeknek nincs
  még team-logo assetje (ops.asset entity_kind='team', kind='logo').
- Az INSERT konfliktuskezelés explicit a
  (entity_kind, entity_id, kind, url) egyedi kulcsra van kötve.

## Ellenőrzés

- python3 -m py_compile scripts/import-luukhopman-logos.py: sikeres.
- python3 scripts/import-luukhopman-logos.py --dry-run: repó fájlok 396,
  jelölt 224, többértelmű kihagyva 35 (a meglévő logóval rendelkező csapatok
  kiszűrve).
- Az import **nem lett alkalmazva**: a másodlagos fuzzy illesztés még
  tartalmazhat téves találatot (pl. Léchelles → Lech, CF Gandía → izraeli
  liga). A következő döntési pont a fuzzy szűrés szigorítása vagy csak
  egzakt név-egyezés engedélyezése.

## Visszaállítás

- A script módosítása visszafordítható a fájl korábbi verziójára; adat nem
  változott.

## Kapcsolódó megfigyelés

A forrás-oldali team source_entity_id-k nemi ütközései több forrásban is
megvannak (team_identity megfigyelések azonos natural_key alatt eltérő
genderrel): research 282, tipplap 77, soccerway 1. Ez a következő szelet
jelöltje (különösen a férfi/női azonos csapat-slugok).
