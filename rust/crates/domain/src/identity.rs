use uuid::Uuid;

pub const FUZZY_THRESHOLD: f64 = 0.6;

pub fn normalize_name(s: &str) -> String {
    s.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase()
}

/// Exact-lookup kulcs: ékezet-független, kisbetűs, whitespace- és
/// írásjel-mentes alak.
///
/// A linker exact kulcsa ez (a fuzzy jelöltképzés továbbra is a
/// `normalize_name`/token-overlap marad). Az SQL `identity.fold_name`
/// (db/migrations/0018_identity_fold.sql) ugyanezt a karaktertáblát és
/// ugyanezt a sorrendet követi; a két implementáció egyezését a storage
/// identity_repos teszt bizonyítja.
/// A fold karaktertáblája a szóköz/írásjel elhagyása nélkül.
///
/// A `name_markers`, `name_tokens` és `strip_age_markers` token-felismeréséhez
/// kell a szóhatár, ezért ez a változat megtartja a szóközt és az
/// írásjeleket; a külső [`fold_name`] ebből dobja el őket. Publikus, mert a
/// token-alapú fogyasztók (audit nem/életkor markerek, v1 seed aliasok) is
/// ezt használják — a [`fold_name`] a lookup kulcsa, ez a tokeneké.
/// Betű-ékezet hajtás: minden ismert latin ékezetes betű az ASCII törzsre.
/// A tábla rendezett, ezért bináris kereséssel gyors; az SQL `identity.fold_name`
/// translate-táblája ugyanezt a leképezést tartalmazza (0046 migráció).
const FOLD_MAP: &[(char, char)] = &[
    ('ß', 's'),
    ('à', 'a'),
    ('á', 'a'),
    ('â', 'a'),
    ('ã', 'a'),
    ('ä', 'a'),
    ('å', 'a'),
    ('æ', 'a'),
    ('ç', 'c'),
    ('è', 'e'),
    ('é', 'e'),
    ('ê', 'e'),
    ('ë', 'e'),
    ('ì', 'i'),
    ('í', 'i'),
    ('î', 'i'),
    ('ï', 'i'),
    ('ð', 'd'),
    ('ñ', 'n'),
    ('ò', 'o'),
    ('ó', 'o'),
    ('ô', 'o'),
    ('õ', 'o'),
    ('ö', 'o'),
    ('ø', 'o'),
    ('ù', 'u'),
    ('ú', 'u'),
    ('û', 'u'),
    ('ü', 'u'),
    ('ý', 'y'),
    ('þ', 't'),
    ('ÿ', 'y'),
    ('ā', 'a'),
    ('ă', 'a'),
    ('ą', 'a'),
    ('ć', 'c'),
    ('ĉ', 'c'),
    ('ċ', 'c'),
    ('č', 'c'),
    ('ď', 'd'),
    ('đ', 'd'),
    ('ē', 'e'),
    ('ĕ', 'e'),
    ('ė', 'e'),
    ('ę', 'e'),
    ('ě', 'e'),
    ('ĝ', 'g'),
    ('ğ', 'g'),
    ('ġ', 'g'),
    ('ģ', 'g'),
    ('ĥ', 'h'),
    ('ħ', 'h'),
    ('ĩ', 'i'),
    ('ī', 'i'),
    ('ĭ', 'i'),
    ('į', 'i'),
    ('ı', 'i'),
    ('ĵ', 'j'),
    ('ķ', 'k'),
    ('ĸ', 'k'),
    ('ĺ', 'l'),
    ('ļ', 'l'),
    ('ľ', 'l'),
    ('ł', 'l'),
    ('ń', 'n'),
    ('ņ', 'n'),
    ('ň', 'n'),
    ('ŋ', 'n'),
    ('ō', 'o'),
    ('ŏ', 'o'),
    ('ő', 'o'),
    ('œ', 'o'),
    ('ŕ', 'r'),
    ('ŗ', 'r'),
    ('ř', 'r'),
    ('ś', 's'),
    ('ŝ', 's'),
    ('ş', 's'),
    ('š', 's'),
    ('ţ', 't'),
    ('ť', 't'),
    ('ŧ', 't'),
    ('ũ', 'u'),
    ('ū', 'u'),
    ('ŭ', 'u'),
    ('ů', 'u'),
    ('ű', 'u'),
    ('ų', 'u'),
    ('ŵ', 'w'),
    ('ŷ', 'y'),
    ('ź', 'z'),
    ('ż', 'z'),
    ('ž', 'z'),
    ('ſ', 's'),
    ('ơ', 'o'),
    ('ư', 'u'),
    ('ǎ', 'a'),
    ('ǐ', 'i'),
    ('ǒ', 'o'),
    ('ǔ', 'u'),
    ('ǖ', 'u'),
    ('ǘ', 'u'),
    ('ǚ', 'u'),
    ('ǜ', 'u'),
    ('ǟ', 'a'),
    ('ǡ', 'a'),
    ('ǧ', 'g'),
    ('ǩ', 'k'),
    ('ǫ', 'o'),
    ('ǭ', 'o'),
    ('ǰ', 'j'),
    ('ǵ', 'g'),
    ('ǹ', 'n'),
    ('ǻ', 'a'),
    ('ȁ', 'a'),
    ('ȃ', 'a'),
    ('ȅ', 'e'),
    ('ȇ', 'e'),
    ('ȉ', 'i'),
    ('ȋ', 'i'),
    ('ȍ', 'o'),
    ('ȏ', 'o'),
    ('ȑ', 'r'),
    ('ȓ', 'r'),
    ('ȕ', 'u'),
    ('ȗ', 'u'),
    ('ș', 's'),
    ('ț', 't'),
    ('ȟ', 'h'),
    ('ȧ', 'a'),
    ('ȩ', 'e'),
    ('ȫ', 'o'),
    ('ȭ', 'o'),
    ('ȯ', 'o'),
    ('ȱ', 'o'),
    ('ȳ', 'y'),
    ('ə', 'e'),
    ('ḁ', 'a'),
    ('ḃ', 'b'),
    ('ḅ', 'b'),
    ('ḇ', 'b'),
    ('ḉ', 'c'),
    ('ḋ', 'd'),
    ('ḍ', 'd'),
    ('ḏ', 'd'),
    ('ḑ', 'd'),
    ('ḓ', 'd'),
    ('ḕ', 'e'),
    ('ḗ', 'e'),
    ('ḙ', 'e'),
    ('ḛ', 'e'),
    ('ḝ', 'e'),
    ('ḟ', 'f'),
    ('ḡ', 'g'),
    ('ḣ', 'h'),
    ('ḥ', 'h'),
    ('ḧ', 'h'),
    ('ḩ', 'h'),
    ('ḫ', 'h'),
    ('ḭ', 'i'),
    ('ḯ', 'i'),
    ('ḱ', 'k'),
    ('ḳ', 'k'),
    ('ḵ', 'k'),
    ('ḷ', 'l'),
    ('ḹ', 'l'),
    ('ḻ', 'l'),
    ('ḽ', 'l'),
    ('ḿ', 'm'),
    ('ṁ', 'm'),
    ('ṃ', 'm'),
    ('ṅ', 'n'),
    ('ṇ', 'n'),
    ('ṉ', 'n'),
    ('ṋ', 'n'),
    ('ṍ', 'o'),
    ('ṏ', 'o'),
    ('ṑ', 'o'),
    ('ṓ', 'o'),
    ('ṕ', 'p'),
    ('ṗ', 'p'),
    ('ṙ', 'r'),
    ('ṛ', 'r'),
    ('ṝ', 'r'),
    ('ṟ', 'r'),
    ('ṡ', 's'),
    ('ṣ', 's'),
    ('ṥ', 's'),
    ('ṧ', 's'),
    ('ṩ', 's'),
    ('ṫ', 't'),
    ('ṭ', 't'),
    ('ṯ', 't'),
    ('ṱ', 't'),
    ('ṳ', 'u'),
    ('ṵ', 'u'),
    ('ṷ', 'u'),
    ('ṹ', 'u'),
    ('ṻ', 'u'),
    ('ṽ', 'v'),
    ('ṿ', 'v'),
    ('ẁ', 'w'),
    ('ẃ', 'w'),
    ('ẅ', 'w'),
    ('ẇ', 'w'),
    ('ẉ', 'w'),
    ('ẋ', 'x'),
    ('ẍ', 'x'),
    ('ẏ', 'y'),
    ('ẑ', 'z'),
    ('ẓ', 'z'),
    ('ẕ', 'z'),
    ('ẖ', 'h'),
    ('ẗ', 't'),
    ('ẘ', 'w'),
    ('ẙ', 'y'),
    ('ạ', 'a'),
    ('ả', 'a'),
    ('ấ', 'a'),
    ('ầ', 'a'),
    ('ẩ', 'a'),
    ('ẫ', 'a'),
    ('ậ', 'a'),
    ('ắ', 'a'),
    ('ằ', 'a'),
    ('ẳ', 'a'),
    ('ẵ', 'a'),
    ('ặ', 'a'),
    ('ẹ', 'e'),
    ('ẻ', 'e'),
    ('ẽ', 'e'),
    ('ế', 'e'),
    ('ề', 'e'),
    ('ể', 'e'),
    ('ễ', 'e'),
    ('ệ', 'e'),
    ('ỉ', 'i'),
    ('ị', 'i'),
    ('ọ', 'o'),
    ('ỏ', 'o'),
    ('ố', 'o'),
    ('ồ', 'o'),
    ('ổ', 'o'),
    ('ỗ', 'o'),
    ('ộ', 'o'),
    ('ớ', 'o'),
    ('ờ', 'o'),
    ('ở', 'o'),
    ('ỡ', 'o'),
    ('ợ', 'o'),
    ('ụ', 'u'),
    ('ủ', 'u'),
    ('ứ', 'u'),
    ('ừ', 'u'),
    ('ử', 'u'),
    ('ữ', 'u'),
    ('ự', 'u'),
    ('ỳ', 'y'),
    ('ỵ', 'y'),
    ('ỷ', 'y'),
    ('ỹ', 'y'),
];

