import CoreGraphics
import Foundation
import Network
import Testing
@testable import AMRKit

// MARK: - Lightweight Loopback HTTP Server (NWListener on 127.0.0.1:0)

private final class LoopbackHTTPTestServer: @unchecked Sendable {
    typealias Handler = @Sendable (String, String, [String: String], Data) -> (status: Int, contentType: String, body: Data)

    private let queue = DispatchQueue(label: "amr.test.http.server")
    private let listener: NWListener
    private let handler: Handler
    private(set) var port: Int = 0

    init(handler: @escaping Handler) throws {
        self.handler = handler
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        self.listener = try NWListener(using: params)
    }

    func start() async throws -> Int {
        try await withCheckedThrowingContinuation { cont in
            let resumed = LockBox(false)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard resumed.exchange(true) == false else { return }
                    let p = Int(self?.listener.port?.rawValue ?? 0)
                    self?.port = p
                    cont.resume(returning: p)
                case .failed(let err):
                    guard resumed.exchange(true) == false else { return }
                    cont.resume(throwing: err)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        let bufferBox = LockBox<Data>(Data())
        readHTTPChunk(conn: conn, bufferBox: bufferBox)
    }

    private func readHTTPChunk(conn: NWConnection, bufferBox: LockBox<Data>) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, _ in
            guard let self else {
                conn.cancel()
                return
            }
            if let data, !data.isEmpty {
                bufferBox.mutate { $0.append(data) }
            }
            let buffer = bufferBox.get()
            let sep = Data("\r\n\r\n".utf8)
            if let headerRange = buffer.range(of: sep) {
                let headerData = buffer[..<headerRange.lowerBound]
                let bodyStart = headerRange.upperBound
                let headerText = String(data: headerData, encoding: .utf8) ?? ""
                let lines = headerText.components(separatedBy: "\r\n")
                let reqLine = (lines.first ?? "").components(separatedBy: " ")
                let method = reqLine.count > 0 ? reqLine[0] : "GET"
                let path = reqLine.count > 1 ? reqLine[1] : "/"
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[k] = v
                    }
                }
                let expectedLen = Int(headers["content-length"] ?? "0") ?? 0
                let bodySlice = buffer[bodyStart...]
                if bodySlice.count < expectedLen && !isComplete {
                    self.readHTTPChunk(conn: conn, bufferBox: bufferBox)
                    return
                }
                let body = Data(bodySlice.prefix(expectedLen))
                let resp = self.handler(method, path, headers, body)
                let statusText = resp.status == 200 ? "OK" : (resp.status == 401 ? "Unauthorized" : "Error")
                let head = "HTTP/1.1 \(resp.status) \(statusText)\r\nContent-Type: \(resp.contentType)\r\nContent-Length: \(resp.body.count)\r\nConnection: close\r\n\r\n"
                var wire = Data(head.utf8)
                wire.append(resp.body)
                conn.send(content: wire, completion: .contentProcessed { _ in
                    conn.cancel()
                })
            } else if !isComplete {
                self.readHTTPChunk(conn: conn, bufferBox: bufferBox)
            } else {
                conn.cancel()
            }
        }
    }
}

// MARK: - Lightweight Loopback RFC 6455 WebSocket Server (NWListener + NWProtocolWebSocket)

private final class LoopbackWebSocketTestServer: @unchecked Sendable {
    typealias OnText = @Sendable (String, NWConnection) -> Void

    private let queue = DispatchQueue(label: "amr.test.ws.server")
    private let listener: NWListener
    private let lock = NSLock()
    private var connections: [NWConnection] = []
    private var onText: OnText

    init(onText: @escaping OnText) throws {
        self.onText = onText
        let params = NWParameters.tcp
        let wsOpts = NWProtocolWebSocket.Options()
        wsOpts.autoReplyPing = true
        params.defaultProtocolStack.applicationProtocols.insert(wsOpts, at: 0)
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        self.listener = try NWListener(using: params)
    }

    func setOnText(_ handler: @escaping OnText) {
        lock.withLock { self.onText = handler }
    }

    func start() async throws -> Int {
        try await withCheckedThrowingContinuation { cont in
            let resumed = LockBox(false)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard resumed.exchange(true) == false else { return }
                    cont.resume(returning: Int(self?.listener.port?.rawValue ?? 0))
                case .failed(let err):
                    guard resumed.exchange(true) == false else { return }
                    cont.resume(throwing: err)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
        let conns = lock.withLock { () -> [NWConnection] in
            let copy = connections
            connections.removeAll()
            return copy
        }
        for c in conns { c.cancel() }
    }

    func sendText(_ text: String, on conn: NWConnection) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "ws-text", metadata: [meta])
        conn.send(content: Data(text.utf8), contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    func sendBinary(_ data: Data, on conn: NWConnection) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .binary)
        let ctx = NWConnection.ContentContext(identifier: "ws-bin", metadata: [meta])
        conn.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    func broadcastText(_ text: String) {
        let conns = lock.withLock { connections }
        for c in conns {
            sendText(text, on: c)
        }
    }

    func broadcastBinary(_ data: Data) {
        let conns = lock.withLock { connections }
        for c in conns {
            sendBinary(data, on: c)
        }
    }

    func closeAllClients() {
        let conns = lock.withLock { connections }
        for c in conns {
            let meta = NWProtocolWebSocket.Metadata(opcode: .close)
            meta.closeCode = .protocolCode(.normalClosure)
            let ctx = NWConnection.ContentContext(identifier: "ws-close", metadata: [meta])
            c.send(content: Data("bye".utf8), contentContext: ctx, isComplete: true, completion: .contentProcessed { _ in
                c.cancel()
            })
        }
    }

    private func accept(_ conn: NWConnection) {
        lock.withLock { connections.append(conn) }
        conn.start(queue: queue)
        receiveNext(on: conn)
    }

    private func receiveNext(on conn: NWConnection) {
        conn.receiveMessage { [weak self] content, context, _, error in
            guard let self else { return }
            if error != nil {
                conn.cancel()
                return
            }
            if let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata {
                if meta.opcode == .close {
                    conn.cancel()
                    return
                }
            }
            if let content, let text = String(data: content, encoding: .utf8) {
                let handler = self.lock.withLock { self.onText }
                handler(text, conn)
            }
            self.receiveNext(on: conn)
        }
    }
}

