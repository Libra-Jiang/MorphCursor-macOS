import CryptoKit
import Foundation

struct UpdateRelease: Equatable, Sendable {
    let version: String
    let tag: String
    let assetName: String
    let size: Int64
    let sha256: String
    let downloadURL: URL
    let releaseURL: URL
    let notes: String
}

enum UpdateError: Error, LocalizedError {
    case invalidRelease(String)
    case noUpdate
    case invalidAssetURL(String)
    case sizeMismatch(expected: Int64, actual: Int64)
    case checksumMismatch
    case extractionFailed
    case invalidBundle(String)
    case signatureInvalid
    case helperUnavailable
    case destinationNotWritable(String)
    case processFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidRelease(let reason):
            return "发布信息无效：\(reason)"
        case .noUpdate:
            return "当前已是最新正式版。"
        case .invalidAssetURL(let url):
            return "安装包地址不属于 MorphCursor 仓库：\(url)"
        case .sizeMismatch(let expected, let actual):
            return "安装包大小不符（应为 \(expected)，实际 \(actual)）。"
        case .checksumMismatch:
            return "安装包 SHA-256 校验失败。"
        case .extractionFailed:
            return "无法解压更新包。"
        case .invalidBundle(let reason):
            return "更新包中的应用无效：\(reason)"
        case .signatureInvalid:
            return "更新包签名完整性校验失败。"
        case .helperUnavailable:
            return "未找到更新辅助程序。"
        case .destinationNotWritable(let path):
            return "无法写入应用目录：\(path)。请将 MorphCursor.app 移到 /Applications 后重试。"
        case .processFailed(let reason):
            return "更新进程失败：\(reason)"
        }
    }
}