/// Exact-lookup kulcs: ékezet-független, kisbetűs, whitespace- és
/// írásjel-mentes alak.
///
/// A linker exact kulcsa ez (a fuzzy jelöltképzés továbbra is a
/// `normalize_name`/token-overlap marad). Az SQL `identity.fold_name`
/// (db/migrations/0018_identity_fold.sql) ugyanezt a karaktertáblát és
/// ugyanezt a sorrendet követi; a két implementáció egyezését a storage
/// identity_repos teszt bizonyítja.
/// A fold karaktertáblája a szóköz/írásjel elhagyása nélkül.
///
/// A `name_markers`, `name_tokens` és `strip_age_markers` token-felismeréséhez
/// kell a szóhatár, ezért ez a változat megtartja a szóközt és az
/// írásjeleket; a külső [`fold_name`] ebből dobja el őket. Publikus, mert a
/// token-alapú fogyasztók (audit nem/életkor markerek, v1 seed aliasok) is
/// ezt használják — a [`fold_name`] a lookup kulcsa, ez a tokeneké.
pub fn fold_keep_separators(s: &str) -> String {
    normalize_name(s)
        .chars()
        .filter_map(|c| {
            if c == '\u{0307}' {
                return None;
            }
            match FOLD_MAP.binary_search_by_key(&c, |&(from, _)| from) {
                Ok(index) => Some(FOLD_MAP[index].1),
                Err(_) => Some(c),
            }
        })
        .collect()
}

/// Exact-lookup kulcs: ékezet-független, kisbetűs, whitespace- és
/// írásjel-mentes alak.
///
/// A linker exact kulcsa ez (a fuzzy jelöltképzés továbbra is a
/// `normalize_name`/token-overlap marad). Az SQL `identity.fold_name`
/// (db/migrations/0018_identity_fold.sql; írásjel-készlet: S85 óta
/// db/migrations/0020_fold_punctuation.sql) ugyanezt a karaktertáblát és
/// ugyanezt a sorrendet követi; a két implementáció egyezését a storage
/// identity_repos teszt bizonyítja.
pub fn fold_name(s: &str) -> String {
    fold_keep_separators(s)
        .chars()
        // Az exact kulcsban a szóköz és a leggyakoribb írásjelek nem
        // hordoznak identitást: "K. Lierse S.K." = "K Lierse SK",
        // "Bodø/Glimt" = "Bodø Glimt", "Queen's Park" = "Queens Park".
        // S85: a ':' és ';' is ide tartozik, különben a
        // "Primera Division: Apertura" és a "Primera Division - Apertura"
        // (illetve a "Liga Nacional; Apertura" párja) külön entitás marad.
        .filter(|c| {
            !matches!(
                c,
                ' ' | '.' | '\'' | '\u{2019}' | '-' | '_' | '&' | '/' | '(' | ')' | ',' | ':' | ';'
            )
        })
        .collect()
}

/// Exact kulcs a klub-szuffixek nélkül (FC, CF, SC, AFC, …), ha az eltér a
/// teljes foldolt alaktól.
///
/// Ez **nem** fuzzy összevonás: ugyanazt a determinisztikus `CLUB_TOKENS`
/// listát használja, amit a név-hasonlítás, és a hívó csak akkor linkel,
/// ha a kontextus egyezik és pontosan egy entitás marad. A források a klub
/// jellegű szót hol kiírják, hol nem ("Perth Glory FC" / "Perth Glory");
/// enélkül minden ilyen meccs review-ba esne és eredmény nélkül maradna.
pub fn fold_name_without_club_tokens(s: &str) -> Option<String> {
    let key: String = name_tokens(s).concat();
    if key.is_empty() || key == fold_name(s) {
        None
    } else {
        Some(key)
    }
}

