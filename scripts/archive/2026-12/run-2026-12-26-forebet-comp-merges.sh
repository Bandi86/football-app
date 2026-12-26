#!/usr/bin/env bash
# 2026-12-26 — a 09:00-i forebet bulk import által létrehozott 18 angol/észak-ír
# duplikált verseny összevonása a kanonikus (régebbi) versenyekbe.
# A bulk import ország-sora (GB-EN/GB-NI) előbb a kanonikus GB-ENG/GB-NIR sorba
# lett összevonva, a calendar-year szezonok pedig brit szezoncímkékre átcímkézve
# (2026-12-26-forebet-country-and-season-fix.sql), ezért a season-ütközők
# összeolvadnak, a többi szezon a survivor alá kerül.
set -euo pipefail
cd "$(dirname "$0")/../../.."
set -a; . ./.env; set +a
CTL="$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl"
NOTE="2026-12-26 forebet bulk import duplicate (GB-EN/GB-ENG es GB-NI/GB-NIR orszag-duplikatum); audit: scripts/archive/2026-12/"

while read -r from into name; do
  [ -z "$from" ] && continue
  echo "== $name: $from -> $into"
  "$CTL" identity merge-competition --from "$from" --into "$into" --force --apply --note "$NOTE$name"
done <<'EOF'
3fb3c6d2-0173-5a7d-b1d1-43ac2b1453e9 01a20d26-1a4f-7456-8168-beb8b231bfb5 EFL_Cup
0a4828ba-2ae7-501b-958d-a594acf4feaa 01a1e895-fbaa-7658-a15c-d2b9c079b550 EFL_Trophy
3eb05c79-7e9b-53be-bef2-928f273d6c3e 01a1f7a8-a1f2-74e3-bfff-00409ed40acc FA_Cup
1cfe38b7-8aed-5b3c-bfc7-e22459b15966 01a1fb4c-91e1-7193-b598-61f91da5570b FA_Trophy
3680df97-f885-5015-bb5a-4ed2299c42ca 01a2ac9e-dfa9-7014-b6f0-6c2b55f74054 Isthmian_League
254393b0-1d66-56be-af2f-5944ae30eda7 01a1e933-66fe-7105-8bfa-924e8328ddc0 League_One
b688d57e-17fb-5813-9f44-d6660f5d7322 01a1e933-6798-75c2-a9d9-dbf210a475d2 League_Two
a5b02c17-946d-5ad8-8f63-b834764b3095 01a1e933-6899-711d-894a-099857b3889f National_League
4a2a7dea-c669-5e1b-a4f5-ec3848aa8e81 01a1fa06-2e40-76b7-8dd9-0c4b2746959c National_League_North
f3ec6014-41b4-56a5-9f34-1e4fa95c7257 01a1fa06-3019-7704-a3c9-ce86b028a36c National_League_South
114ad9c9-b849-54e6-9834-47e0e82e8bba 01a1e8a1-dd1d-7688-b5ba-3ff1c6a0cce3 NIFL_Championship
7f8995e7-e910-5664-a649-7229556044f8 01a1f7a8-7baf-7477-8fdd-6479e1269876 NIFL_Premiership
14dd1b1a-7502-5773-8871-64869db6b8ad 01a2ac9e-df3b-75bb-8f60-ca1d89a51fb6 NPL_Premier_Division
fe5d508b-6880-552b-9adf-12d607d52c48 01a1d9dd-394b-70de-b958-dfd30ba41c7f Premier_League
7c158a21-bfa7-5dcb-9e16-58b1c26e80f3 01a1fc05-506d-7263-86bd-74db66b1057e Premier_League_2
d3ffd609-67c4-5200-94a8-35fb6f05bc6f 01a1e3d3-c570-7290-bff0-3286ef0df968 Premier_League_Cup
0fc29a62-52a8-50fc-822d-420f4a86bddb 01a298b2-9749-7680-8c8c-38403816ada2 SPL_Premier_Division
bff1dc7b-52ce-59ad-99f9-b120f448f75c 01a1e93f-4631-7225-bc3c-3e6d60688dfb Championship
EOF
