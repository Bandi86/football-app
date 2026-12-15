# Függő játékvezető-nevek triázsa (2026-12-11)

**Státusz: LISTA, adatváltozás nem történt.** Csak olvasás. A
`identity.review_queue` 2 648 `pending` referee-sorát vizsgáltuk.

## 1. Módszer

- **Fold:** kisbetű, ékezet nélkül, írásjelek helyett szóköz.
- **Duplikátum-alak:** azonos foldolt név, azonos szóhalmaz (sorrend
  független), vagy rövid/teljes alak (az egyik név szórendben előtagja a
  másiknak).
- **Elírás:** Levenshtein-távolság ≤ 1 másik függő névhez, vagy ≤ 1 egy
  létező játékvezető nevéhez (min. 8 karakter).
- **Nem játékvezető:** egyetlen szó, szám a névben, egyezés csapatnévvel vagy
  csapat-aliassal, illetve egyezés játékosnévvel.

## 2. Összegzés

| Kategória | Gyanús név | Csoport | Bizonyosság |
|---|---|---|---|
| Duplikátum-alak | **95** | 48 | 76 biztos, 19 valószínű |
| Elírás | **49** | 25 pár | 1 létező játékvezetőhöz, 48 egymáshoz |
| Nem játékvezető | **46** | — | 44 játékosnév-egyezés, 2 egytagú név |
| **Összes gyanús (unió)** | **186** | | a 2 648-ból 7,0% |

A 186 név unió: egy név több kategóriába is eshet (pl. `Diego Flores`).

### 3. Duplikátum-alakok (95 név, 48 csoport)