/// Crosswalk-seed: egy reviewed alias sor a kanonikus entitás kontextusával.
#[derive(Debug, Clone, PartialEq)]
pub struct AliasSeed {
    pub entity_id: Uuid,
    pub alias: String,
    pub lang: String,
    pub country_code: Option<String>,
    pub gender: Option<String>,
    pub age_group: Option<String>,
    pub branch: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct IdentityContext {
    pub country_code: Option<String>,
    pub gender: Option<String>,
    pub age_group: Option<String>,
    pub branch: Option<String>,
}

fn field_matches(a: &Option<String>, b: &Option<String>) -> bool {
    match (a, b) {
        (Some(x), Some(y)) => x.eq_ignore_ascii_case(y),
        _ => true,
    }
}

/// Brit tagország-kódok (GB-WLS/GB-SCT/GB-ENG/GB-NIR) a GB-vel egyenértékűek
/// az identitás-kontextusban: a v1 import alrégió-kódot ad, a footballdata
/// GB-t — azonos csapatnév mellett ez nem jelenthet külön entitást.
///
/// Ugyanez a helyzet az ISO3 ↔ ISO2 kódokkal (S37a): a v1-import háromjegyű
/// kódot hoz (`GER`, `ESP`, `ITA`, `FRA`, `HUN`, `NED`, `POR`), az új források
/// kétjegyűt (`DE`, `ES`, `IT`, `FR`, `HU`, `NL`, `PT`). A `core.country`
/// táblában mindkét kód él, ezért a kontextus-egyeztetésnek kód-függetlennek
/// kell lennie, különben az egzakt névvel megtalált csapat is „ismeretlen”
/// marad. Az `ENG` szándékosan NEM képeződik `GB`-re: az angol és a brit
/// (jelenleg skótként nevezett) sor két külön ország-rekord a v2-ben.
pub fn normalize_country_code(code: &str) -> String {
    let upper = code.trim().to_ascii_uppercase();
    if upper.starts_with("GB-") {
        return "GB".to_string();
    }
    let iso2 = match upper.as_str() {
        "FRA" => "FR",
        "GER" | "DEU" => "DE",
        "HUN" => "HU",
        "ITA" => "IT",
        "ESP" => "ES",
        "NED" | "NLD" | "HOL" => "NL",
        "POR" | "PRT" => "PT",
        "SUI" | "CHE" => "CH",
        "SWE" => "SE",
        "DEN" | "DNK" => "DK",
        "NOR" => "NO",
        "CRO" | "HRV" => "HR",
        "SRB" => "RS",
        "POL" => "PL",
        "GRE" | "GRC" => "GR",
        "TUR" => "TR",
        "BEL" => "BE",
        "AUT" => "AT",
        "CZE" => "CZ",
        "SVK" => "SK",
        "SVN" => "SI",
        "UKR" => "UA",
        "RUS" => "RU",
        "ISR" => "IL",
        "ARG" => "AR",
        "BRA" => "BR",
        "URU" | "URY" => "UY",
        "COL" => "CO",
        "CHL" => "CL",
        "MEX" => "MX",
        "USA" => "US",
        "CAN" => "CA",
        "JPN" => "JP",
        "KOR" => "KR",
        "CHN" => "CN",
        "AUS" => "AU",
        "IRN" => "IR",
        "IRQ" => "IQ",
        "SAU" => "SA",
        "QAT" => "QA",
        "EGY" => "EG",
        "MAR" => "MA",
        "ALG" | "DZA" => "DZ",
        "TUN" => "TN",
        "RSA" | "ZAF" => "ZA",
        "NGA" => "NG",
        "GHA" => "GH",
        other => other,
    };
    iso2.to_string()
}

/// Tárolási ország-kód kanonizálás (S41): ISO3 → ISO2, illetve a brit hazai
/// nemzetek egységes alrégió-kódja. A [`normalize_country_code`] az
/// identitás-összehasonlítás lazább kulcsa (GB-* → GB, ENG marad ENG); ez a
/// függvény a `core.country.code` **tárolt** alakját egységesíti, hogy az
/// ingest ne hozzon létre párhuzamos ISO3-sorokat (`ESP` az `ES` mellett).
///
/// Döntések:
/// - `ENG` → `GB-ENG`, `SCO` → `GB-SCT`, `WAL` → `GB-WLS`, `NIR` → `GB-NIR`
///   (a korábbi `GB`-sor mellett a hazai nemzetek külön alrégió-sorként élnek);
///   a már `GB-XXX` alakú kód nagybetűsítve változatlan;
/// - `GB`/`GBR` → `GB`;
/// - `INT` → `XX` (nemzetközi / kontinentális verseny);
/// - ismert háromjegyű kód → a hozzá tartozó ISO2;
/// - ismeretlen kód változatlan, nagybetűsítve.
pub fn canonical_country_code(code: &str) -> String {
    let upper = code.trim().to_ascii_uppercase();
    if upper.is_empty() {
        return String::new();
    }
    // A brit hazai nemzetek alrégió-kódjai: a 2-jegyű ISO-3166-2 alak
    // (GB-EN, GB-NI) a futball-specifikus 3-jegyű kanonikus alrégió-kódra
    // oldódik (GB-ENG, GB-NIR). A GB- jelű kódokat különben változatlanul
    // hagyjuk (GB-SCT, GB-WLS, GB-ENG, GB-NIR).
    if upper.starts_with("GB-") {
        return match upper.as_str() {
            "GB-EN" => "GB-ENG".to_string(),
            "GB-NI" => "GB-NIR".to_string(),
            _ => upper,
        };
    }
    match upper.as_str() {
        "ENG" => return "GB-ENG".to_string(),
        "SCO" => return "GB-SCT".to_string(),
        "WAL" => return "GB-WLS".to_string(),
        "NIR" => return "GB-NIR".to_string(),
        "GB" | "GBR" => return "GB".to_string(),
        "INT" => return "XX".to_string(),
        _ => {}
    }
    if upper.len() == 3
        && let Some(iso2) = iso3_to_iso2(&upper)
    {
        return iso2.to_string();
    }
    upper
}

/// Ország-kód + ország-név együttes kanonizálása (S42).
///
/// A források a brit hazai nemzeteket gyakran `GB` kóddal, de a hazai névvel
/// adják meg („Anglia", „Skócia", „Wales", „Észak-Írország"). ilyenkor a
/// kódot a hazai nemzet alrégió-kódjára oldjuk, hogy az angol bajnokság ne
/// „Egyesült Királyság" alatt jelenjen meg. Más országoknál a kód dönt.
pub fn canonical_country_code_with_name(code: &str, name: &str) -> String {
    let base = canonical_country_code(code);
    if base != "GB" {
        return base;
    }
    let folded = fold_name(name);
    let has = |needles: &[&str]| needles.iter().any(|needle| folded.contains(needle));
    if has(&[
        "england",
        "anglia",
        "angleterre",
        "inghilterra",
        "inglaterra",
    ]) {
        return "GB-ENG".to_string();
    }
    if has(&["scotland", "skocia", "schottland", "ecosse", "escocia"]) {
        return "GB-SCT".to_string();
    }
    if has(&["wales", "walesi", "pays de galles", "galles"]) {
        return "GB-WLS".to_string();
    }
    if has(&[
        "northernireland",
        "eszakiroorszag",
        "eszakirorszag",
        "nordirland",
        "irlandedunord",
    ]) {
        return "GB-NIR".to_string();
    }
    base
}

/// Alias-orország: kanonikus országkód, vagy `None`, ha a forrás csak
/// semleges kódot adott (XX/INT/UNK/ZZ/üres).
///
/// A semleges kód nem valódi ország: ha az aliasba bekerülne, a
/// kontextus-szűrő wildcardként kezelné (S2), viszont egy valódi országú
/// megfigyelés mellett félrevezető lenne. Ezért az aliasban a hiányt
/// `NULL` jelzi (AGENTS.md: hiányzó adat NULL, nem 0).
pub fn alias_country_code(raw: Option<&str>) -> Option<String> {
    let canonical = canonical_country_code(raw?);
    if neutral_country_code(&canonical) {
        None
    } else {
        Some(canonical)
    }
}

/// ISO 3166-1 alpha-3 → alpha-2 (a labdarúgásban gyakori kódokkal, illetve a
/// futball-specifikus rövidítésekkel, pl. `GER`, `NED`, `NIG`, `UAE`).
fn iso3_to_iso2(code: &str) -> Option<&'static str> {
    let iso2 = match code {
        // Európa
        "ALB" => "AL",
        "AND" => "AD",
        "ARM" => "AM",
        "AUT" => "AT",
        "AZE" => "AZ",
        "BLR" => "BY",
        "BEL" => "BE",
        "BIH" => "BA",
        "BUL" | "BGR" => "BG",
        "CRO" | "HRV" => "HR",
        "CYP" => "CY",
        "CZE" => "CZ",
        "DEN" | "DNK" => "DK",
        "EST" => "EE",
        "FRO" => "FO",
        "FIN" => "FI",
        "FRA" => "FR",
        "GEO" => "GE",
        "GER" | "DEU" => "DE",
        "GIB" => "GI",
        "GRE" | "GRC" => "GR",
        "HUN" => "HU",
        "ISL" => "IS",
        "ISR" => "IL",
        "ITA" => "IT",
        "KAZ" => "KZ",
        "KOS" | "KVX" => "XK",
        "LVA" => "LV",
        "LIE" => "LI",
        "LTU" => "LT",
        "LUX" => "LU",
        "MLT" => "MT",
        "MDA" => "MD",
        "MNE" => "ME",
        "NED" | "NLD" | "HOL" => "NL",
        "MKD" => "MK",
        "NOR" => "NO",
        "POL" => "PL",
        "POR" | "PRT" => "PT",
        "IRL" => "IE",
        "ROU" | "ROM" => "RO",
        "RUS" => "RU",
        "SMR" => "SM",
        "SRB" => "RS",
        "SVK" => "SK",
        "SVN" => "SI",
        "ESP" => "ES",
        "SWE" => "SE",
        "SUI" | "CHE" => "CH",
        "TUR" => "TR",
        "UKR" => "UA",
        // Dél- és Közép-Amerika, Karib-térség
        "ARG" => "AR",
        "BOL" => "BO",
        "BRA" => "BR",
        "CHI" | "CHL" => "CL",
        "COL" => "CO",
        "CRC" => "CR",
        "CUB" => "CU",
        "CUW" => "CW",
        "ECU" => "EC",
        "SLV" => "SV",
        "GUA" | "GTM" => "GT",
        "GUY" => "GY",
        "HAI" => "HT",
        "HON" => "HN",
        "JAM" => "JM",
        "MEX" => "MX",
        "NCA" => "NI",
        "PAN" => "PA",
        "PAR" => "PY",
        "PER" => "PE",
        "SUR" => "SR",
        "TRI" | "TTO" => "TT",
        "URU" | "URY" => "UY",
        "USA" => "US",
        "CAN" => "CA",
        "VEN" => "VE",
        // Ázsia / Óceánia
        "AFG" => "AF",
        "AUS" => "AU",
        "BHR" => "BH",
        "BAN" | "BGD" => "BD",
        "CAM" | "KHM" => "KH",
        "CHN" => "CN",
        "TPE" | "TAI" => "TW",
        "HKG" => "HK",
        "IND" => "IN",
        "IDN" => "ID",
        "IRN" => "IR",
        "IRQ" => "IQ",
        "JPN" => "JP",
        "JOR" => "JO",
        "KUW" => "KW",
        "KGZ" => "KG",
        "LAO" => "LA",
        "LIB" => "LB",
        "MAS" | "MYS" => "MY",
        "MDV" => "MV",
        "MYA" | "MMR" => "MM",
        "NEP" => "NP",
        "NZL" => "NZ",
        "OMA" => "OM",
        "PAK" => "PK",
        "PHI" | "PHL" => "PH",
        "PRK" => "KP",
        "KOR" => "KR",
        "KSA" | "SAU" => "SA",
        "SGP" | "SIN" => "SG",
        "SRI" => "LK",
        "SYR" => "SY",
        "TJK" => "TJ",
        "THA" => "TH",
        "TLS" => "TL",
        "TKM" => "TM",
        "UAE" => "AE",
        "UZB" => "UZ",
        "VIE" | "VNM" => "VN",
        "YEM" => "YE",
        // Afrika
        "ALG" | "DZA" => "DZ",
        "ANG" => "AO",
        "BEN" => "BJ",
        "BFA" => "BF",
        "BDI" => "BI",
        "BOT" => "BW",
        "CPV" => "CV",
        "CMR" => "CM",
        "CAF" => "CF",
        "CHA" | "TCD" => "TD",
        "COM" => "KM",
        "COD" => "CD",
        "COG" => "CG",
        "CIV" => "CI",
        "DJI" => "DJ",
        "EGY" => "EG",
        "EQG" => "GQ",
        "ERI" => "ER",
        "ETH" => "ET",
        "GAB" => "GA",
        "GAM" => "GM",
        "GHA" => "GH",
        "GUI" => "GN",
        "GNB" => "GW",
        "KEN" => "KE",
        "LSO" => "LS",
        "LBR" => "LR",
        "LBY" => "LY",
        "MAD" | "MDG" => "MG",
        "MWI" => "MW",
        "MLI" => "ML",
        "MTN" => "MR",
        "MRI" | "MUS" => "MU",
        "MAR" => "MA",
        "MOZ" => "MZ",
        "NAM" => "NA",
        "NIG" | "NER" => "NE",
        "NGA" => "NG",
        "RWA" => "RW",
        "STP" => "ST",
        "SEN" => "SN",
        "SEY" => "SC",
        "SLE" => "SL",
        "SOM" => "SO",
        "RSA" | "ZAF" => "ZA",
        "SSD" => "SS",
        "SDN" | "SUD" => "SD",
        "SWZ" => "SZ",
        "TAN" | "TZA" => "TZ",
        "TOG" => "TG",
        "TUN" => "TN",
        "UGA" => "UG",
        "ZAM" => "ZM",
        "ZIM" => "ZW",
        _ => return None,
    };
    Some(iso2)
}

