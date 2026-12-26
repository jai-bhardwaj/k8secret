import Foundation

enum AppConstants {
    static let version = "0.7.2"
    static let appName = "K8Secret"

    // Auto-update: release manifest served from the repo via GitHub raw.
    // No CDN / cloud account required — manifest is versioned with the code.
    static let updateManifestURL = "https://raw.githubusercontent.com/jai-bhardwaj/k8secret/main/release/latest.json"

    /// Where this project's release files live on github.com. The manifest is
    /// remote data, so its `url` must be under this path before anything is
    /// fetched. GitHub then redirects to its own storage host by itself.
    static let releaseDownloadPath = "/jai-bhardwaj/k8secret/releases/download/"
}