| Név | Alak |
|---|---|
| Ahmed Eisa Mohamed | rövid/teljes alak: Ahmed Eisa Mohamed / Ahmed Eisa Mohamed Ahmed Eisa Darwish |
| Ahmed Eisa Mohamed Ahmed Eisa Darwish | rövid/teljes alak: Ahmed Eisa Mohamed / Ahmed Eisa Mohamed Ahmed Eisa Darwish |
| Ahn Jae-Hoon | ugyanaz a név más írásmóddal: Ahn Jae-Hoon / Jae-Hoon Ahn |
| Ai Kun | ugyanaz a név más írásmóddal: Ai Kun / Kun Ai |
| Andrei Moroita | ugyanaz a név más írásmóddal: Andrei Moroita / Andrei Moroiţă |
| Andrei Moroiţă | ugyanaz a név más írásmóddal: Andrei Moroita / Andrei Moroiţă |
| Andrés Carlos Gariano | ugyanaz a név más írásmóddal: Andrés Carlos Gariano / Carlos Andrés Gariano |
| Byung-Jin Park | ugyanaz a név más írásmóddal: Byung-Jin Park / Park Byung-Jin |
| Carlos Andrés Gariano | ugyanaz a név más írásmóddal: Andrés Carlos Gariano / Carlos Andrés Gariano |
| Choi Gwang-Ho | ugyanaz a név más írásmóddal: Choi Gwang-Ho / Gwang-Ho Choi |
| Choi Gyu-Hyun | ugyanaz a név más írásmóddal: Choi Gyu-Hyun / Gyu-Hyun Choi |
| Cristian Campo | rövid/teljes alak: Cristian Campo / Cristian Campo Hernández |
| Cristian Campo Hernández | rövid/teljes alak: Cristian Campo / Cristian Campo Hernández |
| Dan'ao Shan | ugyanaz a név más írásmóddal: Dan'ao Shan / Shan Dan'ao |
| Daniel Lovetinsky | ugyanaz a név más írásmóddal: Daniel Lovetinsky / Daniel Lovětínský |
| Daniel Lovětínský | ugyanaz a név más írásmóddal: Daniel Lovetinsky / Daniel Lovětínský |
| Di Wang | ugyanaz a név más írásmóddal: Di Wang / Wang Di |
| Diego Flores | rövid/teljes alak: Diego Flores / Diego Flores Seguel |
| Diego Flores Seguel | rövid/teljes alak: Diego Flores / Diego Flores Seguel |
| Dong-Jun Lee | ugyanaz a név más írásmóddal: Dong-Jun Lee / Lee Dong-Jun |
| Edgars Malcevs | ugyanaz a név más írásmóddal: Edgars Malcevs / Edgars Maļcevs |
| Edgars Maļcevs | ugyanaz a név más írásmóddal: Edgars Malcevs / Edgars Maļcevs |
| Frida Mia Klarlund | rövid/teljes alak: Frida Mia Klarlund / Frida Mia Klarlund Nielsen |
| Frida Mia Klarlund Nielsen | rövid/teljes alak: Frida Mia Klarlund / Frida Mia Klarlund Nielsen |
| Gao Peng | ugyanaz a név más írásmóddal: Gao Peng / Peng Gao |
| George Gaman | ugyanaz a név más írásmóddal: George Gaman / George Găman |
| George Găman | ugyanaz a név más írásmóddal: George Gaman / George Găman |
| Gwang-Ho Choi | ugyanaz a név más írásmóddal: Choi Gwang-Ho / Gwang-Ho Choi |
| Gyu-Hyun Choi | ugyanaz a név más írásmóddal: Choi Gyu-Hyun / Gyu-Hyun Choi |
| He Kai | ugyanaz a név más írásmóddal: He Kai / Kai He |
| He Xin | ugyanaz a név más írásmóddal: He Xin / Xin He |
| Horatiu Fesnic | ugyanaz a név más írásmóddal: Horatiu Fesnic / Horațiu Feșnic |
| Horațiu Feșnic | ugyanaz a név más írásmóddal: Horatiu Fesnic / Horațiu Feșnic |
| Jae-Hoon Ahn | ugyanaz a név más írásmóddal: Ahn Jae-Hoon / Jae-Hoon Ahn |
| Jeong-Ho Park | ugyanaz a név más írásmóddal: Jeong-Ho Park / Park  Jeong-Ho |
| Jin Jingyuan | ugyanaz a név más írásmóddal: Jin Jingyuan / Jingyuan Jin |
| Jin-Ho Park | ugyanaz a név más írásmóddal: Jin-Ho Park / Park Jin-Ho |
| Jingyuan Jin | ugyanaz a név más írásmóddal: Jin Jingyuan / Jingyuan Jin |
| Jong-Hyeok Kim | ugyanaz a név más írásmóddal: Jong-Hyeok Kim / Kim Jong-Hyeok |
| José Luis Alba | rövid/teljes alak: José Luis Alba / José Luis Alba Dorado |
| José Luis Alba Dorado | rövid/teljes alak: José Luis Alba / José Luis Alba Dorado |
| Juan Gabriel Calderón | rövid/teljes alak: Juan Gabriel Calderón / Juan Gabriel Calderón Perez |
| Juan Gabriel Calderón Perez | rövid/teljes alak: Juan Gabriel Calderón / Juan Gabriel Calderón Perez |
| Kai He | ugyanaz a név más írásmóddal: He Kai / Kai He |
| Kim Jong-Hyeok | ugyanaz a név más írásmóddal: Jong-Hyeok Kim / Kim Jong-Hyeok |
| Kim Woo-Sung | ugyanaz a név más írásmóddal: Kim Woo-Sung / Woo-Sung Kim |
| Kim Yong-Woo | ugyanaz a név más írásmóddal: Kim Yong-Woo / Yong-Woo Kim |
| Ko Min-Gook | ugyanaz a név más írásmóddal: Ko Min-Gook / Min-Gook Ko |
| Kun Ai | ugyanaz a név más írásmóddal: Ai Kun / Kun Ai |
| Lee Dong-Jun | ugyanaz a név más írásmóddal: Dong-Jun Lee / Lee Dong-Jun |
| Liang Songshang | ugyanaz a név más írásmóddal: Liang Songshang / Songshang Liang |
| Ma Ning | ugyanaz a név más írásmóddal: Ma Ning / Ning Ma |
| Matej Choren | ugyanaz a név más írásmóddal: Matej Choren / Matej Choreň |
| Matej Choreň | ugyanaz a név más írásmóddal: Matej Choren / Matej Choreň |
| Matej Kubecka | ugyanaz a név más írásmóddal: Matej Kubecka / Matěj Kubečka |
| Matěj Kubečka | ugyanaz a név más írásmóddal: Matej Kubecka / Matěj Kubečka |
| Meng Xiangkun | ugyanaz a név más írásmóddal: Meng Xiangkun / Xiangkun Meng |
| Min-Gook Ko | ugyanaz a név más írásmóddal: Ko Min-Gook / Min-Gook Ko |
| Min-Seok Song | ugyanaz a név más írásmóddal: Min-Seok Song / Song Min-Seok |
| Mischa Huru | rövid/teljes alak: Mischa Huru / Mischa Huru Kellerhals |
| Mischa Huru Kellerhals | rövid/teljes alak: Mischa Huru / Mischa Huru Kellerhals |
| Mu Yuchen | ugyanaz a név más írásmóddal: Mu Yuchen / Yuchen Mu |
| Ning Ma | ugyanaz a név más írásmóddal: Ma Ning / Ning Ma |
| Park  Jeong-Ho | ugyanaz a név más írásmóddal: Jeong-Ho Park / Park  Jeong-Ho |
| Park Byung-Jin | ugyanaz a név más írásmóddal: Byung-Jin Park / Park Byung-Jin |
| Park Jin-Ho | ugyanaz a név más írásmóddal: Jin-Ho Park / Park Jin-Ho |
| Peng Gao | ugyanaz a név más írásmóddal: Gao Peng / Peng Gao |
| Rares George Vidican | ugyanaz a név más írásmóddal: Rares George Vidican / Rareș George Vidican |
| Rareș George Vidican | ugyanaz a név más írásmóddal: Rares George Vidican / Rareș George Vidican |
| Rasa Grigone | ugyanaz a név más írásmóddal: Rasa Grigone / Rasa Grigonė |
| Rasa Grigonė | ugyanaz a név más írásmóddal: Rasa Grigone / Rasa Grigonė |
| Ren Tong | ugyanaz a név más írásmóddal: Ren Tong / Tong Ren |
| Seol Tae-Hwan | ugyanaz a név más írásmóddal: Seol Tae-Hwan / Tae-Hwan Seol |
| Shan Dan'ao | ugyanaz a név más írásmóddal: Dan'ao Shan / Shan Dan'ao |
| Shuhei Ishimaru | ugyanaz a név más írásmóddal: Shuhei Ishimaru / Shūhei Ishimaru |
| Shūhei Ishimaru | ugyanaz a név más írásmóddal: Shuhei Ishimaru / Shūhei Ishimaru |
| Song Min-Seok | ugyanaz a név más írásmóddal: Min-Seok Song / Song Min-Seok |
| Songshang Liang | ugyanaz a név más írásmóddal: Liang Songshang / Songshang Liang |
| Sultan Mohamed | rövid/teljes alak: Sultan Mohamed / Sultan Mohamed Saleh |
| Sultan Mohamed Saleh | rövid/teljes alak: Sultan Mohamed / Sultan Mohamed Saleh |
| Sultan Mohamed Yousif | rövid/teljes alak: Sultan Mohamed / Sultan Mohamed Yousif |
| Svend Funder | rövid/teljes alak: Svend Funder / Svend Funder-Kristensen |
| Svend Funder-Kristensen | rövid/teljes alak: Svend Funder / Svend Funder-Kristensen |
| Tae-Hwan Seol | ugyanaz a név más írásmóddal: Seol Tae-Hwan / Tae-Hwan Seol |
| Tong Ren | ugyanaz a név más írásmóddal: Ren Tong / Tong Ren |
| Vitalijs Spasjonnikovs | ugyanaz a név más írásmóddal: Vitalijs Spasjonnikovs / Vitālijs Spasjoņņikovs |
| Vitālijs Spasjoņņikovs | ugyanaz a név más írásmóddal: Vitalijs Spasjonnikovs / Vitālijs Spasjoņņikovs |
| Vojtech Opocensky | ugyanaz a név más írásmóddal: Vojtech Opocensky / Vojtěch Opočenský |
| Vojtěch Opočenský | ugyanaz a név más írásmóddal: Vojtech Opocensky / Vojtěch Opočenský |
| Wang Di | ugyanaz a név más írásmóddal: Di Wang / Wang Di |
| Woo-Sung Kim | ugyanaz a név más írásmóddal: Kim Woo-Sung / Woo-Sung Kim |
| Xiangkun Meng | ugyanaz a név más írásmóddal: Meng Xiangkun / Xiangkun Meng |
| Xin He | ugyanaz a név más írásmóddal: He Xin / Xin He |
| Yong-Woo Kim | ugyanaz a név más írásmóddal: Kim Yong-Woo / Yong-Woo Kim |
| Yuchen Mu | ugyanaz a név más írásmóddal: Mu Yuchen / Yuchen Mu |
### 4. Elírás-gyanúk (49 név, 25 pár)