/// Semleges országkód: nem valódi ország, ezért a kontextus-egyeztetésnél
/// wildcard. A források nemzetközi versenynél `INT`-et, a kanonikus sor
/// `XX`-et, hiányzó/ismeretlen adat `UNK`/`ZZ`-t vagy üres stringet adhat.
fn neutral_country_code(code: &str) -> bool {
    let normalized = normalize_country_code(code);
    normalized.is_empty() || matches!(normalized.as_str(), "XX" | "INT" | "UNK" | "ZZ")
}

fn country_matches(a: &Option<String>, b: &Option<String>) -> bool {
    match (a, b) {
        (Some(x), Some(y)) => {
            // S2: a semleges kód bármely valódi országgal egyezik (wildcard),
            // de két különböző valódi ország továbbra sem egyezik.
            neutral_country_code(x)
                || neutral_country_code(y)
                || normalize_country_code(x) == normalize_country_code(y)
        }
        _ => true,
    }
}

pub fn context_matches(a: &IdentityContext, b: &IdentityContext) -> bool {
    country_matches(&a.country_code, &b.country_code)
        && field_matches(&a.gender, &b.gender)
        && field_matches(&a.age_group, &b.age_group)
        && field_matches(&a.branch, &b.branch)
}

/// A forrás-csapatnévből levezethető jelölők: utánpótlás-korosztály (U17,
/// U19, …) és női ág („W”, „Women”, „női”). A jelölő a forrás nevében él,
/// ezért megbízhatóbb, mint egy hiányos vagy elavult payload-kontextus.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct NameMarkers {
    pub youth: bool,
    pub female: bool,
}

impl NameMarkers {
    pub fn is_empty(self) -> bool {
        !self.youth && !self.female
    }
}

/// A csapatnév jelölőinek felismerése (S41 identitás-javítás).
///
/// Korosztály: `U17`, `U-17`, `U 17`, `U19` stb. (a `strip_age_markers`
/// szabályával összhangban). Női ág: `W`, `Women`, `Womens`, `női`/`noi`.
/// A `W` jelölő csak önálló tokenként számít, hogy a klubnevekbe ne fusson bele.
pub fn name_markers(name: &str) -> NameMarkers {
    let folded = fold_keep_separators(name);
    let tokens: Vec<&str> = folded
        .split(|c: char| !c.is_alphanumeric())
        .filter(|t| !t.is_empty())
        .collect();

    let mut youth = false;
    for (i, token) in tokens.iter().enumerate() {
        if *token == "u" {
            // „U 17” alak: a következő token a korosztály száma.
            let next_is_age = tokens
                .get(i + 1)
                .is_some_and(|n| n.len() <= 2 && n.chars().all(|c| c.is_ascii_digit()));
            youth |= next_is_age;
        } else {
            // „u17” / „u-17” alak: a token maga az U + korosztály.
            let age = token.len() >= 2
                && token.len() <= 3
                && token.starts_with('u')
                && token[1..].chars().all(|c| c.is_ascii_digit());
            youth |= age;
        }
    }

    // A magyar „női" jelölőt nyers (ékezetes) alakjában keressük: a foldolt
    // „noi" ütközne a vietnámi „Nội" szóval (Hà Nội, Công An Hà Nội), és
    // hamis női jelölőt adna. A W/Women/Female tokenek foldolva is egyediek.
    let raw_tokens: Vec<String> = name
        .to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|t| !t.is_empty())
        .map(str::to_string)
        .collect();
    let female = tokens
        .iter()
        .any(|t| matches!(*t, "w" | "women" | "womens" | "female"))
        || raw_tokens.iter().any(|t| t == "női");

    NameMarkers { youth, female }
}

/// A kontextus kiegészítése a névből levezethető jelölőkkel (S41).
///
/// A névből levezetett érték **nyer** a kontextussal szemben: a forrás
/// csapatneve hordozza az age_group/gender/branch jelölőt, a payload
/// kontextusa viszont hiányos vagy elavult lehet (ez okozta a senior csapat
/// újrahasznosítását az U17-es kódoknál). Az ellentmondásokat magyar nyelvű
/// indoklással adja vissza a hívó auditjának/naplójának.
///
/// A női jelölő a `branch`-ben is megjelenik (`women`), az utánpótlás
/// (férfi) csapat pedig `youth` branch-et kap — ugyanaz a sorrend, amit a
/// soccerway adapter használ.
pub fn merge_name_markers(name: &str, base: &IdentityContext) -> (IdentityContext, Vec<String>) {
    let markers = name_markers(name);
    let mut ctx = base.clone();
    let mut notes = Vec::new();

    if markers.female {
        if ctx.gender.as_deref() != Some("female") {
            if let Some(old) = ctx.gender.as_deref() {
                notes.push(format!(
                    "gender: {old} → female (a csapatnév női jelölőt tartalmaz)"
                ));
            }
            ctx.gender = Some("female".to_string());
        }
        if ctx.branch.as_deref() != Some("women") {
            if let Some(old) = ctx.branch.as_deref() {
                notes.push(format!(
                    "branch: {old} → women (a csapatnév női jelölőt tartalmaz)"
                ));
            }
            ctx.branch = Some("women".to_string());
        }
    } else if markers.youth && ctx.branch.as_deref() != Some("youth") {
        if let Some(old) = ctx.branch.as_deref() {
            notes.push(format!(
                "branch: {old} → youth (a csapatnév U-korosztály-jelölőt tartalmaz)"
            ));
        }
        ctx.branch = Some("youth".to_string());
    }

    if markers.youth && ctx.age_group.as_deref() != Some("youth") {
        if let Some(old) = ctx.age_group.as_deref() {
            notes.push(format!(
                "age_group: {old} → youth (a csapatnév U-korosztály-jelölőt tartalmaz)"
            ));
        }
        ctx.age_group = Some("youth".to_string());
    }

    (ctx, notes)
}

pub fn token_overlap(a: &str, b: &str) -> f64 {
    let ta: std::collections::HashSet<String> = normalize_name(a)
        .split(' ')
        .map(String::from)
        .filter(|t| !t.is_empty())
        .collect();
    let tb: std::collections::HashSet<String> = normalize_name(b)
        .split(' ')
        .map(String::from)
        .filter(|t| !t.is_empty())
        .collect();
    let union = ta.union(&tb).count();
    if union == 0 {
        return 0.0;
    }
    ta.intersection(&tb).count() as f64 / union as f64
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ResolveMethod {
    ExactExternalId,
    CrosswalkChain,
    ReviewedAlias,
    ExactName,
    ManualReview,
}

impl ResolveMethod {
    pub fn as_db_str(self) -> &'static str {
        match self {
            Self::ExactExternalId => "exact_external_id",
            Self::CrosswalkChain => "crosswalk_chain",
            Self::ReviewedAlias => "reviewed_alias",
            Self::ExactName => "exact_name",
            Self::ManualReview => "manual_review",
        }
    }
}

#[derive(Debug, Clone)]
pub struct Candidate {
    pub entity_id: Uuid,
    pub score: f64,
    pub reason: &'static str,
}

#[derive(Debug, Clone)]
pub enum Resolution {
    Exact {
        entity_id: Uuid,
        method: ResolveMethod,
    },
    Candidates {
        candidates: Vec<Candidate>,
        queue_id: Uuid,
    },
    NotFound {
        queue_id: Uuid,
    },
}

/// Klub-szuffixek, amelyeket a név-hasonlítás előtt elhagyunk (v1
/// `link_names` mintája): a források hol kiírják, hol nem.
const CLUB_TOKENS: [&str; 19] = [
    "fc", "cf", "sc", "afc", "club", "cd", "ud", "sv", "ac", "as", "ss", "us", "ca", "fk", "sk",
    "bk", "if", "calcio", "cfc",
];

fn name_tokens(name: &str) -> Vec<String> {
    fold_keep_separators(name)
        .split(|c: char| !c.is_alphanumeric())
        .filter(|t| !t.is_empty() && !CLUB_TOKENS.contains(t))
        .map(String::from)
        .collect()
}

/// Források rövidítései ugyanarra a klubnévre (S43: "Sheffield Weds" = "Sheffield Wednesday").
fn expand_abbreviation(token: &str) -> &str {
    match token {
        "utd" => "united",
        "weds" => "wednesday",
        "ath" | "athl" => "athletic",
        // Kurált német/svéd átírás-variánsok: az ékezetes alak a fold után
        // `o`, a forrás viszont gyakran `oe`-vel írja. Csak ezek a konkrét
        // esetek vannak engedélyezve — nem általános `oe -> o` szabály.
        "enkoeping" => "enkoping",
        "goeteborg" => "goteborg",
        "koeln" => "koln",
        _ => token,
    }
}

/// Ismert városnév-exonymák a same-day detektor gyenge jelzéséhez: csak
/// ezeknél tekintjük a vezető token utáni eltérést fordításnak. A lista
/// szándékosan rövid és konzervatív (nem általános fuzzy egyezés).
fn exonym_token_pair(a: &str, b: &str) -> bool {
    const PAIRS: [(&str, &str); 12] = [
        ("praha", "prague"),
        ("munich", "munchen"),
        ("vienna", "wien"),
        ("rome", "roma"),
        ("lisbon", "lisboa"),
        ("copenhagen", "kobenhavn"),
        ("warsaw", "warszawa"),
        ("brussels", "bruxelles"),
        ("moscow", "moskva"),
        ("belgrade", "beograd"),
        ("bucharest", "bucuresti"),
        ("athens", "athina"),
    ];
    PAIRS
        .iter()
        .any(|(x, y)| (a == *x && b == *y) || (a == *y && b == *x))
}

