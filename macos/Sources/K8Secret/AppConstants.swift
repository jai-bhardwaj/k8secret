import Foundation

enum AppConstants {
    static let version = "0.7.3"

    /// The name people see, in one place. The app reads it here, and publish.sh
    /// reads this line for the bundle, disk image, release, manifest and cask.
    ///
    /// Not the name: the bundle identifier, the K8Secret module, the k8secret
    /// executable, the K8SECRET_* variables and the "K8Secret.lastContext"
    /// setting. Those stay, so that settings survive and old installs can update.
    static let appName = "Lanternhex"

    static let trademarkNotice = """
        Kubernetes® is a registered trademark of The Linux Foundation in the United States \
        and other countries. \(appName) is an independent product. It is not made, endorsed \
        or supported by The Linux Foundation, the CNCF or the Kubernetes project.
        """

    static let projectURL = "https://github.com/jai-bhardwaj/lanternhex"

    // Auto-update: release manifest served from the repo via GitHub raw.
    // No CDN / cloud account required — manifest is versioned with the code.
    static let updateManifestURL = "https://raw.githubusercontent.com/jai-bhardwaj/lanternhex/main/release/latest.json"

    /// Where this project's release files live on github.com. The manifest is
    /// remote data, so its `url` must be under one of these paths before anything
    /// is fetched. GitHub then redirects to its own storage host by itself.
    ///
    /// Two, because the project was renamed: 0.7.2 accepts the old path only, so
    /// the manifest keeps using it and GitHub forwards it to the new one.
    static let releaseDownloadPaths = [
        "/jai-bhardwaj/lanternhex/releases/download/",
        "/jai-bhardwaj/k8secret/releases/download/",
    ]
}
