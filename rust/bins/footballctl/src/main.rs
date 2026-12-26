use std::collections::HashMap;
use std::path::PathBuf;

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, TimeZone, Utc};
use clap::{Parser, Subcommand, ValueEnum};
#[cfg(feature = "obscura")]
use football_domain::policy::Transport;
use football_domain::trust::{ODDS_TOLERANCE_DEFAULT, OddsTrustState};
use football_ingest::adapter::SourceAdapter;
use football_ingest::canonicalize::Canonicalizer;
use football_ingest::demo::DemoAdapter;
use football_ingest::fetch::{Fetchers, FixtureFetcher};
use football_ingest::fixture::{FixtureAdapter, FixtureSource};
use football_ingest::footballdata::FootballdataAdapter;
use football_ingest::fotmob::FotMobAdapter;
use football_ingest::http::RustHttpFetcher;
use football_ingest::openfoot::OpenFootAdapter;
use football_ingest::soccerway::SoccerwayAdapter;
use football_storage::object_store::ObjectStore;
use football_storage::repositories::audit as audit_repo;
use football_storage::repositories::competition_merge;
use football_storage::repositories::daily_report_html::write_report_html;
use football_storage::repositories::day::{DayFilter, fetch_day};
use football_storage::repositories::identity as identity_repo;
use football_storage::repositories::identity_merge;
use football_storage::repositories::referee_merge;
use football_storage::repositories::trust;
use football_storage::repositories::worker as worker_repo;
use football_verification::conflict::load_resolved_fields;
use football_verification::engine::{VerificationContext, VerificationEngine};
use football_verification::gate::evaluate_and_persist_gate;
use football_verification::odds::evaluate_odds_trust;
use football_verification::persist::persist_report;
use football_verification::rules::default_rules;
use football_worker::runner;
use sqlx::postgres::PgPoolOptions;
use tracing_subscriber::EnvFilter;
use uuid::Uuid;

mod backfill_commands;
mod competitions;
mod dedupe_commands;
mod identity_commands;
mod incident_import;
mod issues;
mod match_insight_import;
mod player_import;
mod prediction_compare;
mod prediction_fit;
mod prediction_measure;
mod referee_alias_seed;
mod research_match_link;
mod research_odds_import;
mod result_fill;
mod round_label;
mod rounds;
mod season_stats_import;
mod statsinfo_import;
mod team_stats_import;
mod tipplap_replay;
mod v1_import_runner;
mod worker_commands;

/// S2b-2: a TRUST_LEVEL + odds trust szabálykészlet verziója (a tickével azonos).
const RULE_SET_VERSION: &str = "verification-1.4";

#[derive(Parser)]
#[command(name = "footballctl")]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum IssuesAction {
    /// Egy nap hiányjeleinek rögzítése (dry-run alapból, auditált).
    Detect {
        #[arg(long)]
        date: NaiveDate,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
}

#[derive(Subcommand)]
enum KittyBotAction {
    /// Kiválasztás és rögzítés egy napra (virtuális egységek).
    Generate {
        #[arg(long)]
        date: NaiveDate,
        #[arg(long, default_value_t = 24)]
        fresh_hours: i64,
    },
    /// Lezárás: eredményekből nyeremény, portfólió és tanulási napló.
    Settle {
        #[arg(long)]
        date: NaiveDate,
    },
    /// Olvasó összefoglaló.
    Day {
        #[arg(long)]
        date: NaiveDate,
    },
    /// Szabály-replay: a régi napokat a jelenlegi szabállyal újraszámolja.
    Replay {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
    },
    /// Kitti Labor riport: a tárolt kitti_lab.* futások és kar-verdiktek.
    LabReport {
        /// Hány nap futásait listázza (alap: 3).
        #[arg(long, default_value_t = 3)]
        days: i64,
        /// Minden scope listázása (alap: csak az `all` futások).
        #[arg(long, default_value_t = false)]
        all_scopes: bool,
    },
    /// Kitti Labor: olvasó backtest a történelmi predikciókon és a kickoff
    /// előtti piaci árakon (stratégia-karok, lapos tét, edge-kapu nélkül).
    Lab {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        /// Modellverzió (alap: a legfrissebb az analytics.prediction-ben).
        #[arg(long)]
        model_version: Option<String>,
        /// Piacok vesszővel elválasztva (alap: a 7 árazott piac; odd_even egyelőre nincs).
        #[arg(
            long,
            default_value = "1x2,ou,btts,dc,dnb,home_clean_sheet,away_clean_sheet"
        )]
        markets: String,
        /// Az eredmény tárolása a kitti_lab.* sémába (alap: csak kiírja).
        #[arg(long, default_value_t = false)]
        apply: bool,
        /// A kitti_lab.run napja `--apply` esetén (alap: mai helyi dátum).
        #[arg(long)]
        run_date: Option<NaiveDate>,
    },
    /// Kitti Labor „5 Best of”: napi top 5 tipp (1,50–2,00 odds) és a
    /// kombinált szelvény sikerességének backtestje / riportja.
    BestOf {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        /// Modellverzió (alap: a legfrissebb az analytics.prediction-ben).
        #[arg(long)]
        model_version: Option<String>,
        /// A napi szelvények és az összesítő tárolása a kitti_lab.best_of_* táblákba.
        #[arg(long, default_value_t = false)]
        apply: bool,
        /// A futás napja `--apply` esetén (alap: mai helyi dátum).
        #[arg(long)]
        run_date: Option<NaiveDate>,
        /// Lábankénti részletek kiírása.
        #[arg(long, default_value_t = false)]
        details: bool,
        /// A stratégia-változatok (5, 3 és napi 1 láb) egymás melletti
        /// mérése ugyanazon a mintán; csak kiír, nem tárol.
        #[arg(long, default_value_t = false)]
        variants: bool,
    },
}

#[derive(Subcommand)]
enum DedupeAction {
    /// Duplikált kanonikus meccsek merge-e egy napon (dry-run alapból).
    Matches {
        #[arg(long)]
        date: NaiveDate,
        /// Opcionális tartomány-vég (backfill-takarítás).
        #[arg(long)]
        to: Option<NaiveDate>,
        /// Tényleges végrehajtás (alapból csak terv).
        #[arg(long)]
        apply: bool,
        /// Elavult névváltozatok `|`-vel elválasztva: a túlélő az a sor,
        /// amelyik NEM ezek közül való (egyébként a legkorábbi sor).
        #[arg(long)]
        deny: Option<String>,
    },
    /// S96: cross-source csapatnév-változatból keletkezett duplikátumok
    /// (azonos kickoff + foldolt versenynév + státusz + eredmény, az egyik
    /// oldalon azonos csapat-entitás, a másikon hasonló nevű, azonos
    /// kontextusú csapat). `--apply` esetén a csapat-entitások és a
    /// fixture-ök is merge-elődnek. Dry-run alapból.
    Aliases {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        /// Tényleges végrehajtás (alapból csak terv).
        #[arg(long)]
        apply: bool,
        /// Az eltérő csapatnevek foldolt hasonlóságának alsó korlátja.
        #[arg(long, default_value_t = 0.55)]
        min_similarity: f64,
    },
    /// S37c: név-variáns duplikátumok egy napon (legfeljebb 12 órás
    /// kickoff-különbség, de forrásonként eltérő csapatnév). Alapból csak azonos
    /// versenyen belül; `--cross-competition` kapcsolóval a különböző
    /// verseny-entitások alatti sorok is (azonos normalizált ország +
    /// csapat-kontextus mellett). A szigorú `matches` parancs ezeket nem látja;
    /// dry-run alapból.
    Variants {
        #[arg(long)]
        date: NaiveDate,
        /// Opcionális záró nap: a `--date` és `--to` közötti teljes tartományt
        /// vizsgálja (a naponkénti ±1 napos ablak helyett). Hasznos a heti
        /// átvizsgáláshoz.
        #[arg(long)]
        to: Option<NaiveDate>,
        /// Tényleges végrehajtás (alapból csak terv).
        #[arg(long)]
        apply: bool,
        /// Kézi döntés: lazább név-ellenőrzés (12 órás kickoff-ablak,
        /// fordítható pár). Csak tudatos használatra.
        #[arg(long)]
        allow_loose: bool,
        /// Különböző verseny-entitások alatti sorok párosítása is (pl. Cymru
        /// Premier vs tévesen "Premier League" alá sorolt walesi sor). Csak
        /// egyező normalizált verseny-ország és egyező csapat-kontextus mellett.
        /// Alapból kikapcsolva.
        #[arg(long)]
        cross_competition: bool,
    },
    /// S270: verseny-független, azonos napos csapatpár-jelöltek (dry-run, csak
    /// jelzés). Fold/prefix/token alapon párosít, a különböző verseny-entitások
    /// alatti sorokat is látja (pl. „Champions League” / „UEFA Champions League”),
    /// és a fordított városnevet gyenge jelöltként adja vissza. **Nincs merge:**
    /// a döntés a `dedupe variants` / `dedupe pair` / emberi review kezében van.
    SameDay {
        #[arg(long)]
        date: NaiveDate,
        /// Opcionális záró nap (tartomány).
        #[arg(long)]
        to: Option<NaiveDate>,
    },
    /// Kézi, ellenőrzött pár merge: a megadott két meccs közül a `survivor`
    /// marad, a `duplicate` archiválva törlődik. Csak akkor használd, ha a
    /// pár valóban ugyanaz a fixture (pl. eltérő verseny-entitás miatt maradt ki).
    Pair {
        #[arg(long)]
        survivor: Uuid,
        #[arg(long)]
        duplicate: Uuid,
        #[arg(long)]
        note: String,
    },
    /// S26: fixture-szintű rekonciliáció — azonos verseny+szezon+csapat-pár+
    /// UTC-nap, eltérő kickoff (v1 import vs footballdata). Auto-merge csak
    /// azonos orientációnál és egyező (vagy egyik oldalon hiányzó) eredménynél;
    /// a kockázatos párok listázódnak, nem íródnak. Dry-run alapból.
    Fixtures {
        #[arg(long)]
        from: Option<NaiveDate>,
        #[arg(long)]
        to: Option<NaiveDate>,
        /// Verseny kanonikus neve (pontos egyezés).
        #[arg(long)]
        competition: Option<String>,
        #[arg(long)]
        apply: bool,
        /// Merge-ek felső korlátja (kötegelt futtatáshoz).
        #[arg(long)]
        limit: Option<usize>,
        /// Felülvizsgált kockázatos párok merge-e: a megadott indoklás
        /// az archívumba kerül. Csak akkor használd, ha a források
        /// közül a túlélő eredményét külső bizonyítékkal ellenőrizted.
        #[arg(long)]
        review_note: Option<String>,
    },
}

/// A `footballctl integrity-check` célzott ellenőrzései. Mindegyik ugyanazt
/// a storage-függvényt hívja, mint a teljes `integrity` riport mutatója.
#[derive(Clone, Copy, Debug, ValueEnum)]
enum IntegrityCheck {
    /// Aktív match-ref nem létező meccsre (active_match_refs_without_match).
    MatchRefs,
}

#[derive(Subcommand)]
enum CompetitionsAction {
    /// S42: a forrás-szavazatokból javítja a versenyek országát, a versenynevet
    /// és a rossz országú meccseket a helyes cél-versenybe/szezonba sorolja át.
    /// Alapból dry-run (csak riport); `--apply` egy tranzakcióban ír, minden
    /// változás `ops.audit_event` sort kap.
    RepairCountries {
        /// A helyi (Europe/Budapest) intervallum első napja, zárt.
        #[arg(long)]
        from: NaiveDate,
        /// Az intervallum utolsó napja, zárt.
        #[arg(long)]
        to: NaiveDate,
        /// Tényleges végrehajtás (alapból csak terv).
        #[arg(long)]
        apply: bool,
    },
}