fn token_equal(a: &str, b: &str) -> bool {
    let (a, b) = (expand_abbreviation(a), expand_abbreviation(b));
    if a == b {
        return true;
    }
    let (short, long) = if a.len() <= b.len() { (a, b) } else { (b, a) };
    // Rövidítés: legalább 5 karakteres tő, ami a másik előtagja.
    if short.len() >= 5 && long.starts_with(short) {
        return true;
    }
    // Egy elgéppelés (pl. „tbilisi" ↔ „tbiliszi"), csak hosszú tokeneken.
    if long.len() >= 6 && short.len() + 1 == long.len() {
        return edit_distance_one(short, long);
    }
    false
}

fn edit_distance_one(a: &str, b: &str) -> bool {
    let (a, b) = (a.as_bytes(), b.as_bytes());
    let (mut i, mut j, mut edits) = (0, 0, 0);
    while i < a.len() && j < b.len() {
        if a[i] == b[j] {
            i += 1;
            j += 1;
            continue;
        }
        edits += 1;
        if edits > 1 {
            return false;
        }
        if a.len() > b.len() {
            i += 1;
        } else {
            j += 1;
        }
    }
    edits + (a.len() - i) + (b.len() - j) <= 1
}

/// Két forrás-csapatnév nagy valószínűséggel ugyanaz a klub (S37b).
///
/// Önmagában nem dönt: csak a hívó kontextusával (verseny, nap, időpont)
/// együtt használható jelölésre, ezért a kanonikalizáló csak akkor linkel,
/// ha pontosan egy jelölt marad.
/// Korosztály-/női-jelölők levágása ("Germany U17" → "Germany", "Bodø / Glimt
/// (női)" → "Bodø / Glimt") — a források eltérően jelölik ugyanazt a csapatot.
/// Csak összehasonlításra használható, kanonikus név képzésére nem.
pub fn strip_age_markers(name: &str) -> String {
    strip_markers_impl(name, false)
}

/// A `SAME_TEAM_BOTH_SIDES` szabály kulcsa: a korosztály- és női jelölést
/// elhagyja, **kivéve** a `U23`-at. A U23 oldal a felnőtt csapat tartalék/B
/// oldala (Jong PSV, PSV B), nem ugyanaz a csapat, és valódi mérkőzést
/// játszhat a felnőtt csapat ellen (pl. KNVB Beker: Jong PSV – PSV 0–3).
/// A U17/U19/U21 korosztályjelölés viszont továbbra is azonos csapatra utal.
pub fn strip_age_markers_keep_u23(name: &str) -> String {
    strip_markers_impl(name, true)
}

fn strip_markers_impl(name: &str, keep_u23: bool) -> String {
    let folded = fold_keep_separators(name);
    folded
        .split_whitespace()
        .filter(|token| {
            let t = token.trim_matches(|c: char| !c.is_alphanumeric());
            if t.is_empty() {
                return false;
            }
            if keep_u23 && t == "u23" {
                return true;
            }
            let age = t.len() >= 2
                && t.starts_with('u')
                && t[1..].chars().all(|c| c.is_ascii_digit())
                && t.len() <= 3;
            !age && !matches!(t, "noi" | "women" | "womens" | "n")
        })
        .collect::<Vec<_>>()
        .join(" ")
}

/// Két név ugyanaz-e a korosztály-jelölés elhagyásával (S37c szigorú pár).
pub fn names_likely_same_ignoring_age(a: &str, b: &str) -> bool {
    let (sa, sb) = (strip_age_markers(a), strip_age_markers(b));
    !sa.is_empty() && !sb.is_empty() && names_likely_same(&sa, &sb)
}

/// Tartalékcsapat-jelölő token (II, 2, B).
fn is_reserve_marker(token: &str) -> bool {
    matches!(token, "ii" | "2" | "b")
}

/// Identitást hordozó jelölő: tartalék, korosztály vagy nem.
fn is_identity_marker(token: &str) -> bool {
    is_reserve_marker(token)
        || matches!(
            token,
            "u17" | "u18" | "u19" | "u20" | "u21" | "u23" | "under" | "w" | "women" | "noi" | "női"
        )
}

/// Két tokenlista csak a tartalékcsapat-jelölésben tér el (II <-> 2 <-> B).
/// A felnőtt és a tartalék csapatot nem teszi ekvivalenssé (mindkét oldalon
/// kell jelölő), és a korosztály-jelölést (U19/U20) sem érinti.
fn reserve_markers_equivalent(a: &[String], b: &[String]) -> bool {
    if a.len() != b.len() || a.is_empty() {
        return false;
    }
    let mut marker_diff = false;
    for (x, y) in a.iter().zip(b) {
        if x == y {
            continue;
        }
        if is_reserve_marker(x) && is_reserve_marker(y) {
            if marker_diff {
                return false;
            }
            marker_diff = true;
        } else {
            return false;
        }
    }
    marker_diff
}

/// Auto-merge-hez elég szigorú név-egyezés (S37c backfill).
///
/// A lazább [`names_likely_same`] prefix/elgépelés-szabályai nemzeti válogatottaknál
/// tévesen egyezhetnek ("Dominica" / "Dominican Republic"), ezért itt:
/// - a teljes (korosztály-jelölés nélküli) nevek fold-egyezése, vagy
/// - azonos tokenek halmaza/token-részhalmaz (exact token-egyezés), vagy
/// - többtokenes névnél pontosan egy eltérő token, ami legfeljebb 1 szerkesztés,
/// - egytokenes névnél a többtokenes másik fél monogramja ("TNS" = The New Saints).
pub fn names_strictly_same(a: &str, b: &str) -> bool {
    let (sa, sb) = (strip_age_markers(a), strip_age_markers(b));
    if sa.is_empty() || sb.is_empty() {
        return false;
    }
    if sa == sb {
        return true;
    }
    let (ta, tb) = (name_tokens(&sa), name_tokens(&sb));
    if ta.is_empty() || tb.is_empty() {
        return false;
    }
    // A token-egyezés a rövidítés-feloldást is használja (S43: "Sheffield Weds" =
    // "Sheffield Wednesday"), de a prefix/elgépelés-szabályokat nem, mert azok
    // országneveket nyelném el ("Dominica" / "Dominican Republic").
    let token_exact = |a: &str, b: &str| expand_abbreviation(a) == expand_abbreviation(b);
    let subset = |x: &[String], y: &[String]| x.iter().all(|t| y.iter().any(|o| token_exact(t, o)));
    if subset(&ta, &tb) || subset(&tb, &ta) {
        return true;
    }
    // Egytokenes oldal: monogram (pl. "tns" = the new saints).
    if ta.len() == 1 || tb.len() == 1 {
        let (short, long) = if ta.len() == 1 {
            (&ta, &tb)
        } else {
            (&tb, &ta)
        };
        if long.len() >= 2 {
            let initials: String = long
                .iter()
                .map(|t| t.chars().next().unwrap_or(' '))
                .collect();
            if short[0].len() >= 2 && short[0] == initials {
                return true;
            }
        }
        return false;
    }
    // Többtokenes: legfeljebb egy eltérő token, 1 szerkesztésnyi távolsággal.
    if ta.len() == tb.len() {
        let diffs: Vec<usize> = (0..ta.len()).filter(|&i| ta[i] != tb[i]).collect();
        if diffs.len() == 1 {
            let i = diffs[0];
            let (x, y) = (&ta[i], &tb[i]);
            if x.len().min(y.len()) >= 6 && token_equal(x, y) {
                return true;
            }
        }
    }
    false
}

pub fn names_likely_same(a: &str, b: &str) -> bool {
    NameKey::of(a).likely_same(&NameKey::of(b))
}

/// Előre számolt név-jellemzők (S307).
///
/// A napi duplikátum-detektor ugyanazokat a neveket páronként többször is
/// összeveti (a 2026-12-10-i mérés szerint ~119 millió pár), ezért a foldolást
/// és a tokenizálást soronként egyszer kell elvégezni. A [`NameKey::likely_same`]
/// pontosan a [`names_likely_same`] szabályait adja vissza; a szabad függvény
/// is ezen keresztül fut, így a két út nem tud eltérni.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NameKey {
    fold: String,
    /// Foldolt név megtartott szóközökkel (a vezető és záró tokenhez).
    fold_sep: String,
    tokens: Vec<String>,
    initials: String,
}

impl NameKey {
    pub fn of(name: &str) -> Self {
        let tokens = name_tokens(name);
        let initials = tokens
            .iter()
            .filter_map(|t| t.chars().next())
            .collect::<String>();
        Self {
            fold: fold_name(name),
            fold_sep: fold_keep_separators(name),
            tokens,
            initials,
        }
    }

    /// A név vezető tokenje (foldolt), ha van.
    pub fn lead(&self) -> Option<&str> {
        self.fold_sep.split_whitespace().next()
    }

    /// A név záró tokenje (foldolt), ha van — a tartalékcsapat-jelölőhöz
    /// („KFUM 2”, „Bærum II”).
    pub fn tail(&self) -> Option<&str> {
        self.fold_sep.split_whitespace().last()
    }

