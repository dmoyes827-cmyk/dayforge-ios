import Foundation

/// Public pages that App Review and users open from inside the app. They are
/// served from `site/` by GitHub Pages, so every URL here must match a page there.
enum AppLinks {
    static let privacy = URL(string: "https://dmoyes827-cmyk.github.io/dayforge-ios/privacy/")!
    static let support = URL(string: "https://dmoyes827-cmyk.github.io/dayforge-ios/support/")!
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