| Név | Pár |
|---|---|
| Ahmed Al-Rumaikhani | valószínű elírás-pár: Ahmed Al-Rumaikhani / Ahmed Al-Rumaykhani |
| Ahmed Al-Rumaykhani | valószínű elírás-pár: Ahmed Al-Rumaikhani / Ahmed Al-Rumaykhani |
| Ali Al Hatam | valószínű elírás-pár: Ali Al Hatam / Ali Al Hatem |
| Ali Al Hatem | valószínű elírás-pár: Ali Al Hatam / Ali Al Hatem |
| Brian Ferreyra | valószínű elírás-pár: Brian Ferreyra / Bryan Ferreyra |
| Bryan Ferreyra | valószínű elírás-pár: Brian Ferreyra / Bryan Ferreyra |
| Bulat Sariev | valószínű elírás-pár: Bulat Sariev / Bulat Sariyev |
| Bulat Sariyev | valószínű elírás-pár: Bulat Sariev / Bulat Sariyev |
| Chiristian-Petru Ciochirca | valószínű elírás-pár: Chiristian-Petru Ciochirca / Christian-Petru Ciochirca |
| Christian-Petru Ciochirca | valószínű elírás-pár: Chiristian-Petru Ciochirca / Christian-Petru Ciochirca |
| Daniil Naboka | valószínű elírás-pár: Daniil Naboka / Danil Naboka |
| Danil Naboka | valószínű elírás-pár: Daniil Naboka / Danil Naboka |
| Evgeni Bulanov | valószínű elírás-pár: Evgeni Bulanov / Evgeniy Bulanov |
| Evgeniy Bulanov | valószínű elírás-pár: Evgeni Bulanov / Evgeniy Bulanov |
| Hristiana Guteva | valószínű elírás-pár: Hristiana Guteva / Hristiyana Guteva |
| Hristiyana Guteva | valószínű elírás-pár: Hristiana Guteva / Hristiyana Guteva |
| Joe Moss | hasonlít egy létező játékvezetőre: Joe Ross (távolság 1) |
| Juan Nebbietti | valószínű elírás-pár: Juan Nebbietti / Juan Nebietti |
| Juan Nebietti | valószínű elírás-pár: Juan Nebbietti / Juan Nebietti |
| Konrad Oldhafer | valószínű elírás-pár: Konrad Oldhafer / Konrad Oldhfer |
| Konrad Oldhfer | valószínű elírás-pár: Konrad Oldhafer / Konrad Oldhfer |
| Marc Philip Eckermann | valószínű elírás-pár: Marc Philip Eckermann / Marc-Philipp Eckermann |
| Marc-Philipp Eckermann | valószínű elírás-pár: Marc Philip Eckermann / Marc-Philipp Eckermann |
| Mathew Corrigan | valószínű elírás-pár: Mathew Corrigan / Matthew Corrigan |
| Matthew Corrigan | valószínű elírás-pár: Mathew Corrigan / Matthew Corrigan |
| Mohamed Al-Shammari | valószínű elírás-pár: Mohamed Al-Shammari / Mohammed Al-Shammari |
| Mohammad Al Emara | valószínű elírás-pár: Mohammad Al Emara / Mohammed Al Emara |
| Mohammed Al Emara | valószínű elírás-pár: Mohammad Al Emara / Mohammed Al Emara |
| Mohammed Al-Shammari | valószínű elírás-pár: Mohamed Al-Shammari / Mohammed Al-Shammari |
| Sofiia Prychyna | valószínű elírás-pár: Sofiia Prychyna / Sofiya Prychyna |
| Sofiya Prychyna | valószínű elírás-pár: Sofiia Prychyna / Sofiya Prychyna |
| Srdan Jovanovic | valószínű elírás-pár: Srdan Jovanovic / Srdjan Jovanović |
| Srdjan Jovanović | valószínű elírás-pár: Srdan Jovanovic / Srdjan Jovanović |
| Sultan Mohamed | valószínű elírás-pár: Sultan Mohamed / Sultan Mohammed |
| Sultan Mohammed | valószínű elírás-pár: Sultan Mohamed / Sultan Mohammed |
| Thoriq Aalkatiri | valószínű elírás-pár: Thoriq Aalkatiri / Thoriq Alkatiri |
| Thoriq Alkatiri | valószínű elírás-pár: Thoriq Aalkatiri / Thoriq Alkatiri |
| Tom Owen | valószínű elírás-pár: Tom Owen / Tom Owens |
| Tom Owens | valószínű elírás-pár: Tom Owen / Tom Owens |
| Tural Gurbanov | valószínű elírás-pár: Tural Gurbanov / Tural Qurbanov |
| Tural Qurbanov | valószínű elírás-pár: Tural Gurbanov / Tural Qurbanov |
| Vasili Kazartsev | valószínű elírás-pár: Vasili Kazartsev / Vasily Kazartsev |
| Vasily Kazartsev | valószínű elírás-pár: Vasili Kazartsev / Vasily Kazartsev |
| Yan Bobrovskiy | valószínű elírás-pár: Yan Bobrovskiy / Yan Bobrovsky |
| Yan Bobrovsky | valószínű elírás-pár: Yan Bobrovskiy / Yan Bobrovsky |
| Yuki Tanabe | valószínű elírás-pár: Yuki Tanabe / Yuuki Tanabe |
| Yuuki Tanabe | valószínű elírás-pár: Yuki Tanabe / Yuuki Tanabe |
| Əliyar Aghayev | valószínű elírás-pár: Əliyar Aghayev / Əliyar Ağayev |
| Əliyar Ağayev | valószínű elírás-pár: Əliyar Aghayev / Əliyar Ağayev |
### 5. Nem játékvezető (46 név)