    /// Ugyanaz a szabály, mint a [`names_likely_same`]-nél: fold-egyezés,
    /// token-egyezés, token-részhalmaz vagy monogram.
    pub fn likely_same(&self, other: &Self) -> bool {
        if self.fold == other.fold {
            return true;
        }
        let (ta, tb) = (&self.tokens, &other.tokens);
        if ta.is_empty() || tb.is_empty() {
            return false;
        }
        if ta.len() == tb.len() && ta.iter().zip(tb.iter()).all(|(x, y)| token_equal(x, y)) {
            return true;
        }
        // Tartalékcsapat-jelölés: a források ugyanazt a csapatot "II", "2"
        // vagy "B" utótaggal is írják ("Benfica II" / "Benfica B"). Csak
        // akkor ekvivalens, ha **mindkét** oldalon van jelölő — a felnőtt
        // csapatot soha nem vonjuk össze a tartalékcsapattal.
        if reserve_markers_equivalent(ta, tb) {
            return true;
        }
        let subset = |x: &[String], y: &[String]| {
            x.iter()
                .all(|t| y.iter().any(|other| token_equal(t, other)))
        };
        if subset(ta, tb) || subset(tb, ta) {
            // A rövidebb név ne nyelje el a tartalék-, korosztály- vagy
            // nem-jelölőt: "Benfica" nem ugyanaz, mint "Benfica II" /
            // "Benfica U19" / "Benfica Women". A valódi névvariáns
            // ("Machida" / "Machida Zelvia") továbbra is egyezik.
            let (short, long) = if ta.len() <= tb.len() {
                (ta, tb)
            } else {
                (tb, ta)
            };
            let extra_has_marker = long
                .iter()
                .filter(|token| !short.iter().any(|s| token_equal(s, token)))
                .any(|token| is_identity_marker(token));
            if !extra_has_marker {
                return true;
            }
        }
        // „TNS" ↔ „The New Saints" mintájú monogram.
        (ta.len() == 1 && ta[0].len() >= 3 && other.initials == ta[0])
            || (tb.len() == 1 && tb[0].len() >= 3 && self.initials == tb[0])
    }

    /// A same-day review detektor szigorúbb név-egyezése: a `likely_same`-nel
    /// azonos, kivéve hogy a részhalmaz-egyezésnél a rövidebb tokenlista a
    /// hosszabb **előtagja** kell legyen, nem elég tetszőleges részhalmaz.
    /// Így a „Western Kentucky” / „Kentucky”, „Rkav Volendam” / „FC Volendam”,
    /// „Jong Almere City” / „Almere City” típusú, külön klubot jelölő
    /// vezető/kilógó tokenek nem okoznak téves same-day találatot.
    pub fn likely_same_prefixed(&self, other: &Self) -> bool {
        if self.fold == other.fold {
            return true;
        }
        let (ta, tb) = (&self.tokens, &other.tokens);
        if ta.is_empty() || tb.is_empty() {
            return false;
        }
        if ta.len() == tb.len() && ta.iter().zip(tb.iter()).all(|(x, y)| token_equal(x, y)) {
            return true;
        }
        if reserve_markers_equivalent(ta, tb) {
            return true;
        }
        let (short, long) = if ta.len() <= tb.len() {
            (ta, tb)
        } else {
            (tb, ta)
        };
        if !short.is_empty()
            && short.len() < long.len()
            && short
                .iter()
                .zip(long.iter())
                .all(|(x, y)| token_equal(x, y))
        {
            let extra = &long[short.len()..];
            if !extra.iter().any(|token| is_identity_marker(token)) {
                return true;
            }
        }
        // „TNS" ↔ „The New Saints" mintájú monogram.
        (ta.len() == 1 && ta[0].len() >= 3 && other.initials == ta[0])
            || (tb.len() == 1 && tb[0].len() >= 3 && self.initials == tb[0])
    }

    /// A `shares_distinctive_lead` kiegészítője: a vezető token egyezésén
    /// túl a többi token is kompatibilis (token_equal vagy ismert exonym
    /// pár, pl. Praha/Prague). A csak azonos város/állam-prefixet megosztó,
    /// de más klubot jelölő nevek (Gimnasia Concepción / Gimnasia Mendoza,
    /// Utah Tech / Utah State) így nem adnak gyenge találatot sem.
    pub fn same_after_lead(&self, other: &Self) -> bool {
        if self.tokens.len() != other.tokens.len() || self.tokens.is_empty() {
            return false;
        }
        self.tokens
            .iter()
            .zip(other.tokens.iter())
            .all(|(x, y)| x == y || token_equal(x, y) || exonym_token_pair(x, y))
    }

    /// Blokkoló kulcsok a névpár-jelöltek előszűréséhez (S328).
    ///
    /// Garancia: ha két `NameKey` között a `likely_same` vagy a
    /// `shares_distinctive_lead` kapcsolat fennáll, akkor a kulcshalmazuk
    /// metszete nem üres. A kulcsok csak előszűrésre valók; a végleges döntés
    /// továbbra is a `likely_same` / `shares_distinctive_lead` párja.
    pub fn blocking_keys(&self) -> Vec<String> {
        let mut keys = Vec::new();
        if self.fold.is_empty() {
            // Két üres foldolt név is egyezhet (`fold == fold`).
            keys.push("empty".to_string());
        } else {
            keys.push(format!("fold:{}", self.fold));
        }
        for token in &self.tokens {
            push_token_blocking_keys(&mut keys, token);
        }
        if let Some(lead) = self.lead()
            && !lead.is_empty()
        {
            // A `shares_distinctive_lead` a nyers vezető tokent hasonlítja.
            keys.push(format!("lead:{lead}"));
        }
        if !self.initials.is_empty() {
            // Monogram: az egy tokenes név tokenje = a másik initials mezője.
            keys.push(format!("tok:{}", self.initials));
        }
        keys.sort();
        keys.dedup();
        keys
    }
}

/// Egy token blokkoló kulcsai: pontos alak, rövidítés-bővítés, prefix (>=5)
/// és egy karakter törlése (edit-distance 1) — a `token_equal` minden ágához.
fn push_token_blocking_keys(keys: &mut Vec<String>, token: &str) {
    for value in [token, expand_abbreviation(token)] {
        if value.is_empty() {
            continue;
        }
        keys.push(format!("tok:{value}"));
        let chars: Vec<char> = value.chars().collect();
        if chars.len() >= 5 {
            let prefix: String = chars.iter().take(5).collect();
            keys.push(format!("tok:{prefix}"));
            for i in 0..chars.len() {
                let deleted: String = chars
                    .iter()
                    .enumerate()
                    .filter_map(|(j, c)| (i != j).then_some(*c))
                    .collect();
                if !deleted.is_empty() {
                    keys.push(format!("tok:{deleted}"));
                }
            }
        }
    }
}

#[cfg(test)]
mod s42_country_tests {
    use super::*;

