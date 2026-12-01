import AMRKit
import Testing

@Suite("QRInviteParser")
struct QRInviteParserTests {
    @Test("Parses LAN HTTP invite QR URL")
    func parseLANHTTPQR() throws {
        let parsed = try QRInviteParser.parse("http://192.168.1.42:8080/?invite=tok123&name=Living%20Mac")
        #expect(parsed.kind == .lanDirect)
        #expect(parsed.host == "192.168.1.42")
        #expect(parsed.port == 8080)
        #expect(parsed.inviteToken == "tok123")
        #expect(parsed.displayName == "Living Mac")
        #expect(parsed.isTLS == false)

        let profile = parsed.toHostProfile()
        #expect(profile.resolvedIP == "192.168.1.42")
        #expect(profile.webSocketURL?.absoluteString == "ws://192.168.1.42:8080/")
    }

    @Test("Parses amr:// deep link")
    func parseAMRDeepLink() throws {
        let parsed = try QRInviteParser.parse("amr://connect?host=macstudio.local&port=9090&invite=abc&name=Studio")
        #expect(parsed.kind == .lanDirect)
        #expect(parsed.host == "macstudio.local")
        #expect(parsed.port == 9090)
        #expect(parsed.inviteToken == "abc")
        #expect(parsed.displayName == "Studio")

        let profile = parsed.toHostProfile()
        #expect(profile.mDNSHostname == "macstudio.local")
        #expect(profile.resolvedIP == nil)
    }

    @Test("Parses bare IP and IP:Port strings")
    func parseBareAddress() throws {
        let bareIP = try QRInviteParser.parse("10.0.0.12")
        #expect(bareIP.host == "10.0.0.12")
        #expect(bareIP.port == 8080)

        let ipPort = try QRInviteParser.parse("10.0.0.12:8181")
        #expect(ipPort.host == "10.0.0.12")
        #expect(ipPort.port == 8181)
    }

    @Test("Parses future E2EE Cloud Relay fragment URL")
    func parseFutureCloudRelay() throws {
        let parsed = try QRInviteParser.parse("https://remote.amraudio.app/#s=srv_1&i=inv_2&k=pub_3")
        #expect(parsed.kind == .cloudRelay)
        #expect(parsed.relayServerId == "srv_1")
        #expect(parsed.inviteToken == "inv_2")
        #expect(parsed.relayPublicKey == "pub_3")
        #expect(parsed.isTLS == true)
    }

    @Test("Rejects empty input and unsupported schemes")
    func rejectInvalidInputs() {
        #expect(throws: QRInviteParseError.emptyInput) {
            try QRInviteParser.parse("   ")
        }
        #expect(throws: QRInviteParseError.unsupportedScheme("ftp")) {
            try QRInviteParser.parse("ftp://192.168.1.1/file")
        }
    }

    @Test("Formats IPv6 and scoped link-local hosts as valid WebSocket URLs")
    func formatIPv6AndScopedHostURL() throws {
        let bareV6 = try QRInviteParser.parse("fe80::1")
        #expect(bareV6.host == "[fe80::1]")
        #expect(bareV6.port == 8080)

        let scopedProfile = HostProfile(
            displayName: "Mac",
            host: "fe80::1%en0",
            port: 8080,
            resolvedIP: "fe80::1%en0"
        )
        #expect(scopedProfile.webSocketURL?.absoluteString == "ws://[fe80::1%25en0]:8080/")

        let alreadyEscaped = HostProfile(
            displayName: "Mac",
            host: "[fe80::1%25en0]",
            port: 8080,
            resolvedIP: "fe80::1%25en0"
        )
        #expect(alreadyEscaped.webSocketURL?.absoluteString == "ws://[fe80::1%25en0]:8080/")
    }

    @Test("Detects explicit port across IPv4, IPv6, and scheme URLs")
    func detectsExplicitPort() {
        #expect(QRInviteParser.hasExplicitPort(in: "10.0.0.5") == false)
        #expect(QRInviteParser.hasExplicitPort(in: "10.0.0.5:9090") == true)
        #expect(QRInviteParser.hasExplicitPort(in: "fe80::1") == false)
        #expect(QRInviteParser.hasExplicitPort(in: "[fe80::1]:9090") == true)
        #expect(QRInviteParser.hasExplicitPort(in: "http://192.168.1.5") == false)
        #expect(QRInviteParser.hasExplicitPort(in: "http://192.168.1.5:9090") == true)
        #expect(QRInviteParser.hasExplicitPort(in: "amr://connect?host=mac.local") == false)
        #expect(QRInviteParser.hasExplicitPort(in: "amr://connect?host=mac.local&port=9090") == true)
    }
}