final class UpdateService {
    static let repository = "Libra-Jiang/MorphCursor-macOS"
    static let expectedBundleIdentifier = "com.librajiang.MorphCursor"
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/\(repository)/releases/latest"
    )!
    private static let maximumArchiveSize: Int64 = 512 * 1024 * 1024
    private static let allowedDownloadHosts: Set<String> = [
        "github.com",
        "release-assets.githubusercontent.com",
        "objects.githubusercontent.com",
        "github-releases.githubusercontent.com"
    ]

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        session = URLSession(configuration: configuration)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let left = numericVersion(candidate)
        let right = numericVersion(current)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r {
                return l > r
            }
        }
        return false
    }

    static func parseRelease(
        data: Data,
        currentVersion: String
    ) throws -> UpdateRelease? {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.invalidRelease("JSON 结构无效")
        }
        guard (object["draft"] as? Bool) != true,
              (object["prerelease"] as? Bool) != true else {
            return nil
        }
        guard let tag = object["tag_name"] as? String,
              let version = stableVersion(fromTag: tag) else {
            throw UpdateError.invalidRelease("标签不是 v主.次.修订 正式版")
        }
        guard isNewer(version, than: currentVersion) else {
            return nil
        }
        let assetName = "MorphCursor-\(version)-macos-arm64.zip"
        guard let assets = object["assets"] as? [[String: Any]] else {
            throw UpdateError.invalidRelease("缺少 assets")
        }
        let matches = assets.filter { ($0["name"] as? String) == assetName }
        guard matches.count == 1,
              let asset = matches.first,
              (asset["state"] as? String) == "uploaded",
              let size = (asset["size"] as? NSNumber)?.int64Value,
              size > 0, size <= maximumArchiveSize,
              let urlText = asset["browser_download_url"] as? String,
              let downloadURL = URL(string: urlText) else {
            throw UpdateError.invalidRelease("缺少有效的 macOS ARM64 安装包")
        }
        let expectedURL = "https://github.com/\(repository)/releases/download/\(tag)/\(assetName)"
        guard urlText == expectedURL,
              downloadURL.scheme == "https",
              downloadURL.host == "github.com" else {
            throw UpdateError.invalidAssetURL(urlText)
        }
        guard let digest = asset["digest"] as? String,
              digest.hasPrefix("sha256:"),
              digest.count == 71 else {
            throw UpdateError.invalidRelease("GitHub 未提供 SHA-256 digest")
        }
        let hash = String(digest.dropFirst("sha256:".count)).lowercased()
        guard hash.count == 64, hash.allSatisfy(\.isHexDigit) else {
            throw UpdateError.invalidRelease("SHA-256 digest 无效")
        }
        let releaseURL = URL(
            string: "https://github.com/\(repository)/releases/tag/\(tag)"
        )!
        return UpdateRelease(
            version: version,
            tag: tag,
            assetName: assetName,
            size: size,
            sha256: hash,
            downloadURL: downloadURL,
            releaseURL: releaseURL,
            notes: object["body"] as? String ?? ""
        )
    }

    func checkForUpdates(currentVersion: String) async throws -> UpdateRelease? {
        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MorphCursor-macOS-Updater", forHTTPHeaderField: "User-Agent")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidRelease("没有 HTTP 响应")
        }
        if http.statusCode == 200 {
            guard http.url?.host == "api.github.com" else {
                throw UpdateError.invalidAssetURL(http.url?.absoluteString ?? "")
            }
            return try Self.parseRelease(data: data, currentVersion: currentVersion)
        }
        return try await checkViaReleasePage(currentVersion: currentVersion)
    }

    private func checkViaReleasePage(
        currentVersion: String
    ) async throws -> UpdateRelease? {
        let latestPage = URL(
            string: "https://github.com/\(Self.repository)/releases/latest"
        )!
        var request = URLRequest(url: latestPage)
        request.setValue("MorphCursor-macOS-Updater", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidRelease("没有 HTTP 响应")
        }
        guard http.statusCode == 200 else {
            if http.statusCode == 404 {
                return nil
            }
            throw UpdateError.invalidRelease("GitHub Releases 返回 \(http.statusCode)")
        }
        guard let finalURL = http.url,
              finalURL.host == "github.com" else {
            throw UpdateError.invalidAssetURL(http.url?.absoluteString ?? latestPage.absoluteString)
        }
        if finalURL.path == "/\(Self.repository)/releases" {
            return nil
        }
        guard finalURL.path.hasPrefix("/\(Self.repository)/releases/tag/") else {
            throw UpdateError.invalidAssetURL(finalURL.absoluteString)
        }
        let tag = String(finalURL.lastPathComponent)
        guard let version = Self.stableVersion(fromTag: tag),
              Self.isNewer(version, than: currentVersion) else {
            return nil
        }
        let assetName = "MorphCursor-\(version)-macos-arm64.zip"
        let downloadURL = URL(
            string: "https://github.com/\(Self.repository)/releases/download/\(tag)/\(assetName)"
        )!
        let checksumURL = URL(
            string: "https://github.com/\(Self.repository)/releases/download/\(tag)/SHA256SUMS.txt"
        )!

        var checksumRequest = URLRequest(url: checksumURL)
        checksumRequest.setValue("MorphCursor-macOS-Updater", forHTTPHeaderField: "User-Agent")
        let (checksumData, checksumResponse) = try await session.data(for: checksumRequest)
        guard let checksumHTTP = checksumResponse as? HTTPURLResponse,
              checksumHTTP.statusCode == 200,
              let checksumFinalURL = checksumHTTP.url,
              checksumData.count <= 4_096 else {
            throw UpdateError.invalidRelease("无法读取 SHA256SUMS.txt")
        }
        try Self.validateDownloadURL(checksumFinalURL)
        let checksumText = String(decoding: checksumData, as: UTF8.self)
        guard let hash = checksumText
            .split(whereSeparator: \.isNewline)
            .compactMap({ line -> String? in
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard parts.count >= 2,
                      parts.last.map(String.init) == assetName else {
                    return nil
                }
                let value = String(parts[0]).lowercased()
                return value.count == 64 && value.allSatisfy(\.isHexDigit)
                    ? value
                    : nil
            })
            .first else {
            throw UpdateError.invalidRelease("校验文件中没有安装包 SHA-256")
        }

        var headRequest = URLRequest(url: downloadURL)
        headRequest.httpMethod = "HEAD"
        headRequest.setValue("MorphCursor-macOS-Updater", forHTTPHeaderField: "User-Agent")
        let (_, headResponse) = try await session.data(for: headRequest)
        guard let headHTTP = headResponse as? HTTPURLResponse,
              headHTTP.statusCode == 200,
              let headFinalURL = headHTTP.url else {
            throw UpdateError.invalidRelease("无法读取安装包大小")
        }
        try Self.validateDownloadURL(headFinalURL)
        let headerLength = headHTTP.value(forHTTPHeaderField: "Content-Length")
            .flatMap(Int64.init)
        let size = headerLength ?? headHTTP.expectedContentLength
        guard size > 0, size <= Self.maximumArchiveSize else {
            throw UpdateError.invalidRelease("安装包大小无效")
        }
        return UpdateRelease(
            version: version,
            tag: tag,
            assetName: assetName,
            size: size,
            sha256: hash,
            downloadURL: downloadURL,
            releaseURL: finalURL,
            notes: ""
        )
    }

    func downloadAndInstall(
        _ release: UpdateRelease,
        destinationApp: URL = Bundle.main.bundleURL,
        currentVersion: String = Diagnostics.currentVersion
    ) async throws {
        let fileManager = FileManager.default
        let parent = destinationApp.deletingLastPathComponent()
        guard fileManager.isWritableFile(atPath: parent.path) else {
            throw UpdateError.destinationNotWritable(parent.path)
        }
        guard let updater = locateUpdaterHelper() else {
            throw UpdateError.helperUnavailable
        }
        let stagedApp = try await stageVerifiedApp(release)

        var arguments = [
            "--parent-pid", String(getpid()),
            "--staged-app", stagedApp.path,
            "--destination-app", destinationApp.path,
            "--expected-version", release.version,
            "--previous-version", currentVersion,
            "--relaunch"
        ]
        arguments.removeAll { $0.isEmpty }
        let process = Process()
        process.executableURL = updater
        process.arguments = arguments
        let logURL = fileManager.temporaryDirectory.appendingPathComponent("morphcursor-updater.log")
        if !fileManager.fileExists(atPath: logURL.path) {
            fileManager.createFile(atPath: logURL.path, contents: nil)
        }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            process.standardOutput = handle
            process.standardError = handle
        }
        do {
            try process.run()
        } catch {
            throw UpdateError.processFailed(error.localizedDescription)
        }
    }

    func stageVerifiedApp(_ release: UpdateRelease) async throws -> URL {
        let fileManager = FileManager.default
        var request = URLRequest(url: release.downloadURL)
        request.setValue("MorphCursor-macOS-Updater", forHTTPHeaderField: "User-Agent")
        let (temporaryURL, response) = try await session.download(for: request)
        defer { try? fileManager.removeItem(at: temporaryURL) }
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let finalURL = http.url else {
            throw UpdateError.invalidAssetURL(response.url?.absoluteString ?? "")
        }
        try Self.validateDownloadURL(finalURL)

        let values = try temporaryURL.resourceValues(forKeys: [.fileSizeKey])
        let actualSize = Int64(values.fileSize ?? 0)
        guard actualSize == release.size else {
            throw UpdateError.sizeMismatch(expected: release.size, actual: actualSize)
        }
        let hash = try Self.sha256(of: temporaryURL)
        guard hash.caseInsensitiveCompare(release.sha256) == .orderedSame else {
            throw UpdateError.checksumMismatch
        }

        let stagingRoot = fileManager.temporaryDirectory
            .appendingPathComponent("MorphCursor-Update-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        do {
            guard run("/usr/bin/ditto", ["-x", "-k", temporaryURL.path, stagingRoot.path]) == 0 else {
                throw UpdateError.extractionFailed
            }
            let stagedApp = stagingRoot.appendingPathComponent("MorphCursor.app", isDirectory: true)
            guard fileManager.fileExists(atPath: stagedApp.path),
                  (try? stagedApp.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
                throw UpdateError.invalidBundle("压缩包内没有唯一的 MorphCursor.app")
            }
            guard bundleValue("CFBundleIdentifier", in: stagedApp) == Self.expectedBundleIdentifier,
                  bundleValue("CFBundleShortVersionString", in: stagedApp) == release.version else {
                throw UpdateError.invalidBundle("Bundle ID 或版本与发布标签不一致")
            }
            guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", stagedApp.path]) == 0 else {
                throw UpdateError.signatureInvalid
            }
            return stagedApp
        } catch {
            try? fileManager.removeItem(at: stagingRoot)
            throw error
        }
    }

    static func validateDownloadURL(_ url: URL) throws {
        guard url.scheme == "https",
              url.user == nil,
              url.password == nil,
              (url.port == nil || url.port == 443),
              let host = url.host,
              allowedDownloadHosts.contains(host) else {
            throw UpdateError.invalidAssetURL(url.absoluteString)
        }
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 131_072) ?? Data()
            if data.isEmpty {
                break
            }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func locateUpdaterHelper() -> URL? {
        let bundled = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/MorphCursorUpdater")
        if FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        let executableDirectory = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent()
        let sibling = executableDirectory.appendingPathComponent("MorphCursorUpdater")
        if FileManager.default.isExecutableFile(atPath: sibling.path) {
            return sibling
        }
        return nil
    }

    private func bundleValue(_ key: String, in app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let object = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
              ) as? [String: Any] else {
            return nil
        }
        return object[key] as? String
    }

    private func run(_ executable: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            Diagnostics.log("Failed to run \(executable): \(error)")
            return -1
        }
    }

    private static func stableVersion(fromTag tag: String) -> String? {
        guard tag.hasPrefix("v") else {
            return nil
        }
        let version = String(tag.dropFirst())
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              parts.allSatisfy({ Int($0) != nil }) else {
            return nil
        }
        return version
    }

    private static func numericVersion(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }
}