    #[test]
    fn gb_home_nations_resolve_from_the_country_name() {
        assert_eq!(canonical_country_code_with_name("GB", "Anglia"), "GB-ENG");
        assert_eq!(canonical_country_code_with_name("GB", "England"), "GB-ENG");
        assert_eq!(canonical_country_code_with_name("GB", "Skócia"), "GB-SCT");
        assert_eq!(canonical_country_code_with_name("GB", "Wales"), "GB-WLS");
        assert_eq!(
            canonical_country_code_with_name("GB", "Észak-Írország"),
            "GB-NIR"
        );
        assert_eq!(
            canonical_country_code_with_name("GB", "Egyesült Királyság"),
            "GB"
        );
        assert_eq!(canonical_country_code_with_name("DE", "Németország"), "DE");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn club_token_key_is_deterministic_and_narrow() {
        // A források hol kiírják, hol nem a klub-szót: ugyanarra az exact kulcsra
        // kell jutni, de csak akkor, ha a klub-szó tényleg eltér.
        assert_eq!(
            fold_name_without_club_tokens("Perth Glory FC").as_deref(),
            Some("perthglory")
        );
        assert_eq!(
            fold_name_without_club_tokens("FC Barcelona").as_deref(),
            Some("barcelona")
        );
        assert_eq!(
            fold_name_without_club_tokens("AFC Bournemouth").as_deref(),
            Some("bournemouth")
        );
        // Változatlan név: nincs második kulcs.
        assert_eq!(fold_name_without_club_tokens("Perth Glory"), None);
        // Csak klub-szavak: nem ad üres kulcsot.
        assert_eq!(fold_name_without_club_tokens("FC"), None);
        // Korosztály- és tartalékjelölő nem klub-szó: nem tűnik el.
        assert_eq!(fold_name_without_club_tokens("Young Boys U19"), None);
        assert_eq!(fold_name_without_club_tokens("Young Boys II"), None);
    }

    #[test]
    fn reserve_markers_are_equivalent_only_on_both_sides() {
        // Ugyanaz a tartalékcsapat II/2/B jelöléssel.
        assert!(names_likely_same("Benfica II", "Benfica B"));
        assert!(names_likely_same("Sporting CP II", "Sporting CP 2"));
        assert!(names_likely_same("Jong AZ", "Jong AZ"));
        // Felnőtt vs tartalék: NEM ugyanaz.
        assert!(!names_likely_same("Benfica", "Benfica II"));
        assert!(!names_likely_same("Sporting CP", "Sporting CP B"));
        // Két külön tartalékjelölés (B vs C) nem ekvivalens.
        assert!(!names_likely_same("Benfica B", "Benfica C"));
        // Korosztály-jelölés nem tartalékjelölés.
        assert!(!names_likely_same("Benfica U19", "Benfica U20"));
        // A rövidebb név nem nyeli el a korosztály/nem jelölőt.
        assert!(!names_likely_same("Benfica", "Benfica U19"));
        assert!(!names_likely_same("Benfica", "Benfica Women"));
        // Valódi névvariáns (városnév) továbbra is egyezik.
        assert!(names_likely_same("Machida", "Machida Zelvia"));
        // Az "Under 19" írásmód is korosztály-jelölő: a felnőtt csapat
        // nem egyezik a korosztályos csapattal.
        assert!(!names_likely_same(
            "Feyenoord",
            "Feyenoord Rotterdam Under 19"
        ));
    }

    #[test]
    fn canonical_country_code_iso3_to_iso2() {
        for (iso3, iso2) in [
            ("ESP", "ES"),
            ("HUN", "HU"),
            ("CHL", "CL"),
            ("CHI", "CL"),
            ("ECU", "EC"),
            ("IND", "IN"),
            ("KEN", "KE"),
            ("MDA", "MD"),
            ("NIG", "NE"),
            ("PAN", "PA"),
            ("PAR", "PY"),
            ("PER", "PE"),
            ("SMR", "SM"),
            ("VEN", "VE"),
            ("BOT", "BW"),
            ("IDN", "ID"),
            ("MAS", "MY"),
            ("VIE", "VN"),
            ("ALB", "AL"),
            ("UAE", "AE"),
            ("FRA", "FR"),
            ("GER", "DE"),
            ("BRA", "BR"),
            ("JPN", "JP"),
            ("USA", "US"),
            ("MAR", "MA"),
            ("RSA", "ZA"),
        ] {
            assert_eq!(canonical_country_code(iso3), iso2, "{iso3}");
        }
    }

    #[test]
    fn canonical_country_code_keeps_iso2_and_home_nations() {
        assert_eq!(canonical_country_code("ES"), "ES");
        assert_eq!(canonical_country_code("gb"), "GB");
        assert_eq!(canonical_country_code("GBR"), "GB");
        assert_eq!(canonical_country_code("ENG"), "GB-ENG");
        assert_eq!(canonical_country_code("sco"), "GB-SCT");
        assert_eq!(canonical_country_code("WAL"), "GB-WLS");
        assert_eq!(canonical_country_code("NIR"), "GB-NIR");
        assert_eq!(canonical_country_code(" GB-ENG "), "GB-ENG");
        assert_eq!(canonical_country_code("gb-wls"), "GB-WLS");
        // 2-jegyű ISO-3166-2 alak -> kanonikus futball-alrégió kód (2026-12-26).
        assert_eq!(canonical_country_code("GB-EN"), "GB-ENG");
        assert_eq!(canonical_country_code("gb-en"), "GB-ENG");
        assert_eq!(canonical_country_code("GB-NI"), "GB-NIR");
        assert_eq!(canonical_country_code("gb-ni"), "GB-NIR");
        assert_eq!(canonical_country_code("GB-SCT"), "GB-SCT");
        assert_eq!(canonical_country_code("GB-NIR"), "GB-NIR");
        assert_eq!(canonical_country_code("INT"), "XX");
    }

    #[test]
    fn canonical_country_code_is_unknown_and_idempotent() {
        assert_eq!(canonical_country_code("zz"), "ZZ");
        assert_eq!(canonical_country_code("XY"), "XY");
        assert_eq!(canonical_country_code(""), "");
        assert_eq!(canonical_country_code("   "), "");
        for code in ["ESP", "ENG", "GB-ENG", "INT", "zz", "GBR"] {
            let once = canonical_country_code(code);
            assert_eq!(canonical_country_code(&once), once, "{code}");
        }
    }

    #[test]
    fn normalize_country_code_unchanged_by_storage_canonicalization() {
        // A tárolási kanonizálás nem írhatja át az identitás-összehasonlítás kulcsát.
        assert_eq!(normalize_country_code("ENG"), "ENG");
        assert_eq!(normalize_country_code("GB-ENG"), "GB");
        assert_eq!(normalize_country_code("ESP"), "ES");
        assert_eq!(normalize_country_code("INT"), "INT");
    }

    #[test]
    fn name_markers_detects_youth_and_women() {
        assert_eq!(
            name_markers("Bahrain U17"),
            NameMarkers {
                youth: true,
                female: false
            }
        );
        assert_eq!(
            name_markers("Hungary U-19"),
            NameMarkers {
                youth: true,
                female: false
            }
        );
        assert_eq!(
            name_markers("Iceland U 21"),
            NameMarkers {
                youth: true,
                female: false
            }
        );
        assert_eq!(
            name_markers("Germany Women"),
            NameMarkers {
                youth: false,
                female: true
            }
        );
        assert_eq!(
            name_markers("Bodø / Glimt (női)"),
            NameMarkers {
                youth: false,
                female: true
            }
        );
        assert_eq!(
            name_markers("Spain W"),
            NameMarkers {
                youth: false,
                female: true
            }
        );
        assert_eq!(name_markers("Bahrain"), NameMarkers::default());
        assert_eq!(name_markers("Wrexham"), NameMarkers::default());
        // A vietnámi „Nội" szó foldolva „noi", de nem női jelölő.
        assert_eq!(name_markers("Hà Nội FC"), NameMarkers::default());
        assert_eq!(name_markers("Công An Hà Nội"), NameMarkers::default());
        assert!(name_markers("Bahrain").is_empty());
        assert!(!name_markers("Bahrain U17").is_empty());
    }

    #[test]
    fn merge_name_markers_overrides_conflicting_context() {
        let base = IdentityContext {
            country_code: Some("BH".into()),
            gender: Some("male".into()),
            age_group: Some("senior".into()),
            branch: Some("senior".into()),
        };
        let (ctx, notes) = merge_name_markers("Bahrain U17", &base);
        assert_eq!(ctx.age_group.as_deref(), Some("youth"));
        assert_eq!(ctx.branch.as_deref(), Some("youth"));
        assert_eq!(ctx.gender.as_deref(), Some("male"));
        assert_eq!(ctx.country_code.as_deref(), Some("BH"));
        assert_eq!(
            notes.len(),
            2,
            "age_group és branch ellentmondás: {notes:?}"
        );
        assert!(
            notes
                .iter()
                .any(|n| n.contains("age_group: senior → youth"))
        );
        assert!(notes.iter().any(|n| n.contains("branch: senior → youth")));

        let empty = IdentityContext::default();
        let (ctx, notes) = merge_name_markers("Germany Women", &empty);
        assert_eq!(ctx.gender.as_deref(), Some("female"));
        assert_eq!(ctx.branch.as_deref(), Some("women"));
        assert!(ctx.age_group.is_none());
        assert!(
            notes.is_empty(),
            "hiányzó mezőnél nincs ellentmondás: {notes:?}"
        );

        // A válogatott női korosztályos neve: age_group youth, branch women.
        let (ctx, _) = merge_name_markers("Spain U19 W", &empty);
        assert_eq!(ctx.age_group.as_deref(), Some("youth"));
        assert_eq!(ctx.gender.as_deref(), Some("female"));
        assert_eq!(ctx.branch.as_deref(), Some("women"));
    }

    #[test]
    fn club_abbreviations_match_full_names() {
        assert!(names_likely_same("Sheffield Weds", "Sheffield Wednesday"));
        assert!(names_likely_same("Southend Utd", "Southend United"));
        assert!(names_likely_same("Ath Bilbao", "Athletic Bilbao"));
        // A rövidítés-feloldás nem nyeli el a valóban más nevet.
        assert!(!names_likely_same(
            "Sheffield United",
            "Sheffield Wednesday"
        ));
    }
}

/// Kupa-jellegű versenynév: ezekben a versenyekben a hazai bajnokságokkal
/// ellentétben külföldi (tengerentúli, meghívott) csapatok is indulhatnak.
pub fn looks_like_cup_competition(name: &str) -> bool {
    let folded = fold_name(name);
    [
        "cup", "kupa", "copa", "coupe", "taca", "trophy", "pokal", "pokale",
    ]
    .iter()
    .any(|marker| folded.contains(marker))
}
/// Cross-border liga tagországai: olyan bajnokság, amelyben több ország
/// klubjai is hazai pályán versenyeznek (MLS: US + CA; USL/NASL/NISA: US + CA + PR;
/// 1. Liga Classic [CH]: CH + LI; szingapúri Premier League: SG + JP + MY).
///
/// A `competition_country` akkor kell, ha a liga neve önmagában nem azonosítja
/// a versenyt ("Premier League" lehet angol vagy szingapúri). Ilyenkor a lista
/// csak a verseny országával együtt érvényes; `None` ország = nincs lista.
///
/// `None` = a verseny országa szerinti hazai bajnokság; ilyenkor a
/// FOREIGN_TEAMS_DOMESTIC_COMPETITION szabály a megszokott módon tüzel. A lista
/// azért explicit, mert adatból nem lehet megkülönböztetni a valódi cross-border
/// ligát a hibásan címkézett bajnokságtól — utóbbi épp az, amit a szabály el
/// akar kapni (pl. uruguayi párok a „LaLiga 2” alatt).
pub fn cross_border_member_countries(
    competition_name: &str,
    competition_country: Option<&str>,
) -> Option<&'static [&'static str]> {
    // A `fold_name` a szóközöket és írásjeleket eldobja: "MLS Next Pro" →
    // "mlsnextpro", "Major League Soccer" → "majorleaguesoccer".
    let folded = fold_name(competition_name).to_lowercase();
    if folded.starts_with("mls") || folded.contains("majorleaguesoccer") {
        // Az MLS-ben kanadai klubok (Toronto FC, CF Montréal, Vancouver
        // Whitecaps) és a kanadai tartalékcsapatok is a ligában versenyeznek.
        return Some(&["US", "CA"]);
    }
    // Észak-amerikai ligák: az amerikai bajnokságokban kanadai (Toronto II,
    // Vancouver Whitecaps II, Edmonton) és Puerto Ricó-i klubok is indulnak.
    if matches!(
        folded.as_str(),
        "uslchampionship" | "uslleagueone" | "uslleaguetwo" | "nasl" | "nisa" | "ussfdivision2"
    ) {
        return Some(&["US", "CA", "PR"]);
    }
    // A verseny-országhoz kötött esetek: a "Premier League" név önmagában
    // megtévesztő (egyezik az angol Premier League-gel), ezért csak a
    // verseny országával együtt fogadjuk el a tagország-listát.
    let country = competition_country
        .map(canonical_country_code)
        .unwrap_or_default();
    if country == "CH" && (folded.contains("ligaclassic") || folded.contains("ligainterregional")) {
        // Liechtensteini klubok a svájci ligarendszerben.
        return Some(&["CH", "LI"]);
    }
    if country == "SG"
        && (folded.contains("premierleague") || folded.contains("singaporepremierleague"))
    {
        // Albirex Niigata S (JP) és Harimau Muda (MY) a szingapúri ligában.
        return Some(&["SG", "JP", "MY"]);
    }
    None
}