#[derive(Subcommand)]
enum Command {
    Migrate,
    IngestFixture {
        #[arg(long)]
        path: PathBuf,
    },
    Day {
        #[arg(long)]
        date: NaiveDate,
        #[arg(long, default_value_t = false)]
        include_all: bool,
    },
    /// Piac-adatok minőségi ellenőrzése egy napra (modell, Forebet, odds, hit).
    MarketCheck {
        #[arg(long)]
        date: NaiveDate,
    },
    /// Napi részletes áttekintő HTML-fájlba (minden nap és piac, Átlag % szerint).
    DailyReport {
        #[arg(long)]
        date: NaiveDate,
        #[arg(long)]
        out: Option<PathBuf>,
    },
    Doctor,
    Worker {
        #[command(subcommand)]
        action: WorkerAction,
    },
    Identity {
        #[command(subcommand)]
        action: IdentityAction,
    },
    /// S198: shadow predikciók as-of EB-illesztésből (`--apply` nélkül nem ír).
    PredictionFit {
        #[arg(long)]
        date: NaiveDate,
        /// Backtest: a becslés cutoffja; ekkor a modellverzió `-bt-{dátum}` utótagot kap.
        #[arg(long)]
        as_of: Option<NaiveDate>,
        #[arg(long, default_value_t = false)]
        apply: bool,
        /// S232: a Dixon–Coles rho illesztése a becslési ablakból.
        #[arg(long, default_value_t = false)]
        fit_rho: bool,
        /// Új modellverzió: hőmérséklet-scaling a valószínűségekre (p^(1/T), T piaconként mért).
        #[arg(long, default_value_t = false)]
        calibrate: bool,
        /// 2026-12-16: ellenfél-korrigált (IPF) erőbecslés — a fit_lambdas
        /// ligaátlagba zsugorító hibája ellen (Brier 0.2139 -> 0.2080).
        /// ALAPBÓL BE: a méréssel igazolt jobb modell; `--no-opp`-tal kapcsolható ki.
        #[arg(long = "no-opp", default_value_t = false)]
        no_opp: bool,
    },
    /// S211: hiányzó fordulószámok pótlása research obszervációkból.
    RoundsBackfill {
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// Auditált kézi fordulócímke-revízió (forrás nélküli hiány esetén).
    /// Alapból dry-run; csak akkor ír, ha a forrás más úton egyértelmű.
    RoundLabel {
        #[arg(long)]
        date: chrono::NaiveDate,
        #[arg(long)]
        competition: String,
        #[arg(long)]
        round: String,
        #[arg(long)]
        reason: String,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// S196: as-of mérési snapshot a piaci oddsokra (shadow, `--apply` nélkül nem ír).
    PredictionMeasure {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        /// Mérendő modellverzió (alap: market-shin-v1).
        #[arg(long)]
        model_version: Option<String>,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// Napi előrejelzés a közelgő meccsekre (gólpiacok + sárgalap + szöglet)
    /// ugyanazzal a motorral, mint a worker napi futása (`--apply` nélkül nem ír).
    ForecastRun {
        /// Előretekintő ablak órában (alap: 48).
        #[arg(long)]
        hours: Option<i64>,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// Saját előrejelzés és Forebet összehasonlítása a közös meccseken.
    PredictionCompareForebet {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        /// Modellverzió (alap: a napi előrejelzés verziója).
        #[arg(long)]
        model_version: Option<String>,
        /// Meccsenkénti részletes lista a piacokról.
        #[arg(long, default_value_t = false)]
        details: bool,
        /// As-of backtest: naponta újraszámolt modell a tárolt predikciók helyett.
        #[arg(long, default_value_t = false)]
        backtest: bool,
    },
    /// Kitti Bot: teszt fogadórendszer kiválasztás, validáció, portfólió.
    KittyBot {
        #[command(subcommand)]
        action: KittyBotAction,
    },
    /// S170: hiányjelek rögzítése az ops.issue táblába.
    Issues {
        #[command(subcommand)]
        action: IssuesAction,
    },
    Asset {
        #[command(subcommand)]
        action: AssetAction,
    },
    Dedupe {
        #[command(subcommand)]
        action: DedupeAction,
    },
    /// Teljes adatrendszer-naplózás: ország/verseny/szezon katalógus és
    /// hibák/hiányok. Alapból dry-run; --apply az ops.data_catalog_log-ba naplóz.
    DataCatalog {
        #[arg(long)]
        country: Option<String>,
        #[arg(long)]
        competition: Option<Uuid>,
        #[arg(long)]
        from: Option<NaiveDate>,
        #[arg(long)]
        to: Option<NaiveDate>,
        /// Szintenkénti sorlétszám (1..5000); az alapértelmezés a teljes naplóhoz elég.
        #[arg(long, default_value_t = 5000)]
        limit: i64,
        #[arg(long, default_value_t = false)]
        apply: bool,
        #[arg(long, default_value_t = false)]
        json: bool,
    },
    /// Forebet-illeszkedés napi ellenőrzése és naplózása (ország/verseny nélkül):
    /// unlinked match, hiányzó forebet insight, függő csapat-review, lemondott
    /// vagy date_only sor. Alapból dry-run; --apply naplóz (forebet_alignment_log
    /// + ops.issue + audit_event).
    ForebetAudit {
        #[arg(long)]
        date: Option<NaiveDate>,
        #[arg(long, default_value_t = false)]
        apply: bool,
        #[arg(long, default_value_t = false)]
        json: bool,
    },
    /// S47: heti duplikátum- és konzisztencia-audit (read-only); találat esetén exit 1.
    Audit {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        /// Gép-olvasható JSON a magyar összefoglaló helyett.
        #[arg(long, default_value_t = false)]
        json: bool,
    },
    /// S42: verseny-ország javítás a kiválasztott kickoff-megfigyelésekből.
    Competitions {
        #[command(subcommand)]
        action: CompetitionsAction,
    },
    /// Napi lefedettségi riport (S64): meccs, eredmény, odds, logó, hiányok.
    CoverageDay {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
    },
    /// Liga-szezon lefedettségi riport (S23).
    Coverage {
        /// Csak ettől a szezon-kezdőévtől (pl. 2015).
        #[arg(long)]
        from: Option<i32>,
        /// Csak eddig a szezon-kezdőévig.
        #[arg(long)]
        to: Option<i32>,
        /// Listázott szezonok felső korlátja (alap: 300, a legnagyobb szezonok).
        #[arg(long, default_value_t = 300)]
        limit: i64,
        /// Csak ez a verseny (pontos név).
        #[arg(long)]
        competition: Option<String>,
    },
    /// S216: feloldatlan cross-source duplikátumok rendezése — a `date_only`
    /// placeholder sorok `canceled`re állítása audit eventtel. Dry-run alapból.
    DuplicatesResolve {
        #[arg(long)]
        from: Option<NaiveDate>,
        #[arg(long)]
        to: Option<NaiveDate>,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// Napi integritás-riport (read-only): duplikátumok, árva hivatkozások,
    /// review/gate/job/breaker állomány. Kemény hiba esetén exit 1.
    Integrity {
        #[arg(long)]
        from: Option<NaiveDate>,
        #[arg(long)]
        to: Option<NaiveDate>,
        #[arg(long, default_value_t = false)]
        json: bool,
    },
    /// Gyors, célzott integritás-ellenőrzés a teljes riport nélkül.
    /// Nem 0 értéknél exit 1.
    IntegrityCheck {
        #[arg(value_enum)]
        check: IntegrityCheck,
    },
    /// Saját Elo-számítás a lezárt meccsekből (fact.club_elo, own-elo).
    Elo {
        /// A pillanatkép dátuma (alap: ma).
        #[arg(long)]
        as_of: Option<NaiveDate>,
    },
    /// Adatbázis-állapot riport: liga/ország/szezon bontás, minőségi mutatók.
    DataStatus {
        #[arg(long)]
        from: Option<NaiveDate>,
        #[arg(long)]
        to: Option<NaiveDate>,
        #[arg(long, default_value_t = 80)]
        top: i64,
    },
    /// Meccsek újraellenőrzése a tárolt megfigyelésekből (fetch nélkül).
    Reverify {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long)]
        limit: Option<i64>,
    },
    /// Auditált kézi eredmény-pótlás hálózatos forrásból (S263). Alapból dry-run.
    ResultFill {
        #[arg(long)]
        match_id: Uuid,
        #[arg(long)]
        home_ft: i16,
        #[arg(long)]
        away_ft: i16,
        /// Forrás URL és indoklás (kötelező, min. 10 karakter).
        #[arg(long)]
        note: String,
        #[arg(long)]
        apply: bool,
    },
    /// Research meccs-insight szekciók importja a már tárolt JSON-ekből,
    /// hálózat nélkül. Alapból dry-run; auditált upsert.
    MatchInsightImport {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long)]
        apply: bool,
    },
    /// S276: research események offline visszatöltése a helyi JSON-ekből.
    /// Alapból dry-run; apply-val auditált, forrásonkénti teljes csere.
    IncidentImport {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long)]
        apply: bool,
    },
    /// Auditált season-stats import a match_insight.season_stats JSON-ból a
    /// fact.season_team_stats táblába, hálózat nélkül. Alapból dry-run;
    /// napi bontás, exact season_id/team_id párosítás, ON CONFLICT DO NOTHING,
    /// apply-nál tábla-backup. (match_team_stats / season_player_stats érintetlen.)
    SeasonStatsImport {
        #[arg(long)]
        apply: bool,
    },
    /// Auditált bíró-alias seeding (S-szelet B): identity.alias sorok
    /// kizárólag evidence-alapú pontos (foldolt) egyezésre egy referee-entitásra;
    /// ambiguous/no-match -> pending review; nincs fuzzy, nincs kitalált egyezés;
    /// research megjelenítés + core.match.referee_entity_id érintetlen. Dry-run alap.
    RefereeAliasSeed {
        #[arg(long)]
        apply: bool,
    },
    /// Játékosadatok importja a már tárolt helyi research JSON-ekből,
    /// hálózat nélkül. Alapból dry-run; csak stabil forrás-ID alapján hoz létre
    /// játékosentitást (exact_external_id, nincs fuzzy merge).
    PlayerImport {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long)]
        apply: bool,
    },
    /// Research ESPN meccs-dokumentumok determinisztikus kotese a kanonikus
    /// meccsekhez (exact kickoff + csapatnevek, vagy azonos helyi nap +
    /// date_only kanonikus placeholder). Alapbol dry-run.
    ResearchMatchLink {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// Research team_statistics teljes numerikus blokkja a fact.match_team_stats
    /// taraba a helyi JSON-ekbol, halozat nelkul. Alapbol dry-run.
    TeamStatsImport {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// Research LiveScore/Forebet detail odds-markets visszatöltése a
    /// fact.odds_quote táblába, helyi JSON-ekből, stabil ref-kötéssel. Alapból dry-run.
    ResearchOddsImport {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long, default_value_t = false)]
        apply: bool,
    },
    /// statsinfo.co statisztika-enrichment a meglévő kanonikus meccsekhez:
    /// letölti a napi feedet és a befejezett meccsek részleteit, majd a
    /// `fact.match_stats` / `fact.match_team_stats` táblákba ír. Alapból
    /// dry-run (nem ír); a link fail-closed, csak 1 kanonikus meccsre.
    StatsinfoImport {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long, default_value_t = false)]
        apply: bool,
        /// Egy napon belül legfeljebb ennyi befejezett meccs feldolgozása.
        #[arg(long)]
        limit: Option<usize>,
    },
    /// Tipplap replay: a már tárolt nyers HTML újrafeldolgozása a jelenlegi
    /// parserrel, hálózati kérés nélkül. Alapból dry-run.
    TipplapReplay {
        #[arg(long)]
        from: NaiveDate,
        #[arg(long)]
        to: NaiveDate,
        #[arg(long)]
        apply: bool,
    },
    /// Konfliktusok listája (alap: feloldatlan).
    Conflicts {
        #[arg(long, default_value = "unresolved")]
        status: String,
        #[arg(long, default_value_t = 50)]
        limit: i64,
    },
    /// Konfliktus tételes feloldása: a győztes megfigyelés a meccs
    /// provenance-láncából származzon; minden döntés auditált.
    ResolveConflict {
        #[arg(long)]
        match_id: Uuid,
        #[arg(long, default_value = "match")]
        field: String,
        #[arg(long)]
        winner: Uuid,
        #[arg(long)]
        reason: String,
    },
    /// Kickoff kiválasztása a meccs provenance-láncából (auditált revízió).
    KickoffSelect {
        #[arg(long)]
        match_id: Uuid,
        #[arg(long)]
        observation_id: Uuid,
        #[arg(long)]
        reason: String,
    },
    /// Történelmi backfill jobok tervezése (S23).
    Backfill {
        #[command(subcommand)]
        action: BackfillAction,
    },
    /// Helyi AI (Magnitude + SearXNG) hívások; nem igényel adatbázist.
    Ai {
        #[command(subcommand)]
        action: AiAction,
    },
}

