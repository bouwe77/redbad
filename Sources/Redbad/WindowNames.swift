// Random names for new windows: one adjective and one noun in West Frisian.
// Only use "de" words as nouns. Then every adjective ends in -e and all combinations are correct.

private let adjectives = [
    "bjusterbaarlike", "moaie", "fleurige", "tûke", "eigenwize", "nijsgjirrige", "lokkige",
    "noflike", "warbere", "flugge", "lytse", "grutte", "wylde",
]

private let nouns = [
    "earrebarre", "skries", "ljip", "protter", "mosk", "ielreager", "swan", "ûle",
    "flinter", "stikelbaarch", "iikhoarn", "hazze", "foks", "kikkert", "klyster", "blokfink", "ljurk", "tjirk"
]

/// A random name that is not in use yet.
func randomWindowName(except used: Set<String>) -> String {
    let free = adjectives.flatMap { adjective in nouns.map { "\(adjective)-\($0)" } }.filter { !used.contains($0) }
    // Only empty with hundreds of windows open. Then a name may appear twice.
    return free.randomElement() ?? "\(adjectives[0])-\(nouns[0])"
}

/// Gives every window one unique name after tabs were dragged to another place.
/// - Parameters:
///   - windows: for each window, the names its tabs have now.
///   - moved: the window and tab that are in front. After dragging, that is the dragged tab.
/// - Returns: the new name of each window.
func settledNames(_ windows: [[String]], moved: (window: Int, tab: Int)?) -> [String] {
    // A window with different names got a tab from elsewhere. The name of the tabs that were there wins.
    var names = windows.indices.map { window in
        var votes: [String: Int] = [:]
        for (tab, name) in windows[window].enumerated() {
            let isMoved = moved.map { $0 == (window, tab) } ?? false
            votes[name, default: 0] += isMoved ? 1 : 2
        }
        return windows[window].max { votes[$0]! < votes[$1]! }!
    }
    // The same name twice means a tab was dragged out. The window it came from keeps the name.
    var used = Set(names)
    for same in Dictionary(grouping: names.indices, by: { names[$0] }).values where same.count > 1 {
        let keeper = same.max { a, b in
            let (sizeA, sizeB) = (windows[a].count, windows[b].count)
            return sizeA == sizeB ? a == moved?.window && b != a : sizeA < sizeB
        }
        for window in same where window != keeper {
            names[window] = randomWindowName(except: used)
            used.insert(names[window])
        }
    }
    return names
}
