import Foundation

/// The page a tap on a widget opens. iOS hands the address straight to the app, so it needs no scheme of its own.
nonisolated enum WidgetLink: String {
    case today, progress, race

    var url: URL? { URL(string: "widget://" + rawValue) }

    init?(_ url: URL) {
        guard url.scheme == "widget", let made = url.host().flatMap(WidgetLink.init(rawValue:)) else { return nil }
        self = made
    }
}