#[derive(Subcommand)]
enum AiAction {
    /// Helyi SearXNG keresés nyers találatokkal.
    Search {
        query: String,
        #[arg(long, default_value_t = 6)]
        limit: usize,
    },
    /// Kérdés megválaszolása a helyi modell + SearXNG tool-hurokkal.
    Ask {
        question: String,
        #[arg(long)]
        max_steps: Option<usize>,
    },
}

#[derive(Subcommand)]
enum BackfillAction {
    /// Liga-szezon backfill jobok sorba állítása (alapból dry-run).
    Plan {
        #[arg(long, default_value = "footballdata")]
        source: String,
        /// Kezdő szezon kezdőéve (pl. 2015).
        #[arg(long)]
        from: Option<u16>,
        /// Utolsó szezon kezdőéve (pl. 2026).
        #[arg(long)]
        to: Option<u16>,
        /// Liga-kódok vesszővel (pl. e0,e1), vagy "all".
        #[arg(long, default_value = "all")]
        leagues: String,
        /// A `new/` ligák (egy fájl = sok szezon) sorba állítása.
        #[arg(long)]
        new_leagues: bool,
        #[arg(long)]
        apply: bool,
    },
    /// v1 import (golfolyam-írás) egy versenyre: mérkőzések + 1X2 záró/nyitó
    /// odds a football_app adatbázisból, a normál ellenőrzési láncon át.
    V1Import {
        #[arg(long)]
        tournament: i64,
        #[arg(long, default_value_t = 2015)]
        from_year: i32,
        #[arg(long, default_value_t = 2026)]
        to_year: i32,
        /// Meglévő v2 verseny UUID: a v1 versenynév helyett ide tölti
        /// (pl. v1 "La Liga 2" → v2 "LaLiga 2"), így nem jön létre új entitás.
        #[arg(long)]
        target_competition: Option<uuid::Uuid>,
        #[arg(long)]
        apply: bool,
    },
    /// v1 pilot-előkészítés: csapat-illesztés és odds-mezők (read-only, írás nélkül).
    V1Pilot {
        /// A v1 tournament azonosítója (pl. 27 = Eliteserien).
        #[arg(long)]
        tournament: i64,
        #[arg(long, default_value_t = 2015)]
        from_year: i32,
        #[arg(long, default_value_t = 2026)]
        to_year: i32,
    },
    /// v1 (football_app) lefedettség a v2-höz képest — read-only riport.
    V1Inventory {
        #[arg(long, default_value_t = 2000)]
        from_year: i32,
        #[arg(long, default_value_t = 2026)]
        to_year: i32,
        #[arg(long, default_value_t = 60)]
        top: i64,
    },
}

#[derive(Subcommand)]
enum WorkerAction {
    Status,
    Tick,
}

#[derive(Subcommand)]
enum IdentityAction {
    Review {
        #[arg(long)]
        status: Option<String>,
    },
    Approve {
        id: Uuid,
        #[arg(long)]
        entity: Uuid,
        #[arg(long)]
        note: Option<String>,
    },
    /// Új kanonikus entitás létrehozása a review-sorból (élő forrás bootstrap).
    ApproveCreate {
        id: Uuid,
        #[arg(long)]
        note: Option<String>,
    },
    /// Minden pending review-sor batch jóváhagyása új entitással (bootstrap).
    ApproveCreateAll {
        /// Ország nélküli kontextusú csapatot NULL országgal hoz létre
        /// (őszinte hiány; alapból az ilyen sorok pending maradnak).
        #[arg(long)]
        allow_unknown_country: bool,
        /// Csak ezzel az okkal rendelkező sorok (pl. no_exact_match).
        #[arg(long)]
        reason: Option<String>,
        /// Csak ezzel az entitás-fajtával rendelkező sorok (team/referee).
        #[arg(long)]
        entity_kind: Option<String>,
        /// Csak a fájlban felsorolt review-queue ID-k (egy sor egy UUID).
        #[arg(long)]
        ids_file: Option<std::path::PathBuf>,
    },
    Reject {
        id: Uuid,
        #[arg(long)]
        note: String,
    },
    /// Pending review-ök összesítése (nem/korosztály/ország/verseny).
    ReviewSummary,
    /// Minden pending review-sor elutasítása kötelező indoklással
    /// (pl. lokalizált, elavult kör tisztítása).
    RejectAllPending {
        #[arg(long)]
        note: String,
    },
    ListAliases {
        #[arg(long)]
        entity: Option<Uuid>,
    },
    /// v1 crosswalk-seed: csapat- és alias-nevek importja a v1 adatbázisból
    /// (csak olvasás). Alapból dry-run; `--apply` reviewed aliasokat ír.
    SeedV1 {
        #[arg(long, default_value = "football_app")]
        v1_db: String,
        #[arg(long)]
        apply: bool,
        /// Csak az első N v1 csapatot dolgozza fel (minta-ellenőrzéshez).
        #[arg(long)]
        limit: Option<i64>,
    },
    /// Duplikált csapat-entitások (azonos név + kontextus) listája.
    Duplicates,
    /// Duplikált csapat-entitás összevonása a túlélőbe (alapból dry-run).
    MergeTeam {
        /// Az összevonandó (áldozat) entitás.
        #[arg(long)]
        from: Uuid,
        /// A túlélő entitás.
        #[arg(long)]
        to: Uuid,
        #[arg(long, default_value = "S19 entitás-merge")]
        note: String,
        #[arg(long)]
        apply: bool,
        /// S26e: alias-variáns merge (eltérő nevek). A bizonyíték-szöveg
        /// kötelező (pl. „v1 team_aliases: 'Man City' -> 'Manchester City'”);
        /// az áldozat neve reviewed aliasként rögzítődik a túlélőn.
        #[arg(long)]
        via_alias: Option<String>,
    },
    /// Játékvezető-entitás összevonása a túlélőbe (alapból dry-run).
    MergeReferee {
        /// Az összevonandó (áldozat) entitás.
        #[arg(long)]
        from: Uuid,
        /// A túlélő entitás.
        #[arg(long)]
        to: Uuid,
        #[arg(long, default_value = "referee entitás-merge")]
        note: String,
        #[arg(long)]
        apply: bool,
        /// Eltérő nevű (azonos személyű) entitásnál kötelező bizonyíték
        /// (pl. webes ellenőrzés); az áldozat neve reviewed alias lesz.
        #[arg(long)]
        via_alias: Option<String>,
    },
    /// S81: duplikált verseny-entitás összevonása a túlélőbe (alapból dry-run).
    MergeCompetition {
        /// A beolvadó (áldozat) verseny-entitás.
        #[arg(long)]
        from: Uuid,
        /// A túlélő verseny-entitás.
        #[arg(long, alias = "to")]
        into: Uuid,
        #[arg(long, default_value = "S81 verseny-entity merge")]
        note: String,
        #[arg(long)]
        apply: bool,
        /// A meccsszám-őr megkerülése: a survivor kevesebb meccsel is nyerhet.
        #[arg(long)]
        force: bool,
    },
    CrosswalkCheck,
    /// S41: a forrás csapat-crosswalkjának újraépítése a legfrissebb
    /// `team_identity` megfigyelésekből. Alapból dry-run (nulla írás).
    RebuildRefs {
        /// Forrás-kód (pl. `soccerway`).
        #[arg(long, default_value = "soccerway")]
        source: String,
        /// Tényleges írás (supersede + új aktív ref, auditálva).
        #[arg(long)]
        apply: bool,
    },
    /// S41: a megadott kickoff-tartomány soccerway meccseinek
    /// csapat-hozzárendelése a saját capture-jük team-nevei alapján.
    /// Alapból dry-run (nulla írás).
    RepairMatches {
        /// Kezdő nap (helyi, UTC-re vetítve 00:00).
        #[arg(long)]
        from: NaiveDate,
        /// Záró nap (kizárólagos felső határ).
        #[arg(long)]
        to: NaiveDate,
        /// Tényleges írás (átállítás/merge/visszatartás, auditálva).
        #[arg(long)]
        apply: bool,
        /// Feloldhatatlan meccs visszatartása a napi listáról (apply-ban).
        #[arg(long)]
        withhold_unresolved: bool,
    },
}

#[derive(Subcommand)]
enum AssetAction {
    /// Asset-JSON importálása (tömb: entity_kind, entity_id?, kind, url,
    /// source, licence?, licence_status, attribution?, captured_at?).
    Import {
        #[arg(long)]
        file: PathBuf,
    },
}

