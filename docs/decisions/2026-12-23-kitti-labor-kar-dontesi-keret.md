# Döntés: Kitti Labor kar-döntési keret (2026-12-23)

Státusz: jóváhagyott keret (a felhasználó kérésére bevezetve).

## Szabály

Egy kar verdiktjét a legutóbbi `all` (minden piac együtt) futás adja,
`kittybot::lab::arm_verdict`:

| Feltétel | Verdikt | Jelentés |
|---|---|---|
| `bets < 200` | `figyeld` (Review) | kevés minta, a ROI CI-je nem dönt |
| 95% CI felső határa < 0 | `nyugdíjazd` (Retire) | legalább 200 láb és a 0 feletti hozam kizárva |
| 95% CI alsó határa > 0 | `tartsd` (Keep) | a 0 alatti hozam kizárva |
| egyébként (CI tartalmazza a 0-t) | `figyeld` (Review) | még nincs döntés |

A hiányzó CI (`NULL` a DB-ben, 2 láb alatt) szintén `figyeld`.

## Miért ez a szabály

- A minta nagysága előbb dönt, mint a pontbecslés: 177 lábas −59%-os ROI
  mellett sem nyugdíjazunk (a CI széles).
- A verdikt a **legutóbbi** futásra vonatkozik, nem a napi futások összegére:
  a 30 napos gördülő ablakok átfednek, az összegzés ugyanazt a lábat többször
  számolná.
- A verdikt javaslat; a karok ettől még mérődnek tovább (a labor célja a
  mérés). A `nyugdíjazd` azt jelenti: a következő döntésnél ez a kar nem
  kap külön figyelmet.

## Első eredmény (2026-12-23)

- `dixon-coles-eb-v2-temp-opp-rho` (7 piac, 4139 minta, 328 meccs): 13 kar
  `nyugdíjazd`, 6 `figyeld` (`best-prob-per-match`, `draw-hunt`,
  `high-odds>=5.0`, a három nem árazott `market-*` kar), 0 `tartsd`.
- `dixon-coles-eb-v1` (3 piac, 11 883 minta, 1815 meccs): 13 `nyugdíjazd`,
  6 `figyeld`, 0 `tartsd`.
- Egyik kar sem éri el a `tartsd` szintet; a legjobb pontbecslés a
  `best-prob-per-match` (+1,4% a v2-n, −3,0% a v1-en), a CI mindkettőnél
  tartalmazza a nullát.

## Használat

```bash
footballctl kitty-bot lab-report --days 5
```
