#!/usr/bin/env bash
# 2026-12-26 — a forebet bulk import 46 azonos nevű (senior, azonos ország/nem/korosztály) csapat-duplikátumának összevonása a régebbi kanonikus entitásba.
set -euo pipefail
cd "$(dirname "$0")/../../.."
set -a; . ./.env; set +a
CTL="$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl"
NOTE="2026-12-26 forebet bulk import azonos nevu csapat-duplikatum; audit: scripts/archive/2026-12/"
while IFS="|" read -r name fn from to nc oc; do
  [ -z "$from" ] && continue
  echo "== $name: $from -> $to"
  "$CTL" identity merge-team --from "$from" --to "$to" --apply --note "$NOTE$name"
done <<'EOF'
Almere City|almerecity|92e9eb69-548f-5a23-bae1-847d580c4521|01a1e9e6-e826-76d9-a90e-fd9b4094786a|NL|NL
Askoy FK|askoyfk|1cab6b5a-c03f-5b5c-86c4-27c039fd9913|01a25fd6-3f46-737e-9584-f020cd9c6dc4|NO|NO
Balikesirspor|balikesirspor|9d3c922b-ef36-5d7e-8583-c47f878e023c|01a1f833-4d0c-7769-888a-760716e14f32|TR|TR
Bartinspor|bartinspor|f7b4fb85-4a7b-5d31-b35b-75640fc1e96f|01a24b93-b41f-768f-aa26-30be9d0072aa|TR|TR
Blekitni Stargard|blekitnistargard|33a6f1ca-f310-5087-8d22-859d4ca723d2|01a25077-d9b3-72db-b09b-0fc53ed90af7|PL|PL
Bodo/Glimt|bodoglimt|71b90dba-51be-5cd1-9698-ac639363444d|01a1e9cc-ce7d-7062-b919-96c8c8cf758b|NO|NO
Breidablik|breidablik|ceb50226-369e-5527-b2a2-f3c53f413168|01a20d49-a298-74b0-b588-1c0dc84bc837|IS|IS
Brondby Strand|brondbystrand|99c037f9-907d-532e-abc2-21fb16fdcf44|01a255ba-08b1-7218-981e-8eb19583d79c|DK|DK
Bronderslev|bronderslev|939a15a0-a03d-5606-b5b4-cfb245a6ad2c|01a255ba-0d6c-74b6-b876-7260c5866d9d|DK|DK
Chelmianka Chelm|chelmiankachelm|07c36d4c-a303-5533-ad1e-effccd1dbec7|01a26996-6911-70e0-bcb1-61c568df586e|PL|PL
Chrobry Glogow|chrobryglogow|654f0d3d-5f89-5287-82e9-ebe64fba254d|01a1f9ee-28e2-72b1-afca-af170024692e|PL|PL
Dakovo-Croatia|dakovocroatia|82bcef48-0098-524d-aa29-83b2f91ae7dd|01a259d2-3090-76ec-8b31-4d1b2ddbe040|HR|HR
Eik-Tonsberg|eiktonsberg|db1584c3-032f-54bf-8832-2c4ca206d02d|01a20d01-e8a1-745b-9db3-c89a2a72664c|NO|NO
FC Helsingor|fchelsingor|224f714b-c918-5ac4-9aba-d3fbfcdbd027|01a20cbd-78de-735a-8dd1-483521a10cfb|DK|DK
FH Hafnarfjordur|fhhafnarfjordur|982804ac-1988-55ad-b578-28c25af2e841|01a20d49-a87a-7144-8f52-8ab8f04c32ab|IS|IS
Gornik Leczna|gornikleczna|84019386-70f6-5868-a56f-752a82478373|01a1e9cf-b51a-7775-9efe-8bbf28a85715|PL|PL
Gryf Slupsk|gryfslupsk|dead4ed4-c45a-58e5-bb0d-dc45f063900f|01a26996-2e57-7051-a3d4-d49df966517a|PL|PL
HB Koge|hbkoge|08f02004-ee76-5772-b144-390450a6ecdc|01a1f833-4dd8-71be-8f4c-8393c112bd8a|DK|DK
Hillerod|hillerod|6651df5f-c46f-5de3-8a4e-ec372c0ce675|01a1f398-e4f4-76a0-94a5-d28f6f1843d3|DK|DK
Horsholm-Usserod|horsholmusserod|05c8cf71-b2ab-5b10-a8ae-f3bfa6a1845c|01a255ba-14b3-71f5-9542-16de33dff2b6|DK|DK
Ishoj|ishoj|f2704127-f684-50c2-8ba4-d3cd3f083ad0|01a25057-52c8-75e7-85e0-8308916c7c75|DK|DK
Kırklarelispor|kirklarelispor|9fd67e93-6d4d-55b5-8230-2461c6e4c1bd|01a1fb4c-cbc0-7257-8dca-eb1bae43f6e9|TR|TR
Kotwica Kolobrzeg|kotwicakolobrzeg|2a6324f8-3602-5acb-9718-0fa026c1a9f1|01a25077-e8f4-762e-a4fe-5c45bdc10fe2|PL|PL
LKS Lodz|lkslodz|6ce74967-bac9-5a00-98fa-6f1c6fbdc1c8|01a1e9cf-b506-7451-8c08-b78590126434|PL|PL
Nürnberg|nurnberg|d4f3ab5e-8781-5451-9273-b9dfb2b123aa|01a1e97d-3a38-73df-b6b5-50168019b5d1|DE|DE
Pelikan Lowicz|pelikanlowicz|705b2dda-cda8-51ff-b338-14fa78192f2b|01a25077-f7c4-7316-9152-42116a711fa6|PL|PL
Polonia Slubice|poloniaslubice|aa986a51-1461-5a82-92bf-93efa56de647|01a26996-6543-76b6-9187-6cbfcc063f57|PL|PL
Sanlıurfaspor|sanliurfaspor|77d4ea07-998f-5289-9a96-290a84a5a871|01a1fb4c-c90b-7663-b498-c4fa111ca9d3|TR|TR
Skodstrup|skodstrup|da373efc-d23d-5e8f-9f9b-9a151a623950|01a255ba-4159-7403-891a-689f96c2306f|DK|DK
Slask Wroclaw|slaskwroclaw|11db7767-a563-560b-835c-1ab78c31f968|01a1e9cf-b514-74c0-8905-b18a08d08f93|PL|PL
Sleza Wroclaw|slezawroclaw|91d6b01b-9cb7-5eb1-aa8b-9020517d5d9d|01a26996-5b16-7477-a241-8e424f8eb2fb|PL|PL
Sokol Aleksandrow|sokolaleksandrow|2a8356d5-8dfb-52f2-bf8a-29fee4c62abe|01a26996-66cf-73bf-8c1b-f4f5aaf0e803|PL|PL
Sokół Kleczew|sokolkleczew|0e68a9b2-0504-5637-8116-b61b3a6b0827|01a1fa06-8423-752a-8e67-8c2ca8e52b43|PL|PL
Sonderjyske|sonderjyske|41c50e37-6ba7-5f41-8793-6416b110ab1a|01a1f43f-d754-7341-8cb7-a3383671552b|DK|DK
Sprint/Jeloy|sprintjeloy|14809b59-81da-5714-b6a1-8c7616d4603d|01a26995-5cd8-737f-82d9-d3017ffc04c6|NO|NO
Tromso|tromso|147f5385-f00d-5af3-a009-6a1dfea14470|01a1e9cc-ce72-7530-bfb6-660713522165|NO|NO
Utrecht|utrecht|8f802df7-08fd-5798-a0ea-204d2ef0d473|01a1e9e6-e834-764b-9a86-a91c6d92b349|NL|NL
Volendam|volendam|6d4e63f8-6df6-512b-b935-7c01b85d122b|01a1e9e6-e827-7223-9b67-95b9bc6830e9|NL|NL
Waalwijk|waalwijk|39005839-91d4-59ec-8539-9d5147330e2d|01a1e9e6-e827-7223-9b67-95bc310a5bfd|NL|NL
Wigry Suwalki|wigrysuwalki|1c1ae071-6305-5b67-95f1-b5cc36c25b1f|01a25077-ffc8-779c-91ac-8ba749910f01|PL|PL
Wisla Krakow|wislakrakow|c89dda99-8939-5179-adb6-2be1741060b2|01a1e9cf-b517-7656-8dc0-0b4a2888df22|PL|PL
Wisla Plock|wislaplock|dc7d45ca-67ed-52ea-bcc2-3c604c3219b4|01a1e9cf-b50b-75e5-841a-f423ce522fe0|PL|PL
Wisla Pulawy|wislapulawy|96e7dcfe-4faf-58f3-9c9b-3ebe73372676|01a25077-db00-7248-9519-ddfaca3cf131|PL|PL
Wisloka Debica|wislokadebica|87c1df38-8994-5705-b235-79201efcd2f6|01a26996-202e-70b7-8714-66db4e5b2fd6|PL|PL
Zaglebie Lubin|zaglebielubin|ef7e66ed-6bd8-59fb-a447-06ae4c7cec3a|01a1e9cf-b51b-71dc-802c-a0563e0fcb5f|PL|PL
Zaglebie Sosnowiec|zaglebiesosnowiec|826bedc5-ad49-531b-911e-4e08f433e550|01a1e9cf-b508-7678-90d6-39bb7fc50c56|PL|PL
EOF