#[cfg(test)]
mod cross_border_tests {
    use super::cross_border_member_countries;

    #[test]
    fn mls_is_cross_border_us_ca() {
        for name in ["MLS", "MLS Next Pro", "Major League Soccer"] {
            assert_eq!(
                cross_border_member_countries(name, None),
                Some(&["US", "CA"][..]),
                "{name}"
            );
        }
    }

    #[test]
    fn north_american_leagues_allow_canada_and_puerto_rico() {
        for name in ["USL Championship", "USL League One", "NASL", "NISA"] {
            assert_eq!(
                cross_border_member_countries(name, Some("US")),
                Some(&["US", "CA", "PR"][..]),
                "{name}"
            );
        }
    }

    #[test]
    fn swiss_lower_leagues_allow_liechtenstein() {
        for name in ["1. Liga Classic", "2. Liga Interregional"] {
            assert_eq!(
                cross_border_member_countries(name, Some("CH")),
                Some(&["CH", "LI"][..]),
                "{name}"
            );
            assert_eq!(
                cross_border_member_countries(name, Some("DE")),
                None,
                "{name}"
            );
        }
    }

    #[test]
    fn singapore_premier_league_allows_japan_and_malaysia() {
        for name in ["Premier League", "Singapore Premier League"] {
            assert_eq!(
                cross_border_member_countries(name, Some("SG")),
                Some(&["SG", "JP", "MY"][..]),
                "{name}"
            );
            // Ugyanaz a név angol bajnokságként nem cross-border.
            assert_eq!(
                cross_border_member_countries(name, Some("GB")),
                None,
                "{name}"
            );
            assert_eq!(cross_border_member_countries(name, None), None, "{name}");
        }
    }

    #[test]
    fn domestic_leagues_are_not_cross_border() {
        for name in ["LaLiga 2", "Serie B", "Canadian Championship", "Bundesliga"] {
            assert_eq!(
                cross_border_member_countries(name, Some("DE")),
                None,
                "{name}"
            );
        }
    }
}

#[cfg(test)]
mod cup_name_tests {
    use super::looks_like_cup_competition;

    #[test]
    fn cup_names_are_recognised() {
        assert!(looks_like_cup_competition("Coupe de France"));
        assert!(looks_like_cup_competition("Taca de Portugal"));
        assert!(looks_like_cup_competition("FA Kupa"));
        assert!(looks_like_cup_competition("Copa de la Reina"));
        assert!(!looks_like_cup_competition("Premier League"));
        assert!(!looks_like_cup_competition("LaLiga 2"));
    }
}

/// Megjelenítési név tisztítása a forrásból jövő névhez.
///
/// A nyers forrásnevek néha vezérlő- vagy formázókaraktert tartalmaznak (mért
/// eset: form feed a szó közepén). Ezek a megjelenítést és a sor-alapú
/// exportokat is elrontják, ezért itt kivágjuk őket, és a whitespace-t
/// egyetlen szóközre vonjuk össze.
pub fn sanitize_display_name(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut last_space = false;
    for ch in raw.chars() {
        if matches!(
            ch,
            '\n' | '\r' | '\t' | '\u{000b}' | '\u{2028}' | '\u{2029}'
        ) {
            if !out.is_empty() && !last_space {
                out.push(' ');
                last_space = true;
            }
            continue;
        }
        if ch.is_control() || ch == '\u{feff}' {
            continue;
        }
        if ch.is_whitespace() {
            if !out.is_empty() && !last_space {
                out.push(' ');
                last_space = true;
            }
            continue;
        }
        out.push(ch);
        last_space = false;
    }
    out.trim().to_string()
}

/// Helyettesítő/placeholder csapatnév vagy meccs-sor (NEM valós csapat):
/// `4th ranked`, `5th ranked`, `TBD Home`, `TBD Away`, `TBD`, `to be determined`,
/// `winner of ...`, `loser of ...`, `winner/loser of ...`, `winner / loser of ...`.
/// `canonical_match_id` null ÖNMAGÁBAN nem elég; a név az.
pub fn is_placeholder_team_name(name: &str) -> bool {
    let n = name.trim().to_ascii_lowercase();
    if n.is_empty() {
        return false;
    }
    const EXACT: &[&str] = &["tbd home", "tbd away", "tbd", "to be determined"];
    if EXACT.contains(&n.as_str()) {
        return true;
    }
    // Bármely sorszámos helyezés-placeholder: `1st ranked` … `8th ranked`.
    // A fotmob a liga-rájátszás mind a nyolc párosát így nevezi, ezért a
    // korábbi `4th/5th ranked` felsorolás nem volt elég (2026-11-25/28-i
    // Liga MX negyeddöntők: 1st…8th ranked sorok).
    if let Some((ordinal, rest)) = n.split_once(' ')
        && rest.trim() == "ranked"
        && is_ordinal_number(ordinal)
    {
        return true;
    }
    n.starts_with("winner of ")
        || n.starts_with("loser of ")
        || n.starts_with("winner/loser of ")
        || n.starts_with("winner / loser of ")
        || n.starts_with("winner/loser ")
        || n.starts_with("winner / loser ")
}

/// Angol sorszám (`1st`, `2nd`, `3rd`, `4th`, …): számjegyek + st/nd/rd/th.
fn is_ordinal_number(s: &str) -> bool {
    let digits = s
        .strip_suffix("st")
        .or_else(|| s.strip_suffix("nd"))
        .or_else(|| s.strip_suffix("rd"))
        .or_else(|| s.strip_suffix("th"));
    matches!(digits, Some(d) if !d.is_empty() && d.chars().all(|c| c.is_ascii_digit()))
}

#[cfg(test)]
mod blocking_key_tests {
    use super::NameKey;

    fn shares_blocking_key(a: &str, b: &str) -> bool {
        let ka = NameKey::of(a);
        let kb = NameKey::of(b);
        let ka_keys = ka.blocking_keys();
        let kb_keys = kb.blocking_keys();
        ka.likely_same(&kb) && ka_keys.iter().any(|k| kb_keys.contains(k))
    }

    #[test]
    fn blocking_keys_never_miss_a_likely_same_pair() {
        for (a, b) in [
            ("Feyenoord", "Feyenoord Rotterdam"),
            ("The New Saints", "TNS"),
            ("Tbilisi", "Tbiliszi"),
            ("Sheffield Weds", "Sheffield Wednesday"),
            ("Benfica II", "Benfica B"),
            ("Machida", "Machida Zelvia"),
            ("Manchester United", "Manchester United FC"),
        ] {
            assert!(
                shares_blocking_key(a, b),
                "a blokkoló kulcsoknak fedniük kell: {a} / {b}"
            );
        }
    }
}

#[cfg(test)]
mod placeholder_team_name_tests {
    use super::is_placeholder_team_name;

    #[test]
    fn placeholder_names_detected() {
        for n in [
            "1st ranked",
            "2nd ranked",
            "3rd ranked",
            "4th ranked",
            "5th ranked",
            "6th ranked",
            "7th ranked",
            "8th ranked",
            "TBD Home",
            "TBD Away",
            "TBD",
            "to be determined",
            "Winner of Group A",
            "loser of match 12",
            "winner/loser of R1",
            "Winner / Loser of QF",
            "  4th Ranked  ",
            "8TH RANKED",
        ] {
            assert!(is_placeholder_team_name(n), "{n}");
        }
    }

    #[test]
    fn real_teams_not_placeholder() {
        for n in [
            "Wake Forest",
            "Saint Louis",
            "West Ham United",
            "4th ranked FC",
            "ranked",
            "st ranked",
            "TBD United",
            "",
        ] {
            assert!(!is_placeholder_team_name(n), "{n}");
        }
    }
}