enum UpdateCLI {
    static func runIfRequested(arguments: [String] = CommandLine.arguments) -> Int32? {
        let verifyDownload = arguments.contains("--verify-update-download")
        let installUpdate = arguments.contains("--install-update")
        guard arguments.contains("--check-updates") || verifyDownload || installUpdate else {
            return nil
        }
        let semaphore = DispatchSemaphore(value: 0)
        let current = verifyDownload ? "0.0.0" : Diagnostics.currentVersion
        var exitCode: Int32 = 1
        Task.detached {
            do {
                let service = UpdateService()
                if let release = try await service.checkForUpdates(currentVersion: current) {
                    var verifiedPath = ""
                    if installUpdate {
                        try await service.downloadAndInstall(
                            release,
                            currentVersion: current
                        )
                    } else if verifyDownload {
                        let stagedApp = try await service.stageVerifiedApp(release)
                        verifiedPath = stagedApp.path
                        try? FileManager.default.removeItem(
                            at: stagedApp.deletingLastPathComponent()
                        )
                    }
                    let payload: [String: Any] = [
                        "current": current,
                        "available": true,
                        "version": release.version,
                        "tag": release.tag,
                        "assetName": release.assetName,
                        "size": release.size,
                        "sha256": release.sha256,
                        "downloadURL": release.downloadURL.absoluteString,
                        "releaseURL": release.releaseURL.absoluteString,
                        "downloadVerified": verifyDownload,
                        "verifiedStagedApp": verifiedPath,
                        "installerLaunched": installUpdate
                    ]
                    let data = try JSONSerialization.data(
                        withJSONObject: payload,
                        options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                    )
                    print(String(decoding: data, as: UTF8.self))
                } else {
                    let payload: [String: Any] = [
                        "current": current,
                        "available": false,
                        "version": current
                    ]
                    let data = try JSONSerialization.data(
                        withJSONObject: payload,
                        options: [.prettyPrinted, .sortedKeys]
                    )
                    print(String(decoding: data, as: UTF8.self))
                }
                exitCode = 0
            } catch {
                fputs("Update check failed: \(error.localizedDescription)\n", stderr)
                exitCode = 1
            }
            semaphore.signal()
        }
        semaphore.wait()
        return exitCode
    }
}
