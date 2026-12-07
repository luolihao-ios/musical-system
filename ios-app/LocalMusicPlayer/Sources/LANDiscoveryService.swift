import Foundation
import Network
import Observation

struct DiscoveredLANDevice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let serviceType: String
    let suggestedKind: MusicSourceKind
    let suggestedURL: String
}

@MainActor
@Observable
final class LANDiscoveryService {
    private(set) var isScanning = false
    private(set) var devices: [DiscoveredLANDevice] = []
    private(set) var statusNote: String?

    private var browsers: [NWBrowser] = []
    private var stopTask: Task<Void, Never>?

    isolated deinit {
        stopTask?.cancel()
        for browser in browsers {
            browser.cancel()
        }
    }

    func scan() {
        stop()
        devices = []
        statusNote = nil
        isScanning = true

        let serviceTypes = ["_http._tcp", "_https._tcp", "_webdav._tcp", "_webdavs._tcp", "_smb._tcp"]
        for serviceType in serviceTypes {
            let params = NWParameters.tcp
            params.includePeerToPeer = true
            let browser = NWBrowser(for: .bonjour(type: serviceType, domain: "local."), using: params)
            browser.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .failed = state {
                        self.statusNote = String(localized: "请在系统设置中允许本地网络权限以扫描 NAS 设备")
                    }
                }
            }
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                let parsed = results.compactMap { result -> DiscoveredLANDevice? in
                    guard case .service(let name, let type, _, _) = result.endpoint else { return nil }
                    return Self.makeDevice(name: name, type: type)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    for item in parsed where !self.devices.contains(where: { $0.id == item.id }) {
                        self.devices.append(item)
                    }
                }
            }
            browser.start(queue: .global(qos: .utility))
            browsers.append(browser)
        }

        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            self.stop()
            if self.devices.isEmpty && self.statusNote == nil {
                self.statusNote = String(localized: "未发现局域网音乐服务，可直接手动填写 IP 与端口")
            }
        }
    }

    func stop() {
        stopTask?.cancel()
        stopTask = nil
        for browser in browsers {
            browser.cancel()
        }
        browsers.removeAll()
        isScanning = false
    }

    nonisolated static func makeDevice(name: String, type: String) -> DiscoveredLANDevice {
        let lower = name.lowercased()
        let hostSlug = name
            .replacingOccurrences(of: " ", with: "-")
            .addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? "nas"
        let scheme = type.contains("_https") || type.contains("_webdavs") ? "https" : "http"

        let kind: MusicSourceKind
        let port: String
        let path: String
        if lower.contains("navidrome") {
            kind = .navidrome
            port = ":4533"
            path = ""
        } else if lower.contains("jellyfin") {
            kind = .jellyfin
            port = ":8096"
            path = ""
        } else if lower.contains("emby") {
            kind = .emby
            port = ":8096"
            path = ""
        } else if lower.contains("fnos") || lower.contains("trim") || lower.contains("feiniu") || name.contains("飞牛") {
            kind = .fnos
            port = ":5666"
            path = "/dav"
        } else if lower.contains("subsonic") || lower.contains("airsonic") {
            kind = .subsonic
            port = ":4040"
            path = ""
        } else {
            kind = .webdav
            port = type.contains("_webdav") ? ":5244" : ""
            path = "/dav"
        }

        return DiscoveredLANDevice(
            id: "\(type)|\(name)",
            name: name,
            serviceType: type,
            suggestedKind: kind,
            suggestedURL: "\(scheme)://\(hostSlug).local\(port)\(path)"
        )
    }
}