// MARK: - Networking, Bonjour, Room DSP & Demo Transport Suite

@Suite("Networking (HTTP + WebSocket + Bonjour), Room DSP & Demo Coverage")
struct NetworkingAndDemoCoverageTests {

    // MARK: - AMRHTTPClient + ArtworkCacheManager HTTP

    @Test("AMRHTTPClient executes GET, POST, /api/media, /api/status, auth errors, and URL building over loopback")
    func httpClientEndToEndLoopback() async throws {
        let server = try LoopbackHTTPTestServer { method, path, headers, body in
            if path.hasPrefix("/api/auth_fail") {
                return (401, "application/json", Data(#"{"error":"Device unauthorized"}"#.utf8))
            }
            if path.hasPrefix("/api/forbidden") {
                return (403, "text/plain", Data("Forbidden".utf8))
            }
            if path.hasPrefix("/api/boom") {
                return (500, "application/json", Data(#"{"message":"Internal DSP fault"}"#.utf8))
            }
            if path.hasPrefix("/api/status") {
                let st = Data(#"{"player_state":"playing","position":12.5,"duration":240,"volume":45,"shuffle":false,"repeat":"off","playlist":"Jazz","is_radio":false,"audio_quality":"Lossless","is_music_app_running":true,"is_ducked":false,"lock_volume_100":true}"#.utf8)
                return (200, "application/json", st)
            }
            if path.hasPrefix("/api/media") && method == "POST" {
                return (200, "application/json", body)
            }
            if path.hasPrefix("/api/echo_headers") {
                let summary = "\(headers["x-amr-device-id"] ?? "")|\(headers["x-amr-device-secret"] ?? "")|\(headers["x-custom"] ?? "")"
                return (200, "text/plain", Data(summary.utf8))
            }
            if path.hasPrefix("/art/ok.png") {
                return (200, "image/png", Data([0x89, 0x50, 0x4E, 0x47]))
            }
            return (404, "text/plain", Data("not found".utf8))
        }
        let port = try await server.start()
        defer { server.stop() }

        let client = AMRHTTPClient()
        let profile = HostProfile(id: "http-1", displayName: "Loopback", host: "127.0.0.1", port: port)
        let base = try #require(profile.httpBaseURL)

        // buildURL variants
        #expect(client.buildURL(base: base, pathAndQuery: "") == nil)
        #expect(client.buildURL(base: base, pathAndQuery: "api/status")?.absoluteString.hasSuffix("/api/status") == true)
        #expect(client.buildURL(base: base, pathAndQuery: "https://example.com/with space")?.absoluteString.contains("%20") == true)
        #expect(client.buildURL(base: base, pathAndQuery: "/api/artwork?name=Blue Note")?.absoluteString.contains("%20") == true)

        // GET with auth headers
        let echo = try await client.fetchData(profile: profile, pathAndQuery: "/api/echo_headers", deviceId: "dev-1", deviceSecret: "sec-1")
        #expect(String(data: echo, encoding: .utf8) == "dev-1|sec-1|")

        // POST with additional headers
        let postEcho = try await client.postData(
            profile: profile,
            pathAndQuery: "/api/echo_headers",
            contentType: "application/octet-stream",
            additionalHeaders: ["X-Custom": "hi"],
            body: Data("payload".utf8),
            deviceId: "dev-2",
            deviceSecret: "sec-2"
        )
        #expect(String(data: postEcho, encoding: .utf8) == "dev-2|sec-2|hi")

        // postMediaCommand & fetchPlayerStatus
        let mediaResp = try await client.postMediaCommand(
            profile: profile,
            endpoint: "play_pause",
            params: ["source": .string("widget")],
            deviceId: "dev-1",
            deviceSecret: "sec-1"
        )
        #expect(String(data: mediaResp, encoding: .utf8)?.contains("play_pause") == true)

        let st = try await client.fetchPlayerStatus(profile: profile, deviceId: "dev-1", deviceSecret: "sec-1")
        #expect(st.isPlaying == true)
        #expect(st.volume == 45)

        // 401, 403, 500 error mapping
        do {
            _ = try await client.fetchData(profile: profile, pathAndQuery: "/api/auth_fail", deviceId: nil, deviceSecret: nil)
            Issue.record("Expected unauthorized")
        } catch AMRTransportError.unauthorized(let msg) {
            #expect(msg == "Device unauthorized")
        }

        do {
            _ = try await client.fetchData(profile: profile, pathAndQuery: "/api/forbidden", deviceId: nil, deviceSecret: nil)
            Issue.record("Expected unauthorized for 403")
        } catch AMRTransportError.unauthorized {}

        do {
            _ = try await client.fetchData(profile: profile, pathAndQuery: "/api/boom", deviceId: nil, deviceSecret: nil)
            Issue.record("Expected serverError for 500")
        } catch AMRTransportError.serverError(_, let msg) {
            #expect(msg == "Internal DSP fault")
        }

        // ArtworkCacheManager HTTP path (200 & 404)
        let artDir = FileManager.default.temporaryDirectory.appendingPathComponent("AMRArtHTTP-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: artDir) }
        let artCache = ArtworkCacheManager(diskDirectoryURL: artDir)
        let fetchedArt = try await artCache.resolveArtwork(for: "http://127.0.0.1:\(port)/art/ok.png")
        #expect(fetchedArt == .imageData(Data([0x89, 0x50, 0x4E, 0x47])))
        do {
            _ = try await artCache.resolveArtwork(for: "http://127.0.0.1:\(port)/art/missing.png")
            Issue.record("Expected 404 error")
        } catch AMRTransportError.serverError {}
    }

    // MARK: - AMRWebSocketClient End-to-End RFC 6455 Loopback

    @Test("AMRWebSocketClient executes full handshake, RPCs, outbound queueing, all push events, wake probe, and disconnect")
    func webSocketClientComprehensiveLoopback() async throws {
        let serverBox = LockBox<LoopbackWebSocketTestServer?>(nil)
        let receivedActions = LockBox<[String]>([])

        let server = try LoopbackWebSocketTestServer { text, conn in
            guard let srv = serverBox.get(),
                  let data = text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let action = obj["action"] as? String else { return }
            let id = obj["id"] as? String
            receivedActions.mutate { $0.append(action) }

            switch action {
            case "register_device":
                let resp = #"{"action":"register_device","id":"\#(id ?? "")","status":"ok","data":{"device_id":"ws-dev-1","short_id":"WS0001","device_name":"Test iPhone","device_type":"mobile","authorized":true,"removed":false,"device_secret":"ws-sec-99","lock_screen_controls":true}}"#
                srv.sendText(resp, on: conn)
            case "ping":
                let resp = #"{"action":"ping","id":"\#(id ?? "")","status":"ok","data":{}}"#
                srv.sendText(resp, on: conn)
            case "echo_by_action":
                // Omit `id` deliberately to test action-fallback waiter resolution
                let resp = #"{"action":"echo_by_action","status":"ok","data":{"ok":true}}"#
                srv.sendText(resp, on: conn)
            case "rpc_error":
                let resp = #"{"action":"rpc_error","id":"\#(id ?? "")","status":"error","error":"Bad param"}"#
                srv.sendText(resp, on: conn)
            case "rpc_cancelled":
                let resp = #"{"action":"rpc_cancelled","id":"\#(id ?? "")","status":"cancelled"}"#
                srv.sendText(resp, on: conn)
            case "rpc_timeout":
                // Deliberately do not reply
                break
            default:
                break
            }
        }
        serverBox.set(server)
        let port = try await server.start()
        defer { server.stop() }

        let client = AMRWebSocketClient()
        let collectedEvents = LockBox<[String]>([])
        let collectorTask = Task {
            for await evt in client.events {
                let tag: String = {
                    switch evt {
                    case .connectionStateChanged(let s): return "state:\(s)"
                    case .deviceAuthUpdated: return "device_auth"
                    case .deviceRegistrationSpoofRejected: return "spoof"
                    case .statusUpdated: return "status"
                    case .trackChanged: return "track_changed"
                    case .queueUpdated: return "queue"
                    case .libraryUpdated: return "library_updated"
                    case .libraryChanged: return "library_changed"
                    case .trackAddedToLibrary: return "track_added_to_library"
                    case .playlistsUpdated: return "playlists_updated"
                    case .playlistsLoaded: return "playlists_loaded"
                    case .playlistTracksLoaded: return "playlist_tracks"
                    case .albumsLoaded: return "albums_loaded"
                    case .dspSettingsUpdated: return "dsp_updated"
                    case .dspPresetChanged: return "dsp_preset"
                    case .roomAcousticUpdated: return "room"
                    case .lateNightDRCUpdated: return "drc"
                    case .masteringRestorationUpdated: return "mastering"
                    case .wledUpdated: return "wled"
                    case .audioDevicesUpdated: return "audio_devices"
                    case .signalPathTopologyUpdated: return "topology"
                    case .aiCuratorUpdated: return "ai_curator"
                    case .artworkPaletteUpdated: return "palette"
                    case .spectralRTA: return "rta"
                    case .spectralAnalysis: return "spectral"
                    case .cloudSyncUpdated: return "cloud_sync"
                    case .accountStatusUpdated: return "account"
                    case .userTokenStatusUpdated: return "user_token"
                    case .tvLibraryConfigUpdated: return "tv_config"
                    case .shareAccessQRUpdated: return "share_qr"
                    case .softwareUpdateStatusUpdated: return "sw_update"
                    case .stopAfterCurrentUpdated: return "stop_after"
                    case .ampVolumeUpdated: return "amp_vol"
                    case .ampPowerUpdated: return "amp_power"
                    case .normalizationPolicyUpdated: return "norm_policy"
                    case .operationCancelled: return "cancelled"
                    case .searchResults: return "search"
                    case .aiCurateResult: return "ai_curate"
                    case .sonicBridgeResult: return "sonic_bridge"
                    case .serverToast: return "toast"
                    case .serverError: return "server_error"
                    case .unknown(let name, _): return "unknown:\(name)"
                    }
                }()
                collectedEvents.mutate { $0.append(tag) }
            }
        }
        defer { collectorTask.cancel() }

        let profile = HostProfile(id: "ws-host-1", displayName: "Local WS", host: "127.0.0.1", port: port)
        let reg = AMRClientRegistrationInfo(
            deviceId: "ws-dev-1",
            deviceName: "Test iPhone",
            deviceType: .mobile,
            lockScreenControls: true,
            inviteToken: "inv-1",
            deviceSecret: "prev-sec"
        )

        // Verify disconnected errors before connect
        do {
            try await client.send(action: "play", params: [:])
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}
        do {
            _ = try await client.fetchHTTPData(pathAndQuery: "/api/status")
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}
        do {
            _ = try await client.postHTTPData(pathAndQuery: "/api/x", contentType: "text/plain", additionalHeaders: [:], body: Data())
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}

        await client.connect(to: profile, registration: reg)

        // Wait until authorized & connected
        let deadline = ContinuousClock.now + .seconds(3)
        while !(await client.isImmediatelyReadyForCommands) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(await client.isImmediatelyReadyForCommands == true)
        #expect(await client.activeProfile?.id == "ws-host-1")

        // resolveAuthenticatedEndpoint (same-origin, external origin, relative, empty)
        let sameOrigin = await client.resolveAuthenticatedEndpoint(pathOrURL: "http://127.0.0.1:\(port)/api/artwork.jpg")
        #expect(sameOrigin?.headers["X-AMR-Device-ID"] == "ws-dev-1")
        #expect(sameOrigin?.headers["X-AMR-Device-Secret"] == "ws-sec-99")
        let externalOrigin = await client.resolveAuthenticatedEndpoint(pathOrURL: "https://cdn.apple.com/art.jpg")
        #expect(externalOrigin?.headers.isEmpty == true)
        let relativePath = await client.resolveAuthenticatedEndpoint(pathOrURL: "/api/booklet.pdf")
        #expect(relativePath?.headers["X-AMR-Device-ID"] == "ws-dev-1")
        #expect(await client.resolveAuthenticatedEndpoint(pathOrURL: "   ") == nil)

        // Direct send & RPC variants
        try await client.send(action: "set_volume", params: ["volume": .int(50)])
        let fallbackEnv = try await client.request(action: "echo_by_action", params: [:], timeout: .seconds(2))
        #expect(fallbackEnv.status == "ok")

        do {
            _ = try await client.request(action: "rpc_error", params: [:], timeout: .seconds(2))
            Issue.record("Expected serverError")
        } catch AMRTransportError.serverError(let act, let msg) {
            #expect(act == "rpc_error")
            #expect(msg == "Bad param")
        }

        do {
            _ = try await client.request(action: "rpc_cancelled", params: [:], timeout: .seconds(2))
            Issue.record("Expected requestCancelled")
        } catch AMRTransportError.requestCancelled(let act) {
            #expect(act == "rpc_cancelled")
        }

        do {
            _ = try await client.request(action: "rpc_timeout", params: [:], timeout: .milliseconds(120))
            Issue.record("Expected timeout")
        } catch AMRTransportError.timeout(let act) {
            #expect(act == "rpc_timeout")
        }

        // Push every single event type through `handleIncomingMessage` + `dispatchIncomingEvent`
        let pushPayloads: [String] = [
            #"{"event":"status_update","data":{"player_state":"playing","position":5,"duration":200,"volume":40,"shuffle":false,"repeat":"off","playlist":"Mix","is_radio":false,"audio_quality":"Lossless","is_music_app_running":true,"is_ducked":false,"lock_volume_100":true}}"#,
            #"{"event":"track_changed","data":{"player_state":"playing","position":0,"duration":210,"volume":40,"shuffle":false,"repeat":"off","playlist":"Mix","is_radio":false,"audio_quality":"Lossless","is_music_app_running":true,"is_ducked":false,"lock_volume_100":true}}"#,
            #"{"event":"queue_updated","data":{"current":null,"upcoming":[],"history":[],"queue_revision":2}}"#,
            #"{"event":"library_updated","data":{}}"#,
            #"{"event":"library_changed","data":{"status":"ok","type":"track","deleted_count":1,"id":"t1","name":"Song 1","artist":"Art","album":"Alb"}}"#,
            #"{"event":"library_changed","data":{"status":"ok","type":""}}"#,
            #"{"event":"track_added_to_library","data":{"status":"ok","type":"track","id":"cat-55","track_id":55,"name":"New Track","artist":"New Art","album":"New Alb","artwork":"/api/art/55"}}"#,
            #"{"event":"playlists_updated","data":{}}"#,
            #"{"event":"playlists_result","data":{"playlists":[{"name":"P1","track_count":2}]}}"#,
            #"{"event":"albums_result","data":{"albums":[{"id":"a1","name":"A1","artist":"Art"}]}}"#,
            #"{"event":"dsp_settings_updated","data":{"mode":"passthrough"}}"#,
            #"{"event":"dsp_preset_changed","data":{"mode":"sdm_dop","dsd_rate":256}}"#,
            #"{"event":"room_acoustic_updated","data":{"enabled":false,"profiles":[]}}"#,
            #"{"event":"late_night_drc_updated","data":{"mode":"off","enabled":false}}"#,
            #"{"event":"mastering_restoration_updated","data":{"enabled":false}}"#,
            #"{"event":"wled_settings_updated","data":{"enabled":true,"mode":"vu_center"}}"#,
            #"{"event":"audio_devices_updated","data":{"devices":[]}}"#,
            #"{"event":"signal_path_topology","data":{"nodes":[],"amp_role":"preamp"}}"#,
            #"{"event":"ai_curator_settings","data":{"enabled":true,"suggestions":[],"pinned":[]}}"#,
            #"{"event":"artwork_palette_updated","data":{"ambient_rgb":[[200,50,60]]}}"#,
            #"{"event":"spectral_rta","data":[0.1,0.2,0.3]}"#,
            #"{"event":"rta_frame","data":{"rta_bands":[0.4,0.5,0.6]}}"#,
            #"{"event":"spectral_analysis","data":{"is_enabled":true,"verdict":"authentic"}}"#,
            #"{"event":"cloud_sync_status","data":{"enabled":true,"status":"synced"}}"#,
            #"{"event":"account_status","data":{"status":"ok","mac_apple_id":"u@example.com"}}"#,
            #"{"event":"search_results","data":{"query":"jazz","songs":[],"albums":[],"playlists":[],"artists":[]}}"#,
            #"{"event":"ai_curate_result","data":{"prompt":"chill","title":"Chill","songs":[],"albums":[]}}"#,
            #"{"event":"sonic_bridge_result","data":{"from_query":"A","to_query":"B","title":"Bridge","songs":[],"albums":[]}}"#,
            #"{"event":"toast","data":{"title":"AMR","message_en":"Saved","message_ru":"Сохранено"}}"#,
            #"{"event":"playlist_tracks","data":{"playlist":"P1","tracks":[]}}"#,
            #"{"event":"user_token_status","data":{"authorized":true,"storefront":"us"}}"#,
            #"{"event":"tv_library_config","data":{"show_my_station":true}}"#,
            #"{"event":"share_access_qr","data":{"share_url":"http://192.168.1.5:8080/?invite=x","base_url":"http://192.168.1.5:8080","invite_token":"x","lan_ip":"192.168.1.5","port":8080}}"#,
            #"{"event":"software_update_status","data":{"current_version":"3.1.0","latest_version":"3.2.0","phase":"update_available","update_available":true}}"#,
            #"{"event":"stop_after_current","data":{"stop_after_current":true}}"#,
            #"{"event":"step_volume","data":{"amp_volume":44,"amp_muted":false}}"#,
            #"{"event":"set_amp_power","data":{"powered_on":true}}"#,
            #"{"event":"normalization_policy","data":{"sound_check_enabled":true,"low_volume_smart_norm_enabled":false}}"#,
            #"{"action":"play","status":"cancelled"}"#,
            #"{"event":"unsolicited_err","status":"error","error":"Rate limit"}"#,
            #"{"event":"custom_future_event","data":{"x":1}}"#,
            #"not-json-at-all"#
        ]
        for msg in pushPayloads {
            server.broadcastText(msg)
        }
        // Also test binary `.data` frame path
        server.broadcastBinary(Data(#"{"event":"library_updated","data":{}}"#.utf8))
        try await Task.sleep(for: .milliseconds(250))

        let tags = Set(collectedEvents.get())
        for expected in [
            "status", "track_changed", "queue", "library_updated", "playlists_updated",
            "playlists_loaded", "albums_loaded", "dsp_updated", "dsp_preset", "room",
            "drc", "mastering", "wled", "audio_devices", "topology", "ai_curator",
            "palette", "rta", "spectral", "cloud_sync", "account", "search",
            "ai_curate", "sonic_bridge", "toast", "playlist_tracks", "user_token",
            "tv_config", "share_qr", "sw_update", "stop_after", "amp_vol", "amp_power", "norm_policy", "cancelled", "server_error", "unknown:custom_future_event"
        ] {
            #expect(tags.contains(expected), "Missing dispatched event: \(expected)")
        }

        // Wake health check & updateRegistration
        await client.updateRegistration(reg)
        try await Task.sleep(for: .milliseconds(850))
        await client.ensureHealthyConnectionOnWake()

        // Server closes connection -> triggers reconnect + pre-open outbound queue coalescing + flush
        server.closeAllClients()
        try await Task.sleep(for: .milliseconds(60))
        try await client.send(action: "set_volume", params: ["volume": .int(20)])
        try await client.send(action: "set_volume", params: ["volume": .int(35)])
        try await client.send(action: "play", params: [:])
        try await client.send(action: "pause", params: [:])
        try await client.send(action: "seek", params: ["position": .double(10)])

        let reconnectDeadline = ContinuousClock.now + .seconds(4)
        while !(await client.isImmediatelyReadyForCommands) && ContinuousClock.now < reconnectDeadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(await client.isImmediatelyReadyForCommands == true)

        // Test `reconnectNow()` + spoof-reject + removed device auth paths
        server.setOnText { text, conn in
            guard let srv = serverBox.get(),
                  let data = text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let action = obj["action"] as? String else { return }
            let id = obj["id"] as? String
            if action == "register_device" {
                let spoofResp = #"{"action":"register_device","id":"\#(id ?? "")","status":"ok","data":{"device_id":"ws-dev-1","short_id":"WS0001","device_name":"Test iPhone","device_type":"mobile","authorized":false,"removed":false}}"#
                srv.sendText(spoofResp, on: conn)
                // Follow with removed notification
                let removedPush = #"{"event":"device_auth_status","data":{"device_id":"ws-dev-1","short_id":"WS0001","device_name":"Test iPhone","device_type":"mobile","authorized":false,"removed":true}}"#
                srv.sendText(removedPush, on: conn)
            }
        }
        await client.reconnectNow()
        let spoofDeadline = ContinuousClock.now + .seconds(3)
        while !collectedEvents.get().contains("spoof") && ContinuousClock.now < spoofDeadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(collectedEvents.get().contains("spoof"))

        await client.disconnect()
        #expect(await client.activeProfile == nil)
    }

    // MARK: - BonjourDiscoveryService

    @Test("BonjourDiscoveryService host profile conversion, IP extraction, browser states, and TCP IP probe")
    @MainActor
    func bonjourDiscoveryServiceComprehensive() async throws {
        // DiscoveredAMRServer.toHostProfile variants
        let mdnsServer = DiscoveredAMRServer(id: "s1", name: "AMR (Kirill’s Mac mini)", host: "Kirills-Mac-mini.local.", port: 8080, version: "3.1.0")
        let mdnsProf = mdnsServer.toHostProfile()
        #expect(mdnsProf.mDNSHostname == "Kirills-Mac-mini.local")
        #expect(mdnsProf.host == "Kirills-Mac-mini.local")

        let ipServer = DiscoveredAMRServer(id: "s2", name: "Studio", host: "192.168.1.42", port: 8080)
        #expect(ipServer.toHostProfile().resolvedIP == "192.168.1.42")

        let ipv6Server = DiscoveredAMRServer(id: "s3", name: "Studio6", host: "fd00::1", port: 8080)
        #expect(ipv6Server.toHostProfile().resolvedIP == "fd00::1")

        let localhostRejected = DiscoveredAMRServer(id: "s4", name: "AMR (Kirill’s Mac)", host: "localhost", port: 8080)
        #expect(localhostRejected.toHostProfile().host == "Kirills-Mac.local")

        let emptySlug = DiscoveredAMRServer(id: "s5", name: "!!!", host: nil, port: 8080)
        #expect(emptySlug.toHostProfile().host == "localhost")

        // extractIP variants
        #expect(BonjourDiscoveryService.extractIP(from: nil) == nil)
        #expect(BonjourDiscoveryService.extractIP(from: .hostPort(host: .ipv4(.loopback), port: 8080)) == "127.0.0.1")
        #expect(BonjourDiscoveryService.extractIP(from: .hostPort(host: .ipv6(.loopback), port: 8080)) == "::1")
        #expect(BonjourDiscoveryService.extractIP(from: .hostPort(host: .ipv6(IPv6Address("fe80::1")!), port: 8080)) == "fe80::1")
        #expect(BonjourDiscoveryService.extractIP(from: .hostPort(host: .name("mac.local", nil), port: 8080)) == nil)

        // isPolicyDeniedError
        #expect(BonjourDiscoveryService.isPolicyDeniedError(.dns(-65570)) == true)
        #expect(BonjourDiscoveryService.isPolicyDeniedError(.posix(.ECONNREFUSED)) == false)

        // Browser state machine transitions
        let service = BonjourDiscoveryService()
        service.handleBrowserState(.setup)
        service.handleBrowserState(.ready)
        #expect(service.state == .browsing)
        service.handleBrowserState(.waiting(.dns(-65570)))
        #expect(service.state == .permissionDenied)
        service.handleBrowserState(.waiting(.posix(.ENETDOWN)))
        if case .failed = service.state {} else { Issue.record("Expected failed state") }
        service.handleBrowserState(.failed(.dns(-65570)))
        #expect(service.state == .permissionDenied)
        service.handleBrowserState(.failed(.posix(.ECONNREFUSED)))
        if case .failed = service.state {} else { Issue.record("Expected failed state") }
        service.handleBrowserState(.ready)
        service.handleBrowserState(.cancelled)
        #expect(service.state == .idle)

        // Start & stop browsing cleanly with a real loopback Bonjour `_amr._tcp` advertisement
        let bonjourQueue = DispatchQueue(label: "amr.test.bonjour.advertiser")
        let advertiserParams = NWParameters.tcp
        advertiserParams.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let advertiser = try NWListener(using: advertiserParams)
        advertiser.service = NWListener.Service(
            name: "AMR (UnitTest Mac)",
            type: "_amr._tcp",
            domain: "local.",
            txtRecord: NWTXTRecord(["version": "3.1.0", "host": "UnitTest-Mac.local"])
        )
        advertiser.newConnectionHandler = { conn in
            conn.start(queue: bonjourQueue)
            conn.cancel()
        }
        advertiser.start(queue: bonjourQueue)
        defer { advertiser.cancel() }

        service.startBrowsing()
        #expect(service.state == .browsing)
        let browseDeadline = ContinuousClock.now + .seconds(3)
        while service.servers.isEmpty && ContinuousClock.now < browseDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        if let found = service.servers.first {
            _ = await service.resolveConnectableProfile(for: found)
        }
        let resolvedProf = await service.resolveConnectableProfile(for: ipServer)
        #expect(resolvedProf.resolvedIP == "192.168.1.42")
        service.stopBrowsing()
        #expect(service.state == .idle)

        // ProbeResolutionBox live IPv4 success against loopback TCP listener
        let tcpServer = try LoopbackHTTPTestServer { _, _, _, _ in (200, "text/plain", Data()) }
        let tcpPort = try await tcpServer.start()
        defer { tcpServer.stop() }
        let liveEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: UInt16(tcpPort))!)
        let probedIP = await BonjourDiscoveryService.probeResolvedIP(endpoint: liveEndpoint)
        #expect(probedIP == "127.0.0.1")

        // Closed port triggers IPv4 failure -> fallback -> nil
        let deadEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: 1)!)
        let failedIP = await BonjourDiscoveryService.probeResolvedIP(endpoint: deadEndpoint)
        #expect(failedIP == nil)
    }

    // MARK: - RoomAcousticAnalyzerEngine

    @Test("AudioSampleRingCollector, RoomAcousticDSPAnalyzer & RoomMicrophoneCalibrator demo sweep + cancel")
    @MainActor
    func roomAcousticAnalyzerAndCalibratorCoverage() async throws {
        // Ring collector wrap-around & reset
        let ring = AudioSampleRingCollector()
        #expect(ring.latestWindow() == nil)
        let chunk = [Float](repeating: 0.25, count: 5000)
        chunk.withUnsafeBufferPointer { ptr in
            ring.append(channelSamples: ptr.baseAddress!, count: 0, sampleRate: 48000)
            ring.append(channelSamples: ptr.baseAddress!, count: ptr.count, sampleRate: 48000)
            #expect(ring.latestWindow() == nil)
            // Push enough to wrap around ring capacity (3 * 8192 = 24576)
            for _ in 0..<6 {
                ring.append(channelSamples: ptr.baseAddress!, count: ptr.count, sampleRate: 48000)
            }
        }
        let win = try #require(ring.latestWindow())
        #expect(win.samples.count == RoomAcousticDSPAnalyzer.fftSize)
        #expect(win.sampleRate == 48000)
        ring.reset()
        #expect(ring.latestWindow() == nil)

        // DSP edge guards
        #expect(RoomAcousticDSPAnalyzer.computeISO31BandPinkWeightedPowers(samples: [0.1, 0.2], sampleRate: 48000) == nil)
        #expect(RoomAcousticDSPAnalyzer.computeISO31BandPinkWeightedPowers(samples: [Float](repeating: 0, count: 8192), sampleRate: 4000) == nil)
        let targetCurve = RoomAcousticDSPAnalyzer.defaultHarmanTargetCurveDB()
        #expect(targetCurve.count == 31)
        let rawPowers = [Double](repeating: 1e-4, count: 31)
        let normWithMEMS = RoomAcousticDSPAnalyzer.normalizeRelativeCurveDB(powers: rawPowers, applyMEMSPreviewCompensation: true)
        let normNoMEMS = RoomAcousticDSPAnalyzer.normalizeRelativeCurveDB(powers: rawPowers, applyMEMSPreviewCompensation: false)
        #expect(normWithMEMS[0] > normNoMEMS[0])

        // RoomMicrophoneCalibrator Demo Mode sweep + cancel
        let store = AMRSessionStore(
            deviceName: "Calib iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory()
        )
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(100))

        #expect(RoomMicrophoneCalibrator.makeDefaultProfileName(session: store, custom: "  My Desk ") == "My Desk")
        #expect(RoomMicrophoneCalibrator.makeDefaultProfileName(session: store, custom: nil).contains("("))

        let calibrator = RoomMicrophoneCalibrator()
        #expect(calibrator.isRunning == false)
        calibrator.startCalibration(using: store, customProfileName: "Demo Calib")
        // Second call while running is ignored
        try await Task.sleep(for: .milliseconds(120))
        #expect(calibrator.isRunning == true)
        calibrator.startCalibration(using: store, customProfileName: "Ignored")

        // Wait for full demo sweep completion (~3.1s, generous deadline for parallel CPU load)
        let finishDeadline = ContinuousClock.now + .seconds(10)
        while calibrator.isRunning && ContinuousClock.now < finishDeadline {
            try await Task.sleep(for: .milliseconds(80))
        }
        #expect(calibrator.phase == .idle)

        // Start a second sweep and cancel mid-flight
        calibrator.startCalibration(using: store)
        try await Task.sleep(for: .milliseconds(150))
        calibrator.cancelCalibration(using: store)
        #expect(calibrator.phase == .idle)
        #expect(calibrator.liveMeasuredCurveDB == nil)
    }

    // MARK: - DemoAMRTransport Exhaustive Action Coverage

    @Test("DemoAMRTransport exercises every remaining RPC action, device switch, queue, library, AI & HTTP branch")
    func demoAMRTransportExhaustive() async throws {
        let demo = DemoAMRTransport()
        let host = HostProfile(id: "demo-1", displayName: "Demo", host: "127.0.0.1", port: 8080)
        let reg = AMRClientRegistrationInfo(deviceId: "d-1", deviceName: "iPhone", deviceType: .mobile)
        await demo.connect(to: host, registration: reg)
        await demo.reconnectNow()
        await demo.updateRegistration(reg)
        defer { Task { await demo.disconnect() } }

        // Basic transport, ping, auth, volume, amp, repeat cycle, shuffle, favorite
        for (action, params) in [
            ("register_device", [String: AnyCodable]()),
            ("ping", [:]),
            ("play", [:]),
            ("pause", [:]),
            ("play_pause", [:]),
            ("seek", ["position": .double(35.0)]),
            ("previous", [:]),
            ("previous", [:]),
            ("stop", [:]),
            ("step_volume", ["delta": .int(2)]),
            ("set_amp_power", ["on": .bool(false)]),
            ("set_amp_power", ["on": .bool(true)]),
            ("reconnect_amp", [:]),
            ("get_stereo_master_enforcement", [:]),
            ("toggle_amp_mute", [:]),
            ("set_lock_volume_100", ["enabled": .bool(false)]),
            ("set_lock_volume_100", ["enabled": .bool(true)]),
            ("set_dac_muting_guard", ["enabled": .bool(true)]),
            ("set_shuffle", [:]),
            ("set_shuffle", ["enabled": .bool(false)]),
            ("set_repeat", [:]),
            ("set_repeat", [:]),
            ("set_repeat", [:]),
            ("set_repeat", ["mode": .string("one")]),
            ("favorite", [:]),
            ("add_to_library", ["track_id": .string("demo-track-1")]),
            ("get_playlist_tracks", ["playlist": .string("Audiophile Reference 24/192")]),
            ("get_personal_mixes", [:]),
            ("get_motion_artwork", [:]),
            ("update_wled_palette", [:]),
            ("set_room_correction_enabled", ["enabled": .bool(true)]),
            ("select_room_profile", ["profile_id": .string("demo-room-1")]),
            ("start_room_test_signal", [:]),
            ("stop_room_test_signal", [:]),
            ("get_ai_curator_settings", [:]),
            ("check_for_updates", [:]),
            ("install_software_update", [:]),
            ("unknown_custom_action", [:])
        ] {
            let env = try await demo.request(action: action, params: params, timeout: .seconds(2))
            #expect(env.status == "ok")
        }

        // Device switching: Holo Audio Red (SDM-Link) -> Bluesound (blocked DLNA) -> Local Mac DAC
        _ = try await demo.request(action: "set_audio_device", params: ["uid": .string("dlna:demo-holo-red-sdmlink")], timeout: .seconds(2))
        _ = try await demo.request(action: "select_dsp_preset", params: ["preset_id": .string("builtin_dsd512_upnp_naa")], timeout: .seconds(2))
        _ = try await demo.request(action: "set_audio_device", params: ["uid": .string("demo-bluos-node")], timeout: .seconds(2))
        _ = try await demo.request(action: "deselect_dlna_renderer", params: [:], timeout: .seconds(2))

        // Search play / append, Sonic Bridge, AI pin toggle, library add/remove across all entity types
        let demoTrackParam = AnyCodable.dictionary([
            "id": .string("t-new"),
            "name": .string("New Song"),
            "artist": .string("New Artist"),
            "album": .string("New Album"),
            "duration": .double(200)
        ])
        _ = try await demo.request(action: "play_search_results", params: ["tracks": .array([demoTrackParam]), "title": .string("Search Mix")], timeout: .seconds(2))
        _ = try await demo.request(action: "append_search_results", params: ["tracks": .array([demoTrackParam])], timeout: .seconds(2))
        _ = try await demo.request(action: "add_playlist_to_library", params: ["name": .string("Saved Demo Album"), "artist": .string("Demo Artist"), "is_album": .bool(true), "tracks": .array([demoTrackParam])], timeout: .seconds(2))
        _ = try await demo.request(action: "add_playlist_to_library", params: ["name": .string("Saved Demo Playlist"), "is_album": .bool(false), "tracks": .array([demoTrackParam])], timeout: .seconds(2))
        _ = try await demo.request(action: "remove_from_library", params: ["type": .string("playlist"), "name": .string("Saved Demo Playlist")], timeout: .seconds(2))
        _ = try await demo.request(action: "remove_from_library", params: ["type": .string("album"), "name": .string("Saved Demo Album")], timeout: .seconds(2))
        _ = try await demo.request(action: "remove_from_library", params: ["type": .string("artist"), "name": .string("Demo Artist")], timeout: .seconds(2))
        _ = try await demo.request(action: "remove_from_library", params: ["type": .string("track"), "name": .string("Midnight in Kyoto")], timeout: .seconds(2))

        _ = try await demo.request(action: "toggle_ai_pin_prompt", params: ["prompt": .string("Warm tube jazz"), "label": .string("Tube Jazz")], timeout: .seconds(2))
        _ = try await demo.request(action: "toggle_ai_pin_prompt", params: ["prompt": .string("Warm tube jazz"), "label": .string("Tube Jazz")], timeout: .seconds(2))
        let bridgeEnv = try await demo.request(action: "build_sonic_bridge", params: ["from": .string("Miles Davis"), "to": .string("Daft Punk"), "steps": .int(8), "auto_play": .bool(true)], timeout: .seconds(2))
        #expect(bridgeEnv.status == "ok")

        // HTTP upload & unsupported HTTP paths
        let analyzeResp = try await demo.postHTTPData(pathAndQuery: "/api/room-measurement/analyze", contentType: "audio/wav", additionalHeaders: [:], body: Data([1, 2, 3]))
        #expect(!analyzeResp.isEmpty)
        do {
            _ = try await demo.postHTTPData(pathAndQuery: "/api/other", contentType: "text/plain", additionalHeaders: [:], body: Data())
            Issue.record("Expected invalidURL")
        } catch AMRTransportError.invalidURL {}
        do {
            _ = try await demo.fetchHTTPData(pathAndQuery: "/api/x")
            Issue.record("Expected invalidURL")
        } catch AMRTransportError.invalidURL {}

        // Trigger live playback second tick + track rollover + paletteForTrackIndex
        _ = try await demo.request(action: "play", params: [:], timeout: .seconds(2))
        _ = try await demo.request(action: "seek", params: ["position": .double(999.0)], timeout: .seconds(2))
        try await Task.sleep(for: .milliseconds(1150))
        _ = try await demo.request(action: "get_artwork_palette", params: [:], timeout: .seconds(2))
    }

    @Test("AMRWebSocketClient HTTP bridge, disconnected errors, request timeout, and registration error/decode failure branches")
    func webSocketClientEdgeBranches() async throws {
        let client = AMRWebSocketClient()

        // Disconnected guards
        do {
            _ = try await client.fetchHTTPData(pathAndQuery: "/api/status")
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}
        do {
            _ = try await client.postHTTPData(pathAndQuery: "/api/x", contentType: "text/plain", additionalHeaders: [:], body: Data())
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}
        do {
            try await client.send(action: "play", params: [:])
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}
        do {
            _ = try await client.request(action: "get_status", params: [:], timeout: .milliseconds(150))
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}

        // HTTP bridge connected to loopback HTTP server (test fetchHTTPData & postHTTPData via client)
        let httpServer = try LoopbackHTTPTestServer { method, path, _, body in
            if method == "POST" {
                return (200, "application/json", Data(#"{"echo":\#(body.count)}"#.utf8))
            }
            return (200, "application/json", Data(#"{"path":"\#(path)"}"#.utf8))
        }
        let httpPort = try await httpServer.start()
        defer { httpServer.stop() }

        let httpProfile = HostProfile(id: "ws-http", displayName: "WS HTTP", host: "127.0.0.1", port: httpPort)
        let reg = AMRClientRegistrationInfo(deviceId: "ws-edge-1", deviceName: "Edge iPhone", deviceType: .mobile, deviceSecret: "sec-edge")
        await client.connect(to: httpProfile, registration: reg)
        let fetched = try await client.fetchHTTPData(pathAndQuery: "/api/ping-test")
        #expect(String(data: fetched, encoding: .utf8)?.contains("/api/ping-test") == true)
        let posted = try await client.postHTTPData(
            pathAndQuery: "/api/upload",
            contentType: "application/octet-stream",
            additionalHeaders: ["X-Test": "1"],
            body: Data([1, 2, 3, 4, 5])
        )
        #expect(String(data: posted, encoding: .utf8)?.contains("5") == true)
        await client.disconnect()

        // WebSocket server returning register_device error, then invalid JSON decoding error, then silent timeout
        let wsBox = LockBox<LoopbackWebSocketTestServer?>(nil)
        let modeBox = LockBox<String>("error")
        let wsServer = try LoopbackWebSocketTestServer { text, conn in
            guard let srv = wsBox.get(),
                  let data = text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let action = obj["action"] as? String else { return }
            let id = obj["id"] as? String ?? ""
            let mode = modeBox.get()
            if action == "register_device" {
                if mode == "error" {
                    srv.sendText(#"{"action":"register_device","id":"\#(id)","status":"error","error":"Device banned"}"#, on: conn)
                } else if mode == "bad_json" {
                    srv.sendText(#"{"action":"register_device","id":"\#(id)","status":"ok","data":{"not_valid_auth":true}}"#, on: conn)
                } else if mode == "ok_silent_rpc" {
                    srv.sendText(#"{"action":"register_device","id":"\#(id)","status":"ok","data":{"device_id":"ws-edge-1","short_id":"EDG001","device_name":"Edge iPhone","device_type":"mobile","authorized":true,"device_secret":"sec-edge"}}"#, on: conn)
                }
            }
            // For "ok_silent_rpc", deliberately do NOT reply to ping/custom actions so timeout paths execute!
        }
        wsBox.set(wsServer)
        let wsPort = try await wsServer.start()
        defer { wsServer.stop() }

        let wsProfile = HostProfile(id: "ws-err", displayName: "WS Err", host: "127.0.0.1", port: wsPort)
        await client.connect(to: wsProfile, registration: reg)
        try await Task.sleep(for: .milliseconds(200))

        modeBox.set("bad_json")
        await client.reconnectNow()
        try await Task.sleep(for: .milliseconds(200))

        modeBox.set("ok_silent_rpc")
        await client.reconnectNow()
        let deadline = ContinuousClock.now + .seconds(2)
        while !(await client.isImmediatelyReadyForCommands) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(30))
        }
        // Trigger request timeout (short 120ms timeout when server stays silent)
        do {
            _ = try await client.request(action: "never_replies", params: [:], timeout: .milliseconds(120))
            Issue.record("Expected timeout")
        } catch AMRTransportError.timeout {}

        // Trigger ensureHealthyConnectionOnWake ping timeout -> immediate reconnect
        try await Task.sleep(for: .milliseconds(850))
        await client.ensureHealthyConnectionOnWake()
        await client.disconnect()
    }

    @Test("AIArtworkPaletteExtractor extracts vivid saliency-weighted palette from 256x256 high-contrast artwork")
    func aiArtworkPaletteRichImageCoverage() async throws {
        let width = 256
        let height = 256
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let dx = x - width / 2
                let dy = y - height / 2
                if dx * dx + dy * dy < 55 * 55 {
                    // Bright warm coral focal subject in center
                    pixels[idx] = 245
                    pixels[idx + 1] = 80
                    pixels[idx + 2] = 60
                    pixels[idx + 3] = 255
                } else if y < height / 2 {
                    // Deep royal indigo upper background
                    pixels[idx] = 35
                    pixels[idx + 1] = 55
                    pixels[idx + 2] = 190
                    pixels[idx + 3] = 255
                } else {
                    // Emerald teal lower background
                    pixels[idx] = 25
                    pixels[idx + 1] = 155
                    pixels[idx + 2] = 135
                    pixels[idx + 3] = 255
                }
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let cg = try #require(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())

        let extractor = AIArtworkPaletteExtractor()
        let rgb = await extractor.extractAmbientRGB(from: cg, cacheKey: "rich-256")
        #expect(rgb.count == 4)
        // Cache hit path
        let cached = await extractor.extractAmbientRGB(from: cg, cacheKey: "rich-256")
        #expect(cached == rgb)
    }
}

private final class LockBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func get() -> T { lock.withLock { value } }
    func set(_ newValue: T) { lock.withLock { value = newValue } }
    func exchange(_ newValue: T) -> T {
        lock.withLock {
            let old = value
            value = newValue
            return old
        }
    }
    func mutate(_ block: (inout T) -> Void) { lock.withLock { block(&value) } }
}