#[tokio::main]
async fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        // A napló a stderr-re megy, hogy a parancsok adatkimenete (stdout)
        // tiszta maradjon, akkor is, ha RUST_LOG be van állítva.
        .with_writer(std::io::stderr)
        .init();
    let cli = Cli::parse();
    // Az AI-parancsok csak a helyi Magnitude/SearXNG szolgáltatásokat használják,
    // adatbázis nélkül is működniük kell, ezért a pool előtt futnak.
    if let Command::Ai { action } = cli.command {
        return run_ai(action).await;
    }
    let database_url = std::env::var("DATABASE_URL").context("DATABASE_URL hiányzik")?;
    let pool = PgPoolOptions::new()
        .max_connections(4)
        .connect(&database_url)
        .await?;
    let data_dir = std::env::var("DATA_DIR").unwrap_or_else(|_| "./data".into());
    let store = ObjectStore::new(&data_dir)?;

    match cli.command {
        Command::Migrate => {
            sqlx::migrate!("../../../db/migrations").run(&pool).await?;
            println!("migráció kész");
        }
        Command::IngestFixture { path } => {
            let report = FixtureAdapter::ingest(&pool, &store, &path).await?;
            let fixture: FixtureSource = serde_json::from_slice(&std::fs::read(&path)?)?;
            let normalized = football_ingest::normalized::NormalizedDay::from(&fixture);
            let day = Canonicalizer::materialize(&pool, &normalized).await?;
            let rules = default_rules();

            // S2b-2: trust sorok egyszer, az ÖSSZES hozzájáruló forrásra
            // (a meccsek source_values forráskódjai + a fixture forrása).
            let mut material_values = Vec::with_capacity(day.matches.len());
            let mut source_codes = vec![fixture.source_code.clone()];
            for materialized in &day.matches {
                let values = football_verification::conflict::load_material_values(
                    &pool,
                    materialized.match_id,
                )
                .await?;
                for value in &values {
                    if !source_codes.contains(&value.source_code) {
                        source_codes.push(value.source_code.clone());
                    }
                }
                material_values.push(values);
            }
            let source_trust = trust::trust_for_sources(&pool, &source_codes).await?;

            for (materialized, source_values) in day.matches.iter().zip(&material_values) {
                let home_identity_exact = materialized.identity_exact;
                let away_identity_exact = materialized.identity_exact;
                let odds_values = trust::load_match_odds(&pool, materialized.match_id).await?;
                let resolved_fields = load_resolved_fields(&pool, materialized.match_id).await?;
                let team =
                    load_team_context(&pool, materialized.home_team_id, materialized.away_team_id)
                        .await?;
                let competition = load_competition_context(&pool, materialized.match_id).await?;
                let context = VerificationContext {
                    snapshot: &materialized.snapshot,
                    home_identity_exact,
                    away_identity_exact,
                    home_team_name: team.home_name,
                    away_team_name: team.away_name,
                    home_team_country: team.home_country_code,
                    away_team_country: team.away_country_code,
                    competition_country: competition.country_code,
                    competition_member_countries: competition.member_countries,
                    duplicate_match_count: duplicate_count(&pool, materialized).await?,
                    source_values,
                    source_trust: &source_trust,
                    odds_values: &odds_values,
                    odds_tolerance: ODDS_TOLERANCE_DEFAULT,
                    resolved_fields: &resolved_fields,
                };
                let report = VerificationEngine::run(&rules, &context);
                let run_id =
                    persist_report(&pool, materialized.match_id, &report, RULE_SET_VERSION).await?;
                let date = football_verification::gate::local_publish_date(
                    materialized.snapshot.kickoff_at,
                    "Europe/Budapest",
                )?;
                let state = evaluate_and_persist_gate(
                    &pool,
                    materialized.match_id,
                    date,
                    &report,
                    RULE_SET_VERSION,
                )
                .await?;
                // Odds trust_state a gate után; üres odds listán nincs frissítés.
                let odds_state = evaluate_odds_trust(&odds_values, ODDS_TOLERANCE_DEFAULT);
                if odds_state != OddsTrustState::NoOdds {
                    trust::update_odds_trust_state(&pool, materialized.match_id, odds_state)
                        .await?;
                }
                println!(
                    "match={} run={} state={}",
                    materialized.match_id,
                    run_id,
                    state.as_db_str()
                );
            }
            println!(
                "capture={} observations={}",
                report.capture_id,
                report.observation_ids.len()
            );
        }
        Command::DataCatalog {
            country,
            competition,
            from,
            to,
            limit,
            apply,
            json,
        } => {
            let filter = football_storage::repositories::data_catalog::DataCatalogFilter {
                country_code: country,
                competition_id: competition,
                from,
                to,
                limit,
            };
            let snapshot =
                football_storage::repositories::data_catalog::snapshot(&pool, &filter, apply)
                    .await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&snapshot)?);
            } else {
                let t = &snapshot.totals;
                println!(
                    "adatrendszer-katalógus: {} ország / {} verseny / {} szezon / {} meccs ({} lezárt){}",
                    snapshot.countries.len(),
                    snapshot.competitions.len(),
                    snapshot.seasons.len(),
                    t.matches,
                    t.finished,
                    if apply { "" } else { " (dry-run)" }
                );
                println!(
                    "  hiány/hiba: eredmény {} | kezdés {} | lejárt scheduled {} | visszatartva {} | odds {} | csapatstat {} | esemény {} | duplikátum-gyanú {}",
                    t.missing_result,
                    t.missing_kickoff,
                    t.stale_scheduled,
                    t.withheld,
                    t.missing_odds,
                    t.missing_team_stats,
                    t.missing_incidents,
                    t.duplicate_suspect
                );
                if apply {
                    println!(
                        "  naplózva: {} sor az ops.data_catalog_log-ba",
                        snapshot.logged_rows
                    );
                }
            }
        }
        Command::ForebetAudit { date, apply, json } => {
            let date = date.unwrap_or_else(|| chrono::Utc::now().date_naive());
            let summary =
                football_storage::repositories::forebet_audit::run_day(&pool, date, apply).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&summary)?);
            } else {
                println!(
                    "forebet-illeszkedés {}: {} rekord | linkelt {} | nincs match-ref {} | hiányzó insight {} | lemondott {} | date_only {} | függő csapat-review {} | problémás sor {}{}",
                    summary.date,
                    summary.total,
                    summary.linked,
                    summary.unlinked,
                    summary.missing_insight,
                    summary.canceled,
                    summary.date_only_kickoff,
                    summary.pending_team_reviews,
                    summary.problem_rows,
                    if apply {
                        format!(" | naplózva {} sor", summary.logged_rows)
                    } else {
                        " (dry-run)".to_string()
                    }
                );
                for row in summary.problems.iter().take(20) {
                    println!(
                        "  {} -> {} [{:?}]",
                        row.source_entity_id,
                        row.canonical_match_id
                            .map(|id| id.to_string())
                            .unwrap_or_else(|| "-".into()),
                        row.problems
                    );
                }
                for review in summary.pending_reviews.iter().take(20) {
                    println!(
                        "  függő forebet review: {} ({}) -> {:?}",
                        review.source_entity_id, review.proposed_name, review.candidate_entity_id
                    );
                }
            }
        }
        Command::Audit { from, to, json } => {
            let report = audit_repo::audit_range(&pool, from, to).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&report)?);
            } else {
                audit_report_print(&report);
            }
            if !report.is_clean() {
                std::process::exit(1);
            }
        }
        Command::Day { date, include_all } => {
            let rows = fetch_day(
                &pool,
                &DayFilter {
                    date,
                    timezone: "Europe/Budapest".into(),
                    include_all,
                    competition_id: None,
                    window_days: 0,
                    team_id: None,
                },
            )
            .await?;
            println!("{}", serde_json::to_string_pretty(&rows)?);
        }
        Command::Doctor => {
            let counts = worker_repo::doctor_counts(&pool).await?;
            println!(
                "db={} gates={} jobs_pending={} breakers_open={} quarantined={}",
                counts.reachable,
                counts.publish_gates,
                counts.jobs_pending,
                counts.breakers_open,
                counts.quarantined
            );
        }
        Command::Worker { action } => match action {
            WorkerAction::Status => worker_commands::worker_status(&pool).await?,
            WorkerAction::Tick => worker_commands::worker_tick(&pool, &store, &data_dir).await?,
        },
        Command::Identity { action } => identity_commands::identity_command(&pool, action).await?,
        Command::PredictionFit {
            date,
            as_of,
            apply,
            fit_rho,
            calibrate,
            no_opp,
        } => {
            prediction_fit::run(&pool, date, as_of, apply, fit_rho, calibrate, !no_opp).await?;
        }
        Command::RoundLabel {
            date,
            competition,
            round,
            reason,
            apply,
        } => {
            let report =
                round_label::run(&pool, date, &competition, &round, &reason, apply).await?;
            println!(
                "round-label {date} / {competition} -> {round}: {} jelölt / {} írt{}",
                report.candidates,
                report.updated,
                if report.applied { "" } else { " (dry-run)" }
            );
        }
        Command::RoundsBackfill { apply } => {
            rounds::run(&pool, apply).await?;
        }
        Command::PredictionMeasure {
            from,
            to,
            model_version,
            apply,
        } => {
            prediction_measure::run(&pool, from, to, model_version.as_deref(), apply).await?;
        }
        Command::ForecastRun { hours, apply } => {
            let started = std::time::Instant::now();
            let summary = football_worker::forecast::run_daily(
                &pool,
                Utc::now(),
                hours.unwrap_or(football_worker::forecast::DEFAULT_WINDOW_HOURS),
                apply,
            )
            .await?;
            println!(
                "Előrejelzés [{}] modell={} meccsek={} predikált={} kimaradt={} sárgalap={} szöglet={} írt_sor={} idő={}ms{}",
                Utc::now().to_rfc3339(),
                football_worker::forecast::MODEL_VERSION,
                summary.matches,
                summary.predicted,
                summary.skipped,
                summary.cards,
                summary.corners,
                summary.written,
                started.elapsed().as_millis(),
                if apply { "" } else { " (dry-run)" }
            );
        }
        Command::PredictionCompareForebet {
            from,
            to,
            model_version,
            details,
            backtest,
        } => {
            prediction_compare::run(&pool, from, to, model_version.as_deref(), details, backtest)
                .await?;
        }
        Command::Issues { action } => match action {
            IssuesAction::Detect { date, apply } => {
                issues::run_detect(&pool, date, apply).await?;
            }
        },
        Command::Dedupe { action } => dedupe_commands::run(&pool, action).await?,
        Command::Competitions { action } => match action {
            CompetitionsAction::RepairCountries { from, to, apply } => {
                competitions::run_repair_countries(&pool, from, to, apply).await?;
            }
        },
        Command::DuplicatesResolve { from, to, apply } => {
            use football_storage::repositories::duplicate_fix;
            if !apply {
                let candidates = duplicate_fix::candidates(&pool, from, to).await?;
                println!(
                    "Canceledre állítható placeholder duplikátum: {}. Dry-run — semmit nem írtam (--apply).",
                    candidates.len()
                );
                for c in candidates.iter().take(12) {
                    println!("  {} -> {}", c.loser_id, c.winner_id);
                }
            } else {
                let (groups, rows) = duplicate_fix::apply(&pool, from, to).await?;
                println!(
                    "Duplikátum-rendezés: {groups} csoport, {rows} sor canceledre állítva (audit eventtel)."
                );
            }
        }
        Command::IntegrityCheck { check } => match check {
            IntegrityCheck::MatchRefs => {
                let n = football_storage::repositories::integrity::active_match_refs_without_match(
                    &pool,
                )
                .await?;
                println!("aktív match-ref meccs nélkül: {n}");
                if n != 0 {
                    anyhow::bail!("integritás: {n} aktív match-ref nem létező meccsre mutat");
                }
            }
        },
        Command::Integrity { from, to, json } => {
            let r = football_storage::repositories::integrity::report(&pool, from, to).await?;
            if json {
                println!("{}", serde_json::to_string_pretty(&r)?);
            } else {
                println!("duplikált kickoff-csoport: {}", r.duplicate_kickoff_groups);
                println!("duplikált fixture-csoport: {}", r.duplicate_fixture_groups);
                println!(
                    "FELOLDATLAN cross-source duplikátum: {}",
                    r.unresolved_duplicate_fixture_groups
                );
                println!(
                    "lejárt, scheduled, eredmény nélkül: {}",
                    r.stale_scheduled_without_result
                );
                println!("lezárt, eredmény nélkül: {}", r.missing_finished_result);
                let held_gap: i64 = sqlx::query_scalar(
                    "SELECT count(*) FROM ops.editorial_hold WHERE reason='S317_unresolved_result'",
                )
                .fetch_one(&pool)
                .await?;
                println!("eredményhiány miatt visszatartva: {held_gap}");
                println!(
                    "azonos csapatpár azonos pillanatban: {}",
                    r.same_pair_same_instant_groups
                );
                println!(
                    "azonos csapatpár azonos napon: {}",
                    r.same_pair_same_day_groups
                );
                println!("árva provenance: {}", r.orphan_provenance);
                println!("aktív ref összevont entitásra: {}", r.active_refs_to_merged);
                println!(
                    "aktív match-ref meccs nélkül: {}",
                    r.active_match_refs_without_match
                );
                println!("függő review: {}", r.pending_reviews);
                println!("withheld gate: {}", r.withheld_gates);
                println!("failed job: {}", r.failed_jobs);
                println!("nyitott breaker: {}", r.open_breakers);
                println!(
                    "verdict: {}",
                    if r.has_hard_failures() {
                        "FAIL (kemény integritási hiba)"
                    } else if r.has_data_gaps() {
                        "OK — de ADATHIÁNY (lásd a fenti számokat)"
                    } else {
                        "OK"
                    }
                );
            }
            if r.has_hard_failures() {
                anyhow::bail!("integritási riport: kemény hiba");
            }
        }
        Command::Elo { as_of } => {
            let as_of = as_of.unwrap_or_else(|| Utc::now().date_naive());
            let results: Vec<(Uuid, Uuid, i16, i16)> = sqlx::query_as(
                "SELECT m.home_team_id, m.away_team_id, r.home_ft, r.away_ft
                 FROM core.match m
                 JOIN core.match_result r ON r.match_id = m.id
                 WHERE m.status = 'finished'
                   AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL
                 ORDER BY m.kickoff_at",
            )
            .fetch_all(&pool)
            .await?;
            let mut ratings: HashMap<Uuid, f64> = HashMap::new();
            for (home, away, hs, as_) in &results {
                let h = *ratings.entry(*home).or_insert(football_ingest::elo::START);
                let a = *ratings.entry(*away).or_insert(football_ingest::elo::START);
                let (nh, na) = football_ingest::elo::update(h, a, *hs, *as_);
                ratings.insert(*home, nh);
                ratings.insert(*away, na);
            }
            let teams: Vec<(Uuid, String, String)> = sqlx::query_as(
                "SELECT t.id, e.canonical_name, coalesce(c.code, '')
                 FROM core.team t
                 JOIN core.entity e ON e.id = t.entity_id
                 LEFT JOIN core.country c ON c.id = t.country_id",
            )
            .fetch_all(&pool)
            .await?;
            let now = Utc::now();
            let mut written = 0usize;
            for (id, name, code) in &teams {
                let Some(rating) = ratings.get(id) else {
                    continue;
                };
                sqlx::query(
                    "INSERT INTO fact.club_elo
                     (country_code, club_name, club_entity_id, as_of, elo, provenance, source, captured_at)
                     VALUES ($1,$2,$3,$4,$5,'observed','own-elo',$6)
                     ON CONFLICT (country_code, club_name, as_of) DO UPDATE SET
                       elo = EXCLUDED.elo,
                       club_entity_id = EXCLUDED.club_entity_id,
                       captured_at = EXCLUDED.captured_at",
                )
                .bind(code)
                .bind(name)
                .bind(id)
                .bind(as_of)
                .bind(rating)
                .bind(now)
                .execute(&pool)
                .await?;
                written += 1;
            }
            println!(
                "Elo számítva: {} meccsből, {} csapat ratingje mentve (as_of {as_of})",
                results.len(),
                written
            );
        }
        Command::DataStatus { from, to, top } => {
            #[allow(clippy::type_complexity)]
            let rows: Vec<(String, String, i64, i64, i64, i64, i64, i64, i64)> = sqlx::query_as(
                "SELECT c.name, coalesce(co.code,''),
                        count(DISTINCT s.id)::bigint, count(*)::bigint,
                        count(r.match_id)::bigint,
                        count(*) FILTER (WHERE EXISTS (
                            SELECT 1 FROM fact.odds_snapshot o WHERE o.match_id=m.id))::bigint,
                        count(*) FILTER (WHERE g.state='verified_publish')::bigint,
                        count(*) FILTER (WHERE g.state='provisional_publish')::bigint,
                        count(*) FILTER (WHERE g.state='withheld')::bigint
                 FROM core.match m
                 JOIN core.competition c ON c.id=m.competition_id
                 JOIN core.season s ON s.id=m.season_id
                 LEFT JOIN core.country co ON co.id=c.country_id
                 LEFT JOIN core.match_result r ON r.match_id=m.id
                 LEFT JOIN LATERAL (
                     SELECT state FROM ops.publish_gate pg
                     WHERE pg.match_id=m.id ORDER BY publish_date DESC LIMIT 1
                 ) g ON true
                 WHERE ($1::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                   AND ($2::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                 GROUP BY 1,2
                 ORDER BY 4 DESC
                 LIMIT $3",
            )
            .bind(from)
            .bind(to)
            .bind(top)
            .fetch_all(&pool)
            .await?;
            println!(
                "verseny | ország | szezon | meccs | eredmény % | odds % | verified | provisional | withheld"
            );
            for (
                name,
                code,
                seasons,
                matches,
                with_result,
                with_odds,
                verified,
                provisional,
                withheld,
            ) in &rows
            {
                println!(
                    "{} | {} | {} | {} | {:.1}% | {:.1}% | {} | {} | {}",
                    name,
                    if code.is_empty() { "-" } else { code },
                    seasons,
                    matches,
                    *with_result as f64 / *matches as f64 * 100.0,
                    *with_odds as f64 / *matches as f64 * 100.0,
                    verified,
                    provisional,
                    withheld
                );
            }

            let (total, verified, provisional, withheld): (i64, i64, i64, i64) = sqlx::query_as(
                "SELECT count(*)::bigint,
                        count(*) FILTER (WHERE g.state='verified_publish')::bigint,
                        count(*) FILTER (WHERE g.state='provisional_publish')::bigint,
                        count(*) FILTER (WHERE g.state='withheld')::bigint
                 FROM core.match m
                 LEFT JOIN LATERAL (
                     SELECT state FROM ops.publish_gate pg
                     WHERE pg.match_id=m.id ORDER BY publish_date DESC LIMIT 1
                 ) g ON true
                 WHERE ($1::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                   AND ($2::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date <= $2)",
            )
            .bind(from)
            .bind(to)
            .fetch_one(&pool)
            .await?;
            let dup_groups: i64 = sqlx::query_scalar(
                "SELECT count(*) FROM (
                    SELECT 1 FROM core.match
                    WHERE ($1::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                      AND ($2::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                    GROUP BY LEAST(home_team_id, away_team_id),
                             GREATEST(home_team_id, away_team_id), kickoff_at
                    HAVING count(*) > 1
                 ) d",
            )
            .bind(from)
            .bind(to)
            .fetch_one(&pool)
            .await?;
            let reviews: Vec<(String, i64)> = sqlx::query_as(
                "SELECT entity_kind, count(*)::bigint FROM identity.review_queue
                 WHERE status='pending' GROUP BY 1 ORDER BY 2 DESC",
            )
            .fetch_all(&pool)
            .await?;
            println!(
                "összesen: {total} meccs | verified {verified} | provisional {provisional} | withheld {withheld} | duplikált csoport {dup_groups}"
            );
            if reviews.is_empty() {
                println!("pending review: 0");
            } else {
                let summary: Vec<String> = reviews
                    .iter()
                    .map(|(kind, count)| format!("{kind} {count}"))
                    .collect();
                println!("pending review: {}", summary.join(", "));
            }
        }
        Command::ResultFill {
            match_id,
            home_ft,
            away_ft,
            note,
            apply,
        } => {
            let report = result_fill::run(
                &pool,
                &PathBuf::from(&data_dir),
                match_id,
                home_ft,
                away_ft,
                &note,
                apply,
            )
            .await?;
            println!(
                "eredmény-pótlás: meccs={} {}–{} apply={} audit={:?}",
                report.match_id, report.home_ft, report.away_ft, report.applied, report.audit_id
            );
        }
        Command::MatchInsightImport { from, to, apply } => {
            let api_dir = PathBuf::from(std::env::var("FOOTBALL_RESEARCH_API_DIR").unwrap_or_else(
                |_| {
                    format!(
                        "{}/Library/Application Support/FootballResearch/api/v1",
                        std::env::var("HOME").unwrap_or_else(|_| ".".to_string())
                    )
                },
            ));
            let report = match_insight_import::run(&pool, &api_dir, from, to, apply).await?;
            println!(
                "match-insight {from}..{to}: {} fájl / {} meccs / {} írt sor{}",
                report.files,
                report.matches,
                report.written,
                if report.applied { "" } else { " (dry-run)" }
            );
            for skip in report.skipped.iter().take(10) {
                println!("  kihagyva: {skip}");
            }
        }
        Command::IncidentImport { from, to, apply } => {
            let api_dir = PathBuf::from(std::env::var("FOOTBALL_RESEARCH_API_DIR").unwrap_or_else(
                |_| {
                    format!(
                        "{}/Library/Application Support/FootballResearch/api/v1",
                        std::env::var("HOME").unwrap_or_else(|_| ".".to_string())
                    )
                },
            ));
            let report = incident_import::run(&pool, &api_dir, from, to, apply).await?;
            println!(
                "incident-import {from}..{to}: {} fájl / {} meccs / {} esemény / {} írt{}",
                report.files,
                report.matches,
                report.incidents,
                report.written,
                if report.applied { "" } else { " (dry-run)" }
            );
            for skip in report.skipped.iter().take(10) {
                println!("  kihagyva: {skip}");
            }
        }
        Command::StatsinfoImport {
            from,
            to,
            apply,
            limit,
        } => {
            let data_dir =
                PathBuf::from(std::env::var("DATA_DIR").unwrap_or_else(|_| "data".into()));
            let report = statsinfo_import::run(&pool, &data_dir, from, to, apply, limit).await?;
            println!(
                "statsinfo-import {from}..{to}: {} nap / {} feed-meccs / {} befejezett / {} game-doc / {} linkelt ({} anchor) / {} match_stats / {} team-stat-sor / {} esemény / {} felállás-sor / {} játékos-stat{}",
                report.days,
                report.feed_games,
                report.finished,
                report.game_docs,
                report.linked,
                report.anchored,
                report.written_stats,
                report.written_rows,
                report.written_incidents,
                report.written_lineups,
                report.written_player_stats,
                if report.applied { "" } else { " (dry-run)" }
            );
            println!(
                "  kihagyva: nincs csapat {} ({}) | nincs meccs {} ({})",
                report.no_team.len(),
                report
                    .no_team
                    .iter()
                    .take(5)
                    .cloned()
                    .collect::<Vec<_>>()
                    .join(", "),
                report.no_match.len(),
                report
                    .no_match
                    .iter()
                    .take(5)
                    .cloned()
                    .collect::<Vec<_>>()
                    .join(", ")
            );
        }
        Command::ResearchMatchLink { from, to, apply } => {
            let api_dir = PathBuf::from(std::env::var("FOOTBALL_RESEARCH_API_DIR").unwrap_or_else(
                |_| {
                    format!(
                        "{}/Library/Application Support/FootballResearch/api/v1",
                        std::env::var("HOME").unwrap_or_else(|_| ".".to_string())
                    )
                },
            ));
            let report = research_match_link::run(&pool, &api_dir, from, to, apply).await?;
            println!(
                "research-match-link {from}..{to}: {} fájl / {} alkalmas doksi / {} exact kickoff / {} azonos napú date_only / {} már linkelt / {} ütközés / {} nincs pár / {} írt{}",
                report.files,
                report.eligible,
                report.exact_kickoff,
                report.same_date_date_only,
                report.already_linked,
                report.conflicts,
                report.unmatched,
                report.written,
                if report.applied { "" } else { " (dry-run)" }
            );
            for sample in report.samples.iter().take(10) {
                println!("  minta: {sample}");
            }
        }
        Command::ResearchOddsImport { from, to, apply } => {
            let api_dir = PathBuf::from(std::env::var("FOOTBALL_RESEARCH_API_DIR").unwrap_or_else(
                |_| {
                    format!(
                        "{}/Library/Application Support/FootballResearch/api/v1",
                        std::env::var("HOME").unwrap_or_else(|_| ".".to_string())
                    )
                },
            ));
            let report = research_odds_import::run(&pool, &api_dir, from, to, apply).await?;
            println!(
                "research-odds-import {from}..{to}: {} fájl / {} meccs / {} quote / {} írt meccs{}",
                report.files,
                report.matches,
                report.quotes,
                report.written,
                if report.applied { "" } else { " (dry-run)" }
            );
            for skip in report.skipped.iter().take(10) {
                println!("  kihagyva: {skip}");
            }
        }
        Command::TeamStatsImport { from, to, apply } => {
            let api_dir = PathBuf::from(std::env::var("FOOTBALL_RESEARCH_API_DIR").unwrap_or_else(
                |_| {
                    format!(
                        "{}/Library/Application Support/FootballResearch/api/v1",
                        std::env::var("HOME").unwrap_or_else(|_| ".".to_string())
                    )
                },
            ));
            let report = team_stats_import::run(&pool, &api_dir, from, to, apply).await?;
            println!(
                "team-stats-import {from}..{to}: {} fájl / {} meccs / {} stat sor / {} írt meccs{}",
                report.files,
                report.matches,
                report.rows,
                report.written,
                if report.applied { "" } else { " (dry-run)" }
            );
            for skip in report.skipped.iter().take(10) {
                println!("  kihagyva: {skip}");
            }
        }
        Command::RefereeAliasSeed { apply } => {
            let report = referee_alias_seed::run(&pool, apply).await?;
            println!(
                "referee-alias-seed: {} kulcs / {} no-match / {} ambiguous / \
                 {} már egzakt / {} seedable / {} alias beszúrt / {} review beszúrt{}",
                report.keys_total,
                report.no_match,
                report.ambiguous,
                report.already_exact,
                report.seedable,
                report.inserted_aliases,
                report.inserted_reviews,
                if report.applied {
                    ""
                } else {
                    " (dry-run — nem történt írás)"
                }
            );
        }
        Command::SeasonStatsImport { apply } => {
            let report = season_stats_import::run(&pool, apply).await?;
            println!(
                "season-stats-import: {} nap / {} meccs / {} jelölt sor / \
                 {} utasítva bizonyíték hiányában / {} nem számszerű / {} beszúrt{}",
                report.days,
                report.matches_scanned,
                report.candidate_rows,
                report.rejected_missing_evidence,
                report.rejected_non_numeric,
                report.inserted,
                if report.applied {
                    ""
                } else {
                    " (dry-run — nem történt írás)"
                }
            );
            if let Some(backup) = &report.backup_path {
                println!("  backup: {backup}");
            }
        }
        Command::PlayerImport { from, to, apply } => {
            let api_dir = PathBuf::from(std::env::var("FOOTBALL_RESEARCH_API_DIR").unwrap_or_else(
                |_| {
                    format!(
                        "{}/Library/Application Support/FootballResearch/api/v1",
                        std::env::var("HOME").unwrap_or_else(|_| ".".to_string())
                    )
                },
            ));
            let report = player_import::run(&pool, &api_dir, from, to, apply).await?;
            println!(
                "player import {from}..{to}: {} fájl / {} meccs / {} játékos létrehozva, \
                 {} lineup / {} stat / {} lövés / {} tagság sor{}",
                report.files,
                report.matches,
                report.players_created,
                report.lineup_rows,
                report.stat_rows,
                report.shot_rows,
                report.spell_rows,
                if report.applied {
                    ""
                } else {
                    " (dry-run — nem történt írás)"
                }
            );
            for skip in report.skipped.iter().take(10) {
                println!("  kihagyva: {skip}");
            }
        }
        Command::KittyBot { action } => match action {
            KittyBotAction::Generate { date, fresh_hours } => {
                let slips =
                    football_kittybot::repository::generate_day(&pool, date, fresh_hours).await?;
                println!("kittibot generate {date}: {} szelvény", slips.len());
                for slip in slips {
                    println!(
                        "  odds={:.2} stake={:.2} prob={:.3} lábak={}",
                        slip.combined_odds,
                        slip.stake,
                        slip.combined_probability,
                        slip.legs.len()
                    );
                }
            }
            KittyBotAction::Settle { date } => {
                let n = football_kittybot::repository::settle_day(&pool, date).await?;
                let day = football_kittybot::repository::fetch_day(&pool, date).await?;
                println!(
                    "kittibot settle {date}: {n} szelvény, portfólió={:.2}, napi P/L={:.2}",
                    day.as_ref().map(|d| d.portfolio).unwrap_or(0.0),
                    day.as_ref().map(|d| d.day_profit).unwrap_or(0.0)
                );
            }
            KittyBotAction::Replay { from, to } => {
                let rows = football_kittybot::repository::replay(&pool, from, to).await?;
                println!("kittibot replay {from}..{to}: {} nap", rows.len());
                for r in rows {
                    println!(
                        "  {} stored={}/{} replay={}/{} payout={:.0}/{:.0}",
                        r.date,
                        r.stored_slips,
                        r.stored_payout,
                        r.replay_slips,
                        r.replay_payout,
                        r.stored_payout,
                        r.replay_payout
                    );
                }
            }
            KittyBotAction::Day { date } => {
                let day = football_kittybot::repository::fetch_day(&pool, date).await?;
                match day {
                    Some(d) => println!(
                        "kittibot {date}: status={} portfólió={:.2} szelvény={} tanulság={}",
                        d.status,
                        d.portfolio,
                        d.slips.len(),
                        d.lessons.len()
                    ),
                    None => println!("kittibot {date}: nincs adat"),
                }
            }
            KittyBotAction::Lab {
                from,
                to,
                model_version,
                markets,
                apply,
                run_date,
            } => {
                let market_list: Vec<&str> = markets
                    .split(',')
                    .map(|m| m.trim())
                    .filter(|m| !m.is_empty())
                    .collect();
                let report = football_kittybot::lab_repository::run_backtest(
                    &pool,
                    from,
                    to,
                    model_version.as_deref(),
                    &market_list,
                )
                .await?;
                println!(
                    "Kitti Labor backtest [{} – {}] modell={} piacok={} jelölt={} meccs={}",
                    report.from,
                    report.to,
                    report.model_version,
                    report.markets.join(","),
                    report.samples,
                    report.matches
                );
                println!(
                    "{:<28} {:>5} {:>7} {:>9} {:>8} {:>17} {:>9} {:>9}",
                    "kar", "tét", "találat", "találat%", "ROI", "CI95", "átl.odds", "átl.edge"
                );
                for arm in &report.arms {
                    let ci = if arm.roi_ci_low.is_finite() && arm.roi_ci_high.is_finite() {
                        format!(
                            "[{:>5.1}%, {:>5.1}%]",
                            arm.roi_ci_low * 100.0,
                            arm.roi_ci_high * 100.0
                        )
                    } else {
                        "-".to_string()
                    };
                    println!(
                        "{:<28} {:>5} {:>7} {:>8.1}% {:>7.1}% {:>17} {:>9.2} {:>8.1}%",
                        arm.arm,
                        arm.bets,
                        arm.matches,
                        arm.hit_rate * 100.0,
                        arm.roi * 100.0,
                        ci,
                        arm.avg_odds,
                        arm.avg_edge * 100.0
                    );
                }
                if apply {
                    let day = run_date.unwrap_or_else(|| chrono::Local::now().date_naive());
                    let run_id = football_kittybot::lab_store::store_report(
                        &pool,
                        day,
                        &report.model_version,
                        football_kittybot::lab_store::SCOPE_ALL,
                        &report,
                    )
                    .await?;
                    println!(
                        "kitti_lab.run írva: nap={day} id={run_id} karok={} tét={:.0}/láb",
                        report.arms.len(),
                        football_kittybot::lab_store::STAKE_UNIT
                    );
                }
            }
            KittyBotAction::BestOf {
                from,
                to,
                model_version,
                apply,
                run_date,
                details,
                variants,
            } => {
                let version = match model_version {
                    Some(version) => version,
                    None => football_kittybot::lab_repository::latest_model_version(&pool)
                        .await?
                        .context("nincs predikció az adatbázisban (analytics.prediction üres)")?,
                };
                if variants {
                    let reports = football_kittybot::best_of_repository::run_backtest_variants(
                        &pool, from, to, &version,
                    )
                    .await?;
                    println!(
                        "Kitti Labor Best of változatok [{} – {}] modell={}",
                        from, to, version
                    );
                    println!(
                        "{:<12} {:>6} {:>8} {:>7} {:>8} {:>9} {:>9} {:>10} {:>8}",
                        "változat",
                        "napok",
                        "szelvény",
                        "nyert",
                        "tipp%",
                        "szelvény%",
                        "ROI",
                        "profit",
                        "átl.odds"
                    );
                    for (name, report) in reports {
                        let s = &report.summary;
                        println!(
                            "{:<12} {:>6} {:>8} {:>7} {:>7.1}% {:>8.1}% {:>8.1}% {:>+10.2} {:>8.2}",
                            name,
                            s.days,
                            s.tickets,
                            s.won_tickets,
                            s.hit_rate * 100.0,
                            s.ticket_hit_rate * 100.0,
                            s.roi * 100.0,
                            s.profit,
                            s.avg_odds
                        );
                    }
                    return Ok::<(), anyhow::Error>(());
                }
                let report =
                    football_kittybot::best_of_repository::run_backtest(&pool, from, to, &version)
                        .await?;
                let label = |status: &str| match status {
                    "won" => "nyert",
                    "lost" => "vesztett",
                    "open" => "nyitott",
                    "no_ticket" => "nincs szelvény",
                    _ => "ismeretlen",
                };
                let leg_label = |result: football_kittybot::best_of::LegResult| match result {
                    football_kittybot::best_of::LegResult::Won => "nyert",
                    football_kittybot::best_of::LegResult::Lost => "vesztett",
                    football_kittybot::best_of::LegResult::Void => "void",
                    football_kittybot::best_of::LegResult::Open => "nyitott",
                };
                println!(
                    "Kitti Labor 5 Best of [{} – {}] modell={} piacok={} napok={} szelvény={}",
                    report.from,
                    report.to,
                    report.model_version,
                    report.markets.join(","),
                    report.days.len(),
                    report.days.iter().filter(|d| d.ticket.is_some()).count()
                );
                for day in &report.days {
                    match &day.ticket {
                        Some(ticket) => {
                            println!(
                                "  {} jelölt={} sávos={} tipp={} (nyert {} / vesztett {} / void {} / nyitott {}) szelvény={} odds={:.2} payout={} profit={}",
                                day.match_date,
                                day.candidates,
                                day.eligible_matches,
                                ticket.legs.len(),
                                ticket.won_legs,
                                ticket.lost_legs,
                                ticket.void_legs,
                                ticket.open_legs,
                                label(ticket.status.as_str()),
                                ticket.combined_odds,
                                ticket
                                    .payout
                                    .map(|p| format!("{p:.2}"))
                                    .unwrap_or_else(|| "-".into()),
                                ticket
                                    .profit
                                    .map(|p| format!("{p:+.2}"))
                                    .unwrap_or_else(|| "-".into()),
                            );
                            if details {
                                for leg in &ticket.legs {
                                    println!(
                                        "      #{}. {}–{} {}/{} @{:.2} p={:.3} edge={:+.3} → {} ({})",
                                        leg.rank,
                                        leg.home,
                                        leg.away,
                                        leg.market,
                                        leg.outcome,
                                        leg.odds,
                                        leg.probability,
                                        leg.edge,
                                        leg_label(leg.result),
                                        leg.explanation
                                    );
                                }
                            }
                        }
                        None => println!(
                            "  {} jelölt={} sávos={} → nincs szelvény (kevesebb mint 5 érvényes meccs)",
                            day.match_date, day.candidates, day.eligible_matches
                        ),
                    }
                }
                let summary = &report.summary;
                println!(
                    "Összesítés: napok={} (nincs szelvény: {}), szelvény={} (nyert {} / vesztett {} / nyitott {}), tippek={} (nyert {} / vesztett {} / void {}), tipp találat={:.1}%, szelvény siker={:.1}%, tét={:.2}, payout={:.2}, profit={:+.2}, ROI={:+.1}%, átl. szelvény odds={:.2}",
                    summary.days,
                    summary.no_ticket_days,
                    summary.tickets,
                    summary.won_tickets,
                    summary.lost_tickets,
                    summary.open_tickets,
                    summary.tips,
                    summary.tips_won,
                    summary.tips_lost,
                    summary.tips_void,
                    summary.hit_rate * 100.0,
                    summary.ticket_hit_rate * 100.0,
                    summary.staked,
                    summary.payout,
                    summary.profit,
                    summary.roi * 100.0,
                    summary.avg_odds
                );
                if apply {
                    let day = run_date.unwrap_or_else(|| chrono::Local::now().date_naive());
                    football_kittybot::best_of_store::store_run(&pool, day, &report).await?;
                    println!(
                        "kitti_lab.best_of_* írva: nap={day} verzió={} napok={} szelvény={}",
                        report.model_version,
                        report.days.len(),
                        report.days.iter().filter(|d| d.ticket.is_some()).count()
                    );
                }
            }
            KittyBotAction::LabReport { days, all_scopes } => {
                let today = chrono::Local::now().date_naive();
                let runs = football_kittybot::lab_store::recent_runs(&pool, days, today).await?;
                let listed: Vec<_> = runs
                    .iter()
                    .filter(|run| {
                        all_scopes || run.scope == football_kittybot::lab_store::SCOPE_ALL
                    })
                    .collect();
                println!(
                    "Kitti Labor riport (utolsó {days} nap): {} futás ({} all)",
                    runs.len(),
                    runs.iter()
                        .filter(|run| run.scope == football_kittybot::lab_store::SCOPE_ALL)
                        .count()
                );
                for run in listed {
                    println!(
                        "  {} {:<36} scope={:<24} minta={} meccs={}",
                        run.run_date, run.model_version, run.scope, run.samples, run.matches
                    );
                }
                let latest = football_kittybot::lab_store::latest_all_runs(&pool).await?;
                for run in &latest {
                    let mut arms = football_kittybot::lab_store::run_arms(&pool, run.id).await?;
                    // A legjobb ROI elöl: így a sikeres stratégiák azonnal látszanak.
                    arms.sort_by(|a, b| {
                        b.roi
                            .total_cmp(&a.roi)
                            .then_with(|| b.bets.cmp(&a.bets))
                            .then_with(|| a.arm.cmp(&b.arm))
                    });
                    println!();
                    println!(
                        "Legutóbbi all futás: {} ({}, ablak {} – {}, minta={}, meccs={})",
                        run.model_version,
                        run.run_date,
                        run.date_from,
                        run.date_to,
                        run.samples,
                        run.matches
                    );
                    println!(
                        "{:<28} {:>5} {:>7} {:>9} {:>17} {:<10}",
                        "kar", "tét", "meccs", "ROI", "CI95", "verdikt"
                    );
                    for arm in &arms {
                        let ci = match (arm.roi_ci_low, arm.roi_ci_high) {
                            (Some(lo), Some(hi)) => {
                                format!("[{:>5.1}%, {:>5.1}%]", lo * 100.0, hi * 100.0)
                            }
                            _ => "-".to_string(),
                        };
                        let verdict = football_kittybot::lab::arm_verdict(
                            arm.bets as usize,
                            arm.roi_ci_low.unwrap_or(f64::NAN),
                            arm.roi_ci_high.unwrap_or(f64::NAN),
                        );
                        println!(
                            "{:<28} {:>5} {:>7} {:>8.1}% {:>17} {:<10}",
                            arm.arm,
                            arm.bets,
                            arm.matches,
                            arm.roi * 100.0,
                            ci,
                            verdict.as_str()
                        );
                    }
                }
                let best_of_runs = football_kittybot::best_of_store::latest_runs(&pool).await?;
                if !best_of_runs.is_empty() {
                    println!();
                    println!(
                        "Kitti Labor 5 Best of (odds 1,50–2,00; 1 szelvény = 5 külön meccs, lapos tét):"
                    );
                }
                for run in &best_of_runs {
                    println!(
                        "  verzió: {} (futás {}, ablak {} – {})",
                        run.model_version, run.run_date, run.date_from, run.date_to
                    );
                    println!(
                        "    napok={} (nincs szelvény: {}), szelvény={} (nyert {} / vesztett {} / nyitott {}), tippek={} (nyert {} / vesztett {} / void {}), tipp találat={:.1}%, szelvény siker={:.1}%, ROI={:+.1}%, profit={:+.2}",
                        run.days,
                        run.no_ticket_days,
                        run.tickets,
                        run.won_tickets,
                        run.lost_tickets,
                        run.open_tickets,
                        run.tips,
                        run.tips_won,
                        run.tips_lost,
                        run.tips_void,
                        run.hit_rate * 100.0,
                        run.ticket_hit_rate * 100.0,
                        run.roi * 100.0,
                        run.profit
                    );
                    let tickets = football_kittybot::best_of_store::recent_tickets(
                        &pool,
                        &run.model_version,
                        run.date_from,
                        run.date_to,
                    )
                    .await?;
                    for ticket in tickets.into_iter().take(days.max(1) as usize) {
                        let status = match ticket.status.as_str() {
                            "won" => "nyert",
                            "lost" => "vesztett",
                            "open" => "nyitott",
                            "no_ticket" => "nincs szelvény",
                            _ => "ismeretlen",
                        };
                        if ticket.status == "no_ticket" {
                            println!(
                                "    {} {} (jelölt={}, sávos={})",
                                ticket.match_date,
                                status,
                                ticket.candidates,
                                ticket.eligible_matches
                            );
                        } else {
                            println!(
                                "    {} {} (tipp {}: nyert {} / vesztett {} / void {} / nyitott {}; odds={:.2}, payout={}, profit={})",
                                ticket.match_date,
                                status,
                                ticket.legs,
                                ticket.won_legs,
                                ticket.lost_legs,
                                ticket.void_legs,
                                ticket.open_legs,
                                ticket.combined_odds.unwrap_or(0.0),
                                ticket
                                    .payout
                                    .map(|p| format!("{p:.2}"))
                                    .unwrap_or_else(|| "-".into()),
                                ticket
                                    .profit
                                    .map(|p| format!("{p:+.2}"))
                                    .unwrap_or_else(|| "-".into()),
                            );
                        }
                    }
                }
            }
        },
        Command::TipplapReplay { from, to, apply } => {
            let data_dir =
                PathBuf::from(std::env::var("DATA_DIR").unwrap_or_else(|_| "./data".to_string()));
            let report = tipplap_replay::run(&pool, from, to, apply, &data_dir).await?;
            println!(
                "tipplap replay {from}..{to}: {} nap, {} observation, {} új sor, {} verseny materializálva{}",
                report.days,
                report.parsed,
                report.inserted_new,
                report.materialized_competitions,
                if report.applied {
                    ""
                } else {
                    " (dry-run — nem történt írás)"
                }
            );
            for skip in &report.skipped {
                println!("  kihagyva: {skip}");
            }
        }
        Command::Reverify { from, to, limit } => {
            let ids: Vec<Uuid> = sqlx::query_scalar(
                "SELECT id FROM core.match
                 WHERE (kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
                 ORDER BY kickoff_at
                 LIMIT $3",
            )
            .bind(from)
            .bind(to)
            .bind(limit.unwrap_or(i64::MAX))
            .fetch_all(&pool)
            .await?;
            let mut done = 0usize;
            let mut failed = 0usize;
            for id in &ids {
                match football_worker::tick::reverify_match(&pool, *id).await {
                    Ok(()) => done += 1,
                    Err(err) => {
                        failed += 1;
                        eprintln!("reverify hiba ({id}): {err:#}");
                    }
                }
            }
            println!("újraellenőrzés: {done} meccs kész, {failed} hiba");
            let states: Vec<(String, i64)> = sqlx::query_as(
                "SELECT g.state, count(*)::bigint
                 FROM ops.publish_gate g JOIN core.match m ON m.id=g.match_id
                 WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
                 GROUP BY 1 ORDER BY 2 DESC",
            )
            .bind(from)
            .bind(to)
            .fetch_all(&pool)
            .await?;
            println!("gate-állapotok:");
            for (state, count) in states {
                println!("  {state}: {count}");
            }
        }
        Command::CoverageDay { from, to } => {
            let rows = football_storage::repositories::coverage::fetch_daily_coverage(
                &pool,
                from,
                to,
                "Europe/Budapest",
            )
            .await?;
            println!(
                "nap         meccs  lezárt  eredm.  odds  logó  idő nélkül  withheld  verified"
            );
            let mut totals = [0i64; 8];
            for row in &rows {
                println!(
                    "{}  {:>5}  {:>6}  {:>6}  {:>4}  {:>4}  {:>10}  {:>8}  {:>8}",
                    row.day,
                    row.matches,
                    row.finished,
                    row.with_result,
                    row.with_odds,
                    row.with_both_logos,
                    row.missing_kickoff,
                    row.withheld,
                    row.verified
                );
                for (slot, value) in totals.iter_mut().zip([
                    row.matches,
                    row.finished,
                    row.with_result,
                    row.with_odds,
                    row.with_both_logos,
                    row.missing_kickoff,
                    row.withheld,
                    row.verified,
                ]) {
                    *slot += value;
                }
            }
            println!(
                "ÖSSZESEN    {:>5}  {:>6}  {:>6}  {:>4}  {:>4}  {:>10}  {:>8}  {:>8}",
                totals[0],
                totals[1],
                totals[2],
                totals[3],
                totals[4],
                totals[5],
                totals[6],
                totals[7]
            );
        }
        Command::Coverage {
            from,
            to,
            limit,
            competition,
        } => {
            let rows: Vec<(String, String, i64, i64, i64)> = sqlx::query_as(
                "SELECT c.name, s.label, count(*)::bigint,
                        count(r.match_id)::bigint,
                        count(*) FILTER (WHERE EXISTS (
                            SELECT 1 FROM fact.odds_snapshot o WHERE o.match_id = m.id))::bigint
                 FROM core.match m
                 JOIN core.competition c ON c.id = m.competition_id
                 JOIN core.season s ON s.id = m.season_id
                 LEFT JOIN core.match_result r ON r.match_id = m.id
                 WHERE ($1::int IS NULL OR substring(s.label from 1 for 4)::int >= $1)
                   AND ($2::int IS NULL OR substring(s.label from 1 for 4)::int <= $2)
                   AND ($3::text IS NULL OR c.name = $3)
                 GROUP BY 1, 2
                 ORDER BY 3 DESC
                 LIMIT $4",
            )
            .bind(from)
            .bind(to)
            .bind(competition)
            .bind(limit)
            .fetch_all(&pool)
            .await?;
            println!("verseny | szezon | meccs | eredmény % | odds %");
            let (mut total, mut res, mut odds) = (0i64, 0i64, 0i64);
            for (name, season, matches, with_result, with_odds) in &rows {
                total += matches;
                res += with_result;
                odds += with_odds;
                println!(
                    "{} | {} | {} | {:.1}% | {:.1}%",
                    name,
                    season,
                    matches,
                    *with_result as f64 / *matches as f64 * 100.0,
                    *with_odds as f64 / *matches as f64 * 100.0
                );
            }
            if total > 0 {
                println!(
                    "összesen: {} meccs | eredmény {:.1}% | odds {:.1}%",
                    total,
                    res as f64 / total as f64 * 100.0,
                    odds as f64 / total as f64 * 100.0
                );
            } else {
                println!("(nincs adat a szűrésre)");
            }
        }
        Command::Conflicts { status, limit } => {
            let rows: Vec<(Uuid, String, String, String)> = sqlx::query_as(
                "SELECT c.subject_id, c.field_key, c.status,
                        concat_ws(' — ', ht.name, at.name)
                 FROM fact.conflict c
                 JOIN core.match m ON m.id=c.subject_id
                 JOIN core.team ht ON ht.id=m.home_team_id
                 JOIN core.team at ON at.id=m.away_team_id
                 WHERE c.subject_kind='match' AND c.status=$1
                 ORDER BY c.opened_at DESC LIMIT $2",
            )
            .bind(&status)
            .bind(limit)
            .fetch_all(&pool)
            .await?;
            println!("meccskonfliktusok ({status}): {}", rows.len());
            for (id, field, state, pair) in rows {
                println!("  {id} | {field} | {state} | {pair}");
            }
        }
        Command::ResolveConflict {
            match_id,
            field,
            winner,
            reason,
        } => {
            let id = football_verification::conflict::resolve_conflict(
                &pool, match_id, &field, winner, &reason,
            )
            .await?;
            println!("feloldva: {id} | meccs {match_id} | mező {field} | győztes {winner}");
        }
        Command::KickoffSelect {
            match_id,
            observation_id,
            reason,
        } => {
            let selection = football_storage::repositories::kickoff::select_kickoff(
                &pool,
                match_id,
                observation_id,
                &reason,
            )
            .await?;
            println!(
                "kickoff kiválasztva: {match_id} | {} ({}) → {} ({}) | megfigyelés {observation_id}",
                selection.old_kickoff_at.to_rfc3339(),
                selection.old_precision,
                selection.new_kickoff_at.to_rfc3339(),
                selection.new_precision,
            );
        }
        Command::Backfill { action } => backfill_commands::run(&pool, &store, action).await?,
        Command::MarketCheck { date } => {
            let report =
                football_storage::repositories::market_validation::validate_markets(&pool, date)
                    .await
                    .context("piac-validáció")?;
            println!(
                "piac-validáció {date}: {} meccs, {} hiba, {} figyelmeztetés",
                report.total_matches, report.error_count, report.warning_count
            );
            println!(
                "{:<20} {:>8} {:>9} {:>9} {:>9} {:>10}",
                "PIAC", "MODELL", "FB_OK", "FB_ROSSZ", "ODDS", "KOHERENS"
            );
            for row in &report.coverage {
                println!(
                    "{:<20} {:>8} {:>9} {:>9} {:>9} {:>10}",
                    row.market,
                    row.model_matches,
                    row.forebet_valid_matches,
                    row.forebet_rejected_matches,
                    row.odds_quotes,
                    row.odds_coherent_matches
                );
            }
            for check in &report.hit_checks {
                println!(
                    "hit-check {}: {}/{} eltérés",
                    check.market, check.mismatches, check.checked
                );
                for sample in &check.examples {
                    println!("  {}", sample);
                }
            }
            for issue in &report.issues {
                println!(
                    "[{}] {} / {} / {}: {} (db: {})",
                    issue.severity.to_uppercase(),
                    issue.source,
                    issue.market,
                    issue.code,
                    issue.message,
                    issue.affected
                );
                for sample in &issue.samples {
                    println!("  {}", sample);
                }
            }
        }
        Command::DailyReport { date, out } => {
            let report =
                football_storage::repositories::daily_report::fetch_daily_report(&pool, date)
                    .await
                    .context("napi áttekintő építése")?;
            let path = out.unwrap_or_else(|| {
                football_worker::daily_report::report_dir()
                    .map(|dir| football_worker::daily_report::report_path(&dir, date))
                    .unwrap_or_else(|| PathBuf::from(format!("{date}.html")))
            });
            write_report_html(&path, &report)?;
            let main = report.boards.iter().filter(|b| b.section == "main").count();
            let extra = report
                .boards
                .iter()
                .filter(|b| b.section == "extra")
                .count();
            println!(
                "napi áttekintő {date}: {} meccs (odds {} / modell {} / Forebet {}),                  {} fő + {} extra tábla, fájl: {}",
                report.coverage.matches,
                report.coverage.with_odds,
                report.coverage.with_model,
                report.coverage.with_forebet,
                main,
                extra,
                path.display()
            );
        }
        Command::Asset { action } => match action {
            AssetAction::Import { file } => {
                let rows: Vec<serde_json::Value> = serde_json::from_slice(&std::fs::read(&file)?)?;
                let now = Utc::now();
                let mut written = 0usize;
                for row in &rows {
                    let field = |k: &str| row.get(k).and_then(|v| v.as_str());
                    // Helyi fájl (v1-audit logó) → tartalom-címzett blob a
                    // nyers objektumtárba; a storage_key kerül az asset-sorba.
                    let storage_key = match field("file") {
                        Some(file) => {
                            let bytes = std::fs::read(file).map_err(|e| {
                                anyhow::anyhow!("asset fájl olvasása ({file}): {e}")
                            })?;
                            let ext = std::path::Path::new(file)
                                .extension()
                                .and_then(|e| e.to_str())
                                .unwrap_or("bin");
                            let stored = store.put_blob(&bytes, ext)?;
                            if let Some(expected) = field("sha256") {
                                anyhow::ensure!(
                                    expected.eq_ignore_ascii_case(&stored.sha256),
                                    "sha256 eltérés: {file} (várt {expected}, kapott {})",
                                    stored.sha256
                                );
                            }
                            Some(stored.storage_key)
                        }
                        None => field("storage_key").map(str::to_string),
                    };
                    let input = worker_repo::AssetRowInput {
                        entity_kind: field("entity_kind")
                            .ok_or_else(|| anyhow::anyhow!("hiányzó entity_kind"))?,
                        entity_id: field("entity_id").and_then(|v| v.parse::<Uuid>().ok()),
                        kind: field("kind").ok_or_else(|| anyhow::anyhow!("hiányzó kind"))?,
                        url: field("url").ok_or_else(|| anyhow::anyhow!("hiányzó url"))?,
                        storage_key: storage_key.as_deref(),
                        source: field("source").ok_or_else(|| anyhow::anyhow!("hiányzó source"))?,
                        licence: field("licence"),
                        licence_status: field("licence_status").unwrap_or("unknown"),
                        attribution: field("attribution"),
                        captured_at: field("captured_at")
                            .and_then(|v| chrono::DateTime::parse_from_rfc3339(v).ok())
                            .map(|d| d.with_timezone(&Utc))
                            .unwrap_or(now),
                    };
                    worker_repo::upsert_asset(&pool, &input).await?;
                    written += 1;
                }
                println!("asset import: {written} sor feldolgozva");
            }
        },
        // Az AI-parancsok a pool előtt, külön ágban futottak.
        Command::Ai { .. } => unreachable!("az AI-parancs a pool előtt fut"),
    }

    Ok(())
}

/// A meccs két csapatának neve (SAME_TEAM_BOTH_SIDES szabály); hiányzó sor → None.
/// Csapatnév + ország-kód a verification-szabályokhoz.
#[derive(Default)]
struct TeamContextInfo {
    home_name: Option<String>,
    away_name: Option<String>,
    home_country_code: Option<String>,
    away_country_code: Option<String>,
}

async fn load_team_context(
    pool: &sqlx::PgPool,
    home_team_id: Uuid,
    away_team_id: Uuid,
) -> Result<TeamContextInfo> {
    let rows: Vec<(Uuid, String, Option<String>)> = sqlx::query_as(
        "SELECT t.id, t.name, c.code
           FROM core.team t
           LEFT JOIN core.country c ON c.id = t.country_id
          WHERE t.id = ANY($1)",
    )
    .bind(vec![home_team_id, away_team_id])
    .fetch_all(pool)
    .await?;
    let mut info = TeamContextInfo::default();
    for (id, name, country_code) in rows {
        if id == home_team_id {
            info.home_name = Some(name);
            info.home_country_code = country_code;
        } else if id == away_team_id {
            info.away_name = Some(name);
            info.away_country_code = country_code;
        }
    }
    Ok(info)
}

/// A meccs versenyének ország-kódja és cross-border tagországai
/// (FOREIGN_TEAMS_DOMESTIC_COMPETITION).
struct CompetitionContext {
    country_code: Option<String>,
    member_countries: Option<&'static [&'static str]>,
}

async fn load_competition_context(
    pool: &sqlx::PgPool,
    match_id: Uuid,
) -> Result<CompetitionContext> {
    let none = CompetitionContext {
        country_code: None,
        member_countries: None,
    };
    let row: Option<(Option<String>, String)> = sqlx::query_as(
        "SELECT ctry.code, c.name
           FROM core.match m
           JOIN core.competition c ON c.id = m.competition_id
           LEFT JOIN core.country ctry ON ctry.id = c.country_id
          WHERE m.id = $1",
    )
    .bind(match_id)
    .fetch_optional(pool)
    .await?;
    let Some((code, name)) = row else {
        return Ok(none);
    };
    // Kupákban külföldi résztvevők is lehetnek: itt ne tüzeljen a
    // FOREIGN_TEAMS_DOMESTIC_COMPETITION szabály.
    if football_domain::identity::looks_like_cup_competition(&name) {
        return Ok(none);
    }
    let member_countries =
        football_domain::identity::cross_border_member_countries(&name, code.as_deref());
    Ok(CompetitionContext {
        country_code: code,
        member_countries,
    })
}

async fn duplicate_count(
    pool: &sqlx::PgPool,
    materialized: &football_ingest::canonicalize::MaterializedMatch,
) -> Result<i64> {
    sqlx::query_scalar(
        "SELECT count(*) FROM core.match
         WHERE competition_id = (SELECT competition_id FROM core.match WHERE id=$1)
           AND season_id = (SELECT season_id FROM core.match WHERE id=$1)
           AND round_label IS NOT DISTINCT FROM (SELECT round_label FROM core.match WHERE id=$1)
           AND home_team_id = $2 AND away_team_id = $3
           AND kickoff_at = $4
           AND id <> $1",
    )
    .bind(materialized.match_id)
    .bind(materialized.home_team_id)
    .bind(materialized.away_team_id)
    .bind(materialized.snapshot.kickoff_at)
    .fetch_one(pool)
    .await
    .map_err(Into::into)
}

/// v1 (football_app) import: mérkőzések + 1X2 odds a normál observation →
/// materializer → trust/gate láncon. Csak olvassa a v1 adatbázist.
type V1MatchRow = (i64, String, i64, i64, chrono::DateTime<Utc>, String, String);
type V1ResultRow = (
    i64,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
);
type V1ResultEntry = (
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
    Option<i16>,
);
type V1OddsRow = (
    i64,
    String,
    String,
    Option<f64>,
    Option<f64>,
    Option<DateTime<Utc>>,
);

/// Helyi AI hívások: `search` nyers találatok, `ask` tool-hurok a modelllel.
async fn run_ai(action: AiAction) -> Result<()> {
    let config = football_ai::AiConfig::from_env().map_err(|e| anyhow::anyhow!("{e}"))?;
    match action {
        AiAction::Search { query, limit } => {
            let client = football_ai::SearxngClient::new(&config.searxng_url, config.timeout)
                .map_err(|e| anyhow::anyhow!("{e}"))?;
            let results = client
                .search(&query, limit)
                .await
                .map_err(|e| anyhow::anyhow!("{e}"))?;
            println!("találatok: {}", results.len());
            for (index, result) in results.iter().enumerate() {
                println!("{}. {}", index + 1, result.title);
                println!("   {}", result.url);
                if !result.content.is_empty() {
                    println!("   {}", result.content);
                }
            }
        }
        AiAction::Ask {
            question,
            max_steps,
        } => {
            let agent = football_ai::AiAgent::new(&config).map_err(|e| anyhow::anyhow!("{e}"))?;
            let agent = match max_steps {
                Some(steps) => agent.max_steps(steps),
                None => agent,
            };
            let answer = agent
                .ask(&question)
                .await
                .map_err(|e| anyhow::anyhow!("{e}"))?;
            println!("modell: {}", agent.model_name());
            println!("válasz:\n{}", answer.answer);
            if !answer.sources.is_empty() {
                println!("\nforrások:");
                for (index, source) in answer.sources.iter().enumerate() {
                    println!("{}. {} — {}", index + 1, source.title, source.url);
                }
            }
            for step in &answer.steps {
                println!(
                    "\ntool: {} ({} találat) — {}",
                    step.tool, step.results, step.query
                );
            }
        }
    }
    Ok(())
}

/// S47: az `audit` parancs magyar nyelvű, emberi olvasásra szánt kimenete.
fn audit_report_print(report: &audit_repo::DuplicateAuditReport) {
    println!(
        "Duplikátum-audit {} .. {} — {} meccs",
        report.from, report.to, report.matches_scanned
    );
    let mut by_reason: std::collections::BTreeMap<&str, Vec<&audit_repo::AuditCluster>> =
        std::collections::BTreeMap::new();
    for cluster in &report.clusters {
        by_reason
            .entry(cluster.reason.as_str())
            .or_default()
            .push(cluster);
    }
    for (reason, clusters) in &by_reason {
        println!("  {reason} klaszter: {}", clusters.len());
        for cluster in clusters.iter().take(20) {
            for row in &cluster.matches {
                println!(
                    "    {}  {:<28} {} – {}  [{}] gate={}",
                    row.kickoff_at.format("%m-%d %H:%M"),
                    truncate(&row.competition_name, 28),
                    row.home_name,
                    row.away_name,
                    row.match_id,
                    row.gate_state.as_deref().unwrap_or("-")
                );
            }
        }
        if clusters.len() > 20 {
            println!("    … és további {} klaszter", clusters.len() - 20);
        }
    }
    println!(
        "  dupla szereplés (ugyanaz a csapat 6 órán belül): {}",
        report.double_bookings.len()
    );
    for booking in &report.double_bookings {
        println!("    {} [{}]", booking.team_name, booking.team_id);
        for row in &booking.matches {
            println!(
                "      {}  {:<24} {} – {}  [{}]",
                row.kickoff_at.format("%m-%d %H:%M"),
                truncate(&row.competition_name, 24),
                row.home_name,
                row.away_name,
                row.match_id
            );
        }
    }
    println!(
        "  verseny-duplikátum: {}",
        report.competition_duplicates.len()
    );
    for duplicate in &report.competition_duplicates {
        let names: Vec<String> = duplicate
            .competitions
            .iter()
            .map(|c| {
                format!(
                    "{} [{}] ({} meccs)",
                    c.name,
                    c.country_code.as_deref().unwrap_or("-"),
                    c.match_count
                )
            })
            .collect();
        println!("    {}: {}", duplicate.name_key, names.join(" | "));
    }
    let consistency = &report.consistency;
    println!(
        "  konzisztencia: lezárt eredmény nélkül {}, eredmény nem terminális státusszal {}, visszatartva {}, ország nélküli csapattal {}",
        consistency.finished_without_result,
        consistency.result_without_terminal_status,
        consistency.withheld,
        consistency.matches_with_countryless_team
    );
    if report.is_clean() {
        println!("EREDMÉNY: TISZTA");
    } else {
        println!("EREDMÉNY: {} javítandó találat", report.finding_count());
    }
}

fn truncate(value: &str, max: usize) -> String {
    if value.chars().count() <= max {
        return value.to_string();
    }
    let mut out: String = value.chars().take(max.saturating_sub(1)).collect();
    out.push('…');
    out
}

#[cfg(test)]
mod v1_import_tests {
    use super::*;

    #[test]
    fn v1_odds_timestamp_is_preserved() {
        let source = Utc.with_ymd_and_hms(2026, 8, 1, 10, 0, 0).unwrap();
        let fallback = Utc.with_ymd_and_hms(2026, 12, 1, 8, 0, 0).unwrap();
        assert_eq!(
            v1_import_runner::v1_odds_observed_at(Some(source), fallback),
            source
        );
    }

    #[test]
    fn v1_odds_timestamp_falls_back_to_import_time() {
        let fallback = Utc.with_ymd_and_hms(2026, 12, 1, 8, 0, 0).unwrap();
        assert_eq!(
            v1_import_runner::v1_odds_observed_at(None, fallback),
            fallback
        );
    }
}
