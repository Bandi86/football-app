import Foundation

/// Az Üzemeltetés oldal erőforrásai az auto-frissítés szempontjából.
public enum OpsResource: String, CaseIterable, Sendable {
    case status
    case summary
    case issues
    case sources
    case system
    case audit
}

/// Az Üzemeltetés oldal pollozási döntései.
///
/// Csak a látható, aktív nézet erőforrásait kérjük újra: a statusz és a minden
/// fülön látható összefoglaló mindig, a részletes panelek közül csak a
/// kiválasztott fül (az Adatminőség a Rendszer aggregátumából dolgozik).
/// Háttérben semmi nem polloz; aktiváláskor a nézet újraindítja a kört.
public enum OpsPollingPolicy {
    public static let intervalSeconds = 60

    public static func resources(forTab tab: String, phase: AppLifecyclePhase) -> [OpsResource] {
        guard phase == .active else { return [] }
        var resources: [OpsResource] = [.status, .summary]
        let tabResource: OpsResource? = switch tab {
        case "issues": .issues
        case "sources": .sources
        case "quality": .system
        case "system": .system
        case "audit": .audit
        default: nil
        }
        if let tabResource {
            resources.append(tabResource)
        }
        return resources
    }
}