| Név | Ok |
|---|---|
| Abdel Rahman Salah | egyezik egy játékos nevével |
| Abdoulaye Diop | egyezik egy játékos nevével |
| Abdullah Al Qahtani | egyezik egy játékos nevével |
| Abdullah Al-Harbi | egyezik egy játékos nevével |
| Abu Sufian | egyezik egy játékos nevével |
| Ahmed Gamal | egyezik egy játékos nevével |
| Ahmed Nagy | egyezik egy játékos nevével |
| Aldo Quiñónez | egyezik egy játékos nevével |
| Anisur Rahman | egyezik egy játékos nevével |
| Ben Tomlinson | egyezik egy játékos nevével |
| Candra | egyetlen név (keresztnév vagy vezetéknév nélkül) |
| Carlos Córdoba | egyezik egy játékos nevével |
| Carlos Díaz | egyezik egy játékos nevével |
| Carlos Rodriguez | egyezik egy játékos nevével |
| David Silva | egyezik egy játékos nevével |
| Diego Flores | egyezik egy játékos nevével |
| Diego Ulloa | egyezik egy játékos nevével |
| Dong-Jun Lee | egyezik egy játékos nevével |
| Edgar García | egyezik egy játékos nevével |
| Ibrahim Mohamed | egyezik egy játékos nevével |
| Jacob Rasmussen | egyezik egy játékos nevével |
| Jorge Jiménez | egyezik egy játékos nevével |
| José Gutiérrez | egyezik egy játékos nevével |
| João Ferreira | egyezik egy játékos nevével |
| Juan Gutiérrez | egyezik egy játékos nevével |
| Juan Hernández | egyezik egy játékos nevével |
| Juan Jiménez | egyezik egy játékos nevével |
| Juan Morales | egyezik egy játékos nevével |
| Juan Peña | egyezik egy játékos nevével |
| Kevin Behrens | egyezik egy játékos nevével |
| Kevin Lewis | egyezik egy játékos nevével |
| Lakshay | egyetlen név (keresztnév vagy vezetéknév nélkül) |
| Lewis Bell | egyezik egy játékos nevével |
| Mario Maric | egyezik egy játékos nevével |
| Miguel Nogueira | egyezik egy játékos nevével |
| Miguel Vargas | egyezik egy játékos nevével |
| Mohamed El Shenawy | egyezik egy játékos nevével |
| Mohammed Al-Shammari | egyezik egy játékos nevével |
| Nicolás Ramírez | egyezik egy játékos nevével |
| Oscar Johnson | egyezik egy játékos nevével |
| Pablo Camacho | egyezik egy játékos nevével |
| Raúl Castro | egyezik egy játékos nevével |
| Rubén González | egyezik egy játékos nevével |
| Sebastián Martínez | egyezik egy játékos nevével |
| Zhen Wei | egyezik egy játékos nevével |
| Álvaro Meléndez | egyezik egy játékos nevével |
## 6. Korlátok

- A játékosnév-egyezés **nem bizonyíték**: sok név gyakori (pl. `David Silva`,
  `Kevin Behrens`), tehát lehet valódi játékvezető. Ezeket csak jelöljük.
- A 2 644 research-sornál nincs ország a `context`-ben (csak 4 sornál), ezért
  az azonos nevű, különböző országú játékvezetőket nem lehet szétválasztani.
- A 12 ékezetes/írásjeles párnál a döntés emberi.
- A lista nem dönt approve/reject ügyben, és nem ír adatot.

## 7. Következő döntési pont

1. A 48 duplikátum-csoportnál melyik alak legyen a kanonikus?
2. A 25 elírás-párnál melyik a helyes írásmód?
3. A 44 játékosnév-egyezésnél kell-e külső ellenőrzés (liga, ország)?
