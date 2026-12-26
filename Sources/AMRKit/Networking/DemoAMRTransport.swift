import Foundation

/// Full offline App Store Connect Demo Mode transport compiled in both Debug and Release builds.
/// Simulates a Studio Mac Pro running AMRMac v3.0 with USB DAC, Rotel TCP amplifier,
/// 31/32-band RTA telemetry, EBU R128 mastering metrics, playlists, library, albums, stations,
/// AI Curator, Sonic Bridge, DSP presets, Room EQ, and Booklet.
public actor DemoAMRTransport: AMRTransportProtocol {
    public nonisolated let isDemo: Bool = true
    public nonisolated let events: AsyncStream<AMRIncomingEvent>

    private let eventContinuation: AsyncStream<AMRIncomingEvent>.Continuation
    private var profile: HostProfile?
    private var registration: AMRClientRegistrationInfo?

    private var demoTracks: [TrackInfo] = []
    private var currentTrackIndex: Int = 0
    private var status: PlayerStatus
    private var dspState: DSPSettingsState
    private var signalPathTopology = SignalPathTopologyConfig()
    private var queueRevision: UInt64 = 1
    private var preDuckVolume: Int?
    private var lateNightState: LateNightDRCState
    private var masteringState: MasteringRestorationState
    private var roomState: RoomAcousticState
    private var audioDevices: AudioDevicesResponse
    private var wledSettings: WLEDSettings
    private var playlists: [PlaylistInfo]
    private var artists: [ArtistInfo]
    private var albums: [AlbumInfo]
    private var stations: [StationInfo]
    private var aiSettings: AICuratorSettings
    private var demoUserTokenAuthorized: Bool = true
    private var dlnaDiscoveryEnabled: Bool = false
    private var localDMREnabled: Bool = true
    private var tvConfig: TVLibraryConfiguration = TVLibraryConfiguration()
    private var softwareUpdateStatus = ServerSoftwareUpdateStatus(
        currentVersion: "3.1.0-demo",
        latestVersion: "3.1.0-demo",
        phase: .upToDate,
        updateAvailable: false,
        canInstallRemotely: false
    )

    private var playbackTickerTask: Task<Void, Never>?
    private var rtaTickerTask: Task<Void, Never>?
    private var rtaTickCount: Int = 0

    public init() {
        var continuation: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream<AMRIncomingEvent> { cont in
            continuation = cont
        }
        self.eventContinuation = continuation

        let tracks = Self.makeDemoTracks()
        self.demoTracks = tracks
#if DEBUG
        let startIndex = ProcessInfo.processInfo.arguments.contains("--demo-no-booklet") ? min(2, tracks.count - 1) : 0
        self.currentTrackIndex = startIndex
        let initialTrack = tracks[startIndex]
        let ampControlEnabled = !ProcessInfo.processInfo.arguments.contains("--demo-no-amp")
#else
        let initialTrack = tracks[0]
        let ampControlEnabled = true
#endif

        self.status = PlayerStatus(
            playerState: "playing",
            position: 68.0,
            duration: initialTrack.duration,
            volume: 42,
            shuffle: false,
            repeatMode: "off",
            playlist: "Audiophile Reference 24/192",
            isRadio: false,
            audioQuality: "Hi-Res Lossless (ALAC 24-bit/192kHz)",
            isMusicAppRunning: true,
            isDucked: false,
            isVolumeLockedTo100: true,
            track: initialTrack,
            audioDeviceName: "Chord Qutest (USB)",
            audioDeviceSampleRate: 192000,
            audioDeviceBitDepth: 24,
            isBitPerfect: true,
            isDacMutingGuardEnabled: true,
            dacMutingGuardMs: 250,
            spectralAnalysis: SpectralAnalysisInfo(
                isEnabled: true,
                isCached: true,
                verdict: "true_hires",
                verdictTitle: AMRLocalization.pick(
                    en: "Verified True Hi-Res",
                    ru: "Подлинный Hi-Res"
                ),
                verdictDescription: AMRLocalization.pick(
                    en: "Authentic studio Hi-Res master: active ultrasonic content and full 24-bit depth verified.",
                    ru: "Подлинный студийный Hi-Res мастер: зафиксирована живая ультразвуковая составляющая и активность всех 24 бит."
                ),
                isAuthentic: true,
                sampleRate: 192000,
                claimedBitDepth: 24,
                effectiveBitDepth: 24,
                cutoffFrequencyHz: 78400,
                nyquistFrequencyHz: 96000,
                ultrasonicEnergyDb: -48.6,
                highBandEnergyDb: -32.4,
                dynamicRangeCrestDb: 15.2,
                analyzedFramesCount: 120,
                ttDrScore: 14,
                ttDrStatus: "dynamic",
                integratedLufs: -16.4,
                shortTermLufs: -15.8,
                momentaryLufs: -14.1,
                loudnessRangeLu: 8.6,
                truePeakDbtp: -1.1,
                ispClipCount: 0,
                phaseCorrelation: 0.72,
                stereoWidthPercent: 48.0,
                channelBalanceDb: 0.0
            ),
            ampVolumeControlEnabled: ampControlEnabled,
            ampBrandName: "Rotel A14 MKII",
            ampVolume: 42,
            ampMaxVolume: 85,
            ampMuted: false,
            ampConnected: true,
            dspMode: "passthrough",
            dspBadge: "Bit-Perfect",
            dspProfile: "Direct PCM",
            dspIsHogMode: true,
            dspIsIntegerMode: true,
            dspCpuLoadPercent: 0.4,
            dspRingBufferFillPercent: 54.0,
            sourceSampleRate: 192000,
            sourceBitDepth: 24,
            sourceBitRate: 5120
        )

        let passthroughPresetName = AMRLocalization.pick(
            en: "Bit-Perfect Passthrough",
            ru: "Bit-Perfect Passthrough (Прямой тракт)"
        )
        let presets: [DSPPresetSummary] = [
            DSPPresetSummary(
                id: "builtin_passthrough",
                name: passthroughPresetName,
                subtitle: AMRLocalization.pick(
                    en: "Direct bit-exact PCM transfer without oversampling or modulation",
                    ru: "Прямая побитовая передача PCM без оверсэмплинга и модуляции"
                ),
                isBuiltIn: true,
                mode: "passthrough"
            ),
            DSPPresetSummary(
                id: "builtin_dsd512_upnp_naa",
                name: AMRLocalization.pick(
                    en: "Network Native DSD512 (UPnP / AMR NAA • 7EC-Balanced)",
                    ru: "Network Native DSD512 (UPnP / AMR NAA • 7EC-Balanced)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "7th-order 7EC-Balanced 1-bit modulator over SDM-Link / UPnP NAA (22.58 / 24.58 MHz)",
                    ru: "Модулятор 7-го порядка 7EC-Balanced через SDM-Link / UPnP NAA (22.58 / 24.58 МГц)"
                ),
                isBuiltIn: true,
                mode: "sdm_dop",
                dsdRate: 512,
                profile: "7EC-Balanced"
            ),
            DSPPresetSummary(
                id: "builtin_dsd256_sacd",
                name: AMRLocalization.pick(
                    en: "SACD Reference (DSD256 • 7EC-Balanced)",
                    ru: "SACD Эталон (DSD256 • 7EC-Balanced)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "7th-order Delta-Sigma modulation over DoP",
                    ru: "Дельта-сигма модуляция 7-го порядка поверх DoP"
                ),
                isBuiltIn: true,
                mode: "sdm_dop",
                dsdRate: 256
            ),
            DSPPresetSummary(
                id: "builtin_dsd256_super_metal",
                name: AMRLocalization.pick(
                    en: "Super-Detail (DSD256 • 7EC-Super)",
                    ru: "Сверхдетальность (DSD256 • 7EC-Super)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "Ultra-steep 7th-order modulator for maximum micro-dynamics",
                    ru: "Модулятор 7-го порядка с предельной микродинамикой"
                ),
                isBuiltIn: true,
                mode: "sdm_dop",
                dsdRate: 256
            ),
            DSPPresetSummary(
                id: "builtin_dsd128_transient",
                name: AMRLocalization.pick(
                    en: "Transient Speed (DSD128 • 7EC-Transient)",
                    ru: "Транзиентная атака (DSD128 • 7EC-Transient)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "Minimum-phase filter + 7th-order modulator over DoP 5.6 MHz",
                    ru: "Минимально-фазовый фильтр + модулятор 7-го порядка поверх DoP 5.6 МГц"
                ),
                isBuiltIn: true,
                mode: "sdm_dop",
                dsdRate: 128,
                profile: "7EC-Transient"
            ),
            DSPPresetSummary(
                id: "builtin_dsd64_spdif",
                name: AMRLocalization.pick(
                    en: "DoP 176.4k (DSD64 • Coax / Optical)",
                    ru: "DoP 176.4k (DSD64 • Коаксиал / Оптика)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "7th-order SDM over S/PDIF & AES/EBU 176.4 kHz DoP carrier",
                    ru: "Модуляция 7-го порядка для S/PDIF и AES/EBU (DoP 176.4 кГц)"
                ),
                isBuiltIn: true,
                mode: "sdm_dop",
                dsdRate: 64
            ),
            DSPPresetSummary(
                id: "builtin_hq_nos_r2r",
                name: AMRLocalization.pick(
                    en: "Multibit / R2R 24-Bit (NOS 768k • LNS15)",
                    ru: "Мультибит / R2R 24-бит (NOS 768k • LNS15)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "Sinc-M 262k oversampling + LNS15 shaper + ZOH sinc⁻¹ & FP64 ISP limiter",
                    ru: "Sinc-M 262k + шейпер LNS15 + ZOH sinc⁻¹ и FP64 True-Peak лимитер"
                ),
                isBuiltIn: true,
                mode: "hq_nos_pcm"
            ),
            DSPPresetSummary(
                id: "builtin_hq_nos_r2r20_minphase",
                name: AMRLocalization.pick(
                    en: "Discrete R2R 20-bit (Zero Pre-Ring • LNS15)",
                    ru: "Дискретный R2R 20-бит (Zero Pre-Ring • LNS15)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "True 20-bit MSB ladder masking + AMX 64k minimum-phase + LNS15 & ZOH sinc⁻¹",
                    ru: "Строгое 20-битное R2R-маскирование + AMX 64k мин-фаза + LNS15 и ZOH sinc⁻¹"
                ),
                isBuiltIn: true,
                mode: "hq_nos_pcm"
            )
        ]

        self.dspState = DSPSettingsState(
            activePresetId: "builtin_passthrough",
            activePresetName: passthroughPresetName,
            activePresetSubtitle: AMRLocalization.pick(
                en: "Direct bit-exact PCM transfer without oversampling or modulation",
                ru: "Прямая побитовая передача PCM без оверсэмплинга и модуляции"
            ),
            configuredPresetId: "builtin_passthrough",
            presets: presets,
            mode: "passthrough",
            configuredMode: "passthrough",
            dsdRate: 256,
            profile: "balanced",
            headroomDb: -0.5,
            isRunning: false,
            inputSampleRate: 192000,
            outputSampleRate: 192000,
            isHogMode: true,
            isIntegerMode: true,
            ringBufferFillPercent: 54.0,
            cpuLoadPercent: 0.4,
            outputDeviceName: "Chord Qutest (USB)",
            usbDacAvailable: true,
            supportsNosPcm: true,
            supportsDsdDop: true,
            maxDsdRate: 256,
            usbDacName: "Chord Qutest (USB)"
        )

        self.lateNightState = LateNightDRCState(
            mode: "off",
            enabled: false,
            profile: "gentle",
            title: AMRLocalization.pick(en: "Off (100% Bit-Perfect)", ru: "Выкл (100% Bit-Perfect)"),
            shortLabel: AMRLocalization.pick(en: "Off", ru: "Выкл"),
            subtitle: AMRLocalization.pick(
                en: "Direct 100% Bit-Perfect signal path without dynamic processing.",
                ru: "Прямой 100% Bit-Perfect тракт без динамической обработки сигнала."
            ),
            modes: [
                OptionModeDescriptor(
                    id: "off",
                    title: AMRLocalization.pick(en: "Off (100% Bit-Perfect)", ru: "Выкл (100% Bit-Perfect)"),
                    shortLabel: AMRLocalization.pick(en: "Off", ru: "Выкл"),
                    subtitle: AMRLocalization.pick(en: "Direct 100% Bit-Perfect path", ru: "Прямой 100% Bit-Perfect тракт")
                ),
                OptionModeDescriptor(
                    id: "gentle",
                    title: AMRLocalization.pick(en: "Gentle — Jazz / Vocals (up to +6 dB)", ru: "Деликатный — Джаз / Вокал (до +6 дБ)"),
                    shortLabel: AMRLocalization.pick(en: "Gentle", ru: "Деликатный"),
                    subtitle: AMRLocalization.pick(en: "Preserves microdynamics at low volume", ru: "Сохраняет микродинамику на малой громкости")
                ),
                OptionModeDescriptor(
                    id: "concert",
                    title: AMRLocalization.pick(en: "Night Concert — Symphony / OST (up to +9.5 dB)", ru: "Ночной концерт — Симфония / OST (до +9.5 дБ)"),
                    shortLabel: AMRLocalization.pick(en: "Concert", ru: "Концерт"),
                    subtitle: AMRLocalization.pick(en: "Tames dynamic peaks in orchestral music", ru: "Выравнивание пиков симфонической музыки")
                )
            ]
        )

        self.masteringState = MasteringRestorationState(
            enabled: false,
            declipMode: "off",
            declipEnabled: false,
            declipTitle: AMRLocalization.pick(en: "Off (100% Bit-Perfect)", ru: "Выкл (100% Bit-Perfect)"),
            declipShortLabel: "100% Bit-Perfect",
            declipSubtitle: AMRLocalization.pick(
                en: "Direct 100% Bit-Perfect path without clipped-peak reconstruction.",
                ru: "Прямой 100% Bit-Perfect тракт без реконструкции срезанных пиков."
            ),
            deesserMode: "off",
            deesserEnabled: false,
            deesserTitle: AMRLocalization.pick(en: "Off (100% Bit-Perfect)", ru: "Выкл (100% Bit-Perfect)"),
            deesserShortLabel: "100% Bit-Perfect",
            deesserSubtitle: AMRLocalization.pick(
                en: "Direct 100% Bit-Perfect path without dynamic sibilance control.",
                ru: "Прямой 100% Bit-Perfect тракт без динамического подавления сибилянтов."
            ),
            declipModes: [
                OptionModeDescriptor(
                    id: "off",
                    title: AMRLocalization.pick(en: "Off (100% Bit-Perfect)", ru: "Выкл (100% Bit-Perfect)"),
                    shortLabel: AMRLocalization.pick(en: "Off", ru: "Выкл"),
                    subtitle: AMRLocalization.pick(en: "Direct bit-exact signal path", ru: "Прямой побитовый тракт")
                ),
                OptionModeDescriptor(
                    id: "auto",
                    title: AMRLocalization.pick(en: "Auto — Smart Guard (DR ≤ 10)", ru: "Авто — Умная защита (DR ≤ 10)"),
                    shortLabel: AMRLocalization.pick(en: "Auto", ru: "Авто"),
                    subtitle: AMRLocalization.pick(en: "Engages only on brickwalled masters", ru: "Включается только на зажатых релизах")
                ),
                OptionModeDescriptor(
                    id: "gentle",
                    title: AMRLocalization.pick(en: "Gentle (up to +2.8 dB peaks)", ru: "Деликатный (до +2.8 дБ пиков)"),
                    shortLabel: AMRLocalization.pick(en: "Gentle", ru: "Деликатный"),
                    subtitle: AMRLocalization.pick(en: "Soft transient reconstruction", ru: "Мягкое восстановление транзиентов")
                ),
                OptionModeDescriptor(
                    id: "studio",
                    title: AMRLocalization.pick(en: "Studio Restoration (up to +4.2 dB)", ru: "Студийная реставрация (до +4.2 дБ)"),
                    shortLabel: AMRLocalization.pick(en: "Studio", ru: "Студия"),
                    subtitle: AMRLocalization.pick(en: "Cubic spline recovery for Loudness War", ru: "Кубический сплайн для Loudness War")
                )
            ],
            deesserModes: [
                OptionModeDescriptor(
                    id: "off",
                    title: AMRLocalization.pick(en: "Off (100% Bit-Perfect)", ru: "Выкл (100% Bit-Perfect)"),
                    shortLabel: AMRLocalization.pick(en: "Off", ru: "Выкл"),
                    subtitle: AMRLocalization.pick(en: "Direct bit-exact signal path", ru: "Прямой побитовый тракт")
                ),
                OptionModeDescriptor(
                    id: "gentle",
                    title: AMRLocalization.pick(en: "Gentle — Planars / HF (up to -3.5 dB)", ru: "Деликатный — Планары / ВЧ (до -3.5 дБ)"),
                    shortLabel: AMRLocalization.pick(en: "Gentle", ru: "Деликатный"),
                    subtitle: AMRLocalization.pick(en: "Softens 6–9 kHz on bright chains", ru: "Смягчает 6-9 кГц на ярких трактах")
                ),
                OptionModeDescriptor(
                    id: "vocal",
                    title: AMRLocalization.pick(en: "Studio Weiss — Vocals (up to -6.0 dB)", ru: "Студийный Weiss — Вокал (до -6.0 дБ)"),
                    shortLabel: "Weiss",
                    subtitle: AMRLocalization.pick(en: "Precision sibilance attenuation", ru: "Точный контроль сибилянтов")
                )
            ]
        )

        let measuredResponse: [Double] = (0..<31).map { idx in
            sin(Double(idx) * 0.45) * 4.2 + (idx < 5 ? 3.5 : -0.6)
        }
        let targetCurve: [Double] = (0..<31).map { idx in
            if idx < 6 { return 1.5 - Double(idx) * 0.25 }
            if idx > 22 { return -Double(idx - 22) * 0.35 }
            return 0.0
        }
        let correctedResponse: [Double] = (0..<31).map { idx in
            sin(Double(idx) * 0.45) * 0.8
        }
        let demoRoomProfile = RoomAcousticProfile(
            id: "living-room-demo",
            name: AMRLocalization.pick(
                en: "Living Room — B&W 705 S3",
                ru: "Гостиная — B&W 705 S3"
            ),
            measuredOnDevice: "iPhone Pro",
            createdAt: "1764354000",
            measuredResponseDB: measuredResponse,
            targetCurveDB: targetCurve,
            correctedResponseDB: correctedResponse,
            maxPeakDeviationDB: 6.4,
            eqBands: [
                RoomEQBand(frequencyHz: 48, gainDB: -5.2, q: 3.1, filterType: .peaking),
                RoomEQBand(frequencyHz: 125, gainDB: -2.8, q: 1.8, filterType: .peaking),
                RoomEQBand(frequencyHz: 630, gainDB: 1.9, q: 1.4, filterType: .peaking),
                RoomEQBand(frequencyHz: 8000, gainDB: -1.4, q: 0.9, filterType: .highShelf)
            ],
            preampGainDB: -2.0
        )

        self.roomState = RoomAcousticState(
            enabled: false,
            isTestSignalPlaying: false,
            activeProfileId: demoRoomProfile.id,
            activeProfile: demoRoomProfile,
            profiles: [demoRoomProfile]
        )

        let chord = AudioOutputDevice(
            id: 42,
            uid: "demo-chord-qutest",
            name: "Chord Qutest (USB)",
            icon: "hifispeaker.2",
            currentSampleRate: 192000,
            availableSampleRates: [44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000, 768000],
            isDefault: true,
            transportType: "USB",
            isUSB: true,
            maxBitDepth: 32,
            supportsNOS: true,
            supportsDSDDoP: true,
            maxDSDRate: 256
        )
        let holoRed = AudioOutputDevice(
            id: 88,
            uid: "dlna:demo-holo-red-sdmlink",
            name: "Holo Audio Red (NAA)",
            icon: "network",
            currentSampleRate: 192000,
            availableSampleRates: [44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000, 705600, 768000],
            isDefault: false,
            type: "dlna",
            transportProtocol: "upnp_native_dsd",
            manufacturer: "Holo Audio",
            model: "Red SDM-Link",
            isUSB: false,
            maxBitDepth: 32,
            supportsNOS: true,
            supportsDSDDoP: true,
            maxDSDRate: 512,
            maxSampleRate: 768000,
            supportsNativeDSD: true,
            preferredDSDContainer: "dsd_u32_be",
            preferredDSDMimeType: "audio/x-sdmlink",
            isSDMLink: true,
            hasSDMLinkCapability: true,
            sdmLinkEnabled: true,
            sdmLinkTransport: "udp-iso",
            sdmLinkPort: 49153
        )
        let bluos = AudioOutputDevice(
            id: 77,
            uid: "demo-bluos-node",
            name: "Bluesound NODE X (Living Room)",
            icon: "wifi",
            currentSampleRate: 96000,
            availableSampleRates: [44100, 48000, 96000, 192000],
            isDefault: false,
            type: "dlna",
            transportProtocol: "bluos",
            manufacturer: "Bluesound",
            model: "NODE X",
            isUSB: false,
            maxBitDepth: 24,
            supportsNOS: false,
            supportsDSDDoP: false
        )
        self.audioDevices = AudioDevicesResponse(devices: [chord, holoRed, bluos], currentDevice: chord)

        self.wledSettings = WLEDSettings(
            enabled: true,
            ip: "192.168.1.94",
            udpPort: 21324,
            mode: "vu_center",
            ledCount: 120,
            brightness: 204,
            idleAutoOffSeconds: 300,
            idleSleeping: false
        )

        self.playlists = Self.makeDemoPlaylists()
        self.artists = Self.makeDemoArtists()
        self.albums = Self.makeDemoAlbums(tracks: tracks)
        self.stations = Self.makeDemoStations()

        self.aiSettings = AICuratorSettings(
            enabled: true,
            isAppleSilicon: true,
            engine: "Apple Silicon Neural Engine (Demo)",
            suggestions: [
                AIPromptItem(
                    label: "Midnight Jazz Trio",
                    prompt: "Warm acoustic jazz trio recordings with upright bass and brushed drums",
                    labelRU: "Полуночное джазовое трио",
                    promptRU: "Тёплый акустический джаз: контрабас, рояль и щётки в хай-резе"
                ),
                AIPromptItem(
                    label: "Analog Synth Meditation",
                    prompt: "Wide stereo analog synthesizers for late evening deep focus",
                    labelRU: "Аналоговый эмбиент",
                    promptRU: "Пространственные аналоговые синтезаторы для глубокого погружения",
                    isPinned: true
                ),
                AIPromptItem(
                    label: "Audiophile Acoustic Reference",
                    prompt: "High dynamic range studio acoustic recordings DR13+",
                    labelRU: "Эталонная акустика DR13+",
                    promptRU: "Аудиофильские студийные записи с высоким динамическим диапазоном"
                )
            ],
            pinned: []
        )
    }

    public var activeProfile: HostProfile? {
        profile
    }

    public func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        self.profile = profile
        self.registration = registration

        eventContinuation.yield(.connectionStateChanged(.demo))
        eventContinuation.yield(.deviceAuthUpdated(Self.demoAuth(registration: registration)))
        eventContinuation.yield(.statusUpdated(status))
        eventContinuation.yield(.queueUpdated(currentQueueInfo()))
        eventContinuation.yield(.dspSettingsUpdated(dspState))
        eventContinuation.yield(.audioDevicesUpdated(audioDevices))
        eventContinuation.yield(.roomAcousticUpdated(roomState))
        eventContinuation.yield(.lateNightDRCUpdated(lateNightState))
        eventContinuation.yield(.masteringRestorationUpdated(masteringState))
        eventContinuation.yield(.spectralRTA(nextDemoRTABands()))

        startTickers()
    }

    public func disconnect() async {
        playbackTickerTask?.cancel()
        playbackTickerTask = nil
        rtaTickerTask?.cancel()
        rtaTickerTask = nil
        profile = nil
        eventContinuation.yield(.connectionStateChanged(.disconnected))
    }

    public func reconnectNow() async {
        if let profile, let registration {
            await connect(to: profile, registration: registration)
        }
    }

    public func updateRegistration(_ registration: AMRClientRegistrationInfo) async {
        self.registration = registration
        eventContinuation.yield(.deviceAuthUpdated(Self.demoAuth(registration: registration)))
    }

    public func send(action: String, params: [String: AnyCodable]) async throws {
        _ = try await request(action: action, params: params, timeout: .seconds(5))
    }

    public func request(
        action: String,
        params: [String: AnyCodable],
        timeout: Duration
    ) async throws -> AMRRPCEnvelope {
        switch action {
        case "register_device", "get_device_status":
            let reg = registration ?? AMRClientRegistrationInfo(deviceId: "demo-device", deviceName: "iPhone")
            return try .encoding(Self.demoAuth(registration: reg), action: action)

        case "ping":
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{\"pong\":true}".utf8))

        case "get_status":
            return try .encoding(status, action: action)

        case "play":
            status.playerState = "playing"
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "pause":
            status.playerState = "paused"
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "stop":
            status.playerState = "stopped"
            status.position = 0
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "play_pause":
            status.playerState = status.isPlaying ? "paused" : "playing"
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "next":
            advanceTrack(delta: 1)
            return try .encoding(status, action: action)

        case "previous":
            if status.position > 3.0 {
                status.position = 0
                eventContinuation.yield(.statusUpdated(status))
            } else {
                advanceTrack(delta: -1)
            }
            return try .encoding(status, action: action)

        case "seek":
            let target = params["position"]?.doubleValue ?? params["seconds"]?.doubleValue ?? status.position
            status.position = max(0, min(status.duration, target))
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "set_volume":
            let maxVol = status.effectiveMaxVolume
            let raw = params["volume"]?.intValue ?? Int((params["volume"]?.doubleValue ?? Double(status.effectiveVolume)).rounded())
            let clamped = max(0, min(maxVol, raw))
            status.volume = clamped
            status.ampVolume = clamped
            status.ampMuted = false
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "step_volume", "amp_step_volume":
            let delta = max(-10, min(10, params["delta"]?.intValue ?? params["step"]?.intValue ?? 1))
            let maxVol = status.effectiveMaxVolume
            let nextVol = max(0, min(maxVol, status.effectiveVolume + delta))
            status.volume = nextVol
            status.ampVolume = nextVol
            if delta > 0 { status.ampMuted = false }
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding([
                "status": AnyCodable.string("ok"),
                "volume": AnyCodable.int(nextVol),
                "amp_volume": AnyCodable.int(nextVol)
            ], action: action)

        case "set_amp_power", "toggle_amp_power":
            let targetOn = params["on"]?.boolValue
                ?? params["powered_on"]?.boolValue
                ?? params["power"]?.boolValue
                ?? params["enabled"]?.boolValue
                ?? !(status.ampPoweredOn ?? true)
            status.ampPoweredOn = targetOn
            status.ampWarmingUp = false
            status.ampWarmupRemainingSec = 0
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding([
                "status": AnyCodable.string("ok"),
                "amp_powered_on": AnyCodable.bool(targetOn),
                "amp_volume": AnyCodable.int(status.effectiveVolume),
                "amp_muted": AnyCodable.bool(status.ampMuted ?? false)
            ], action: action)

        case "reconnect_amp", "amp_reconnect":
            status.ampConnected = true
            status.ampReconnecting = false
            status.ampReconnectAttempt = 0
            status.ampLastError = nil
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding([
                "status": AnyCodable.string("ok"),
                "amp_connected": AnyCodable.bool(true),
                "amp_reconnecting": AnyCodable.bool(false)
            ], action: action)

        case "set_stereo_master_enforcement", "stereo_master_enforcement":
            let enabled = params["enabled"]?.boolValue ?? params["stereo_master_enforced"]?.boolValue ?? !(status.isStereoMasterEnforced ?? false)
            status.isStereoMasterEnforced = enabled
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding([
                "status": AnyCodable.string("ok"),
                "stereo_master_enforced": AnyCodable.bool(enabled)
            ], action: action)

        case "get_stereo_master_enforcement":
            return try .encoding([
                "status": AnyCodable.string("ok"),
                "stereo_master_enforced": AnyCodable.bool(status.isStereoMasterEnforced ?? false)
            ], action: action)

        case "set_stop_after_current", "toggle_stop_after_current", "stop_after_current":
            let enabled = params["enabled"]?.boolValue
                ?? params["stop_after_current"]?.boolValue
                ?? !(status.stopAfterCurrent ?? false)
            status.stopAfterCurrent = enabled
            queueRevision &+= 1
            var ack: [String: AnyCodable] = [
                "status": .string("ok"),
                "stop_after_current": .bool(enabled),
                "queue_revision": .int(Int(queueRevision))
            ]
            if let mutId = params["client_mutation_id"]?.intValue {
                ack["client_mutation_id"] = .int(mutId)
            }
            eventContinuation.yield(.statusUpdated(status))
            eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            return try .encoding(ack, action: action)

        case "get_signal_path_topology", "signal_path_topology":
            var payload = signalPathTopology
            if payload.deviceUid.isEmpty {
                payload.deviceUid = "usb:chord-qutest"
                payload.deviceName = status.audioDeviceName ?? "Chord Qutest (USB)"
            }
            return try .encoding(payload, action: action)

        case "set_signal_path_topology":
            throw AMRTransportError.serverError(
                action: action,
                message: AMRLocalization.pick(
                    en: "Signal path topology is configured per output device in AMR Settings on Mac",
                    ru: "Настройка тракта сигнала выполняется отдельно для каждого устройства вывода в настройках приложения AMR на Mac"
                )
            )

        case "toggle_amp_mute":
            status.ampMuted = !(status.ampMuted ?? false)
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "set_lock_volume_100":
            let locked = params["enabled"]?.boolValue ?? params["locked"]?.boolValue ?? !status.isVolumeLockedTo100
            status.isVolumeLockedTo100 = locked
            recomputeBitPerfectState()
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "set_dac_muting_guard":
            let enabled = params["enabled"]?.boolValue ?? !(status.isDacMutingGuardEnabled ?? false)
            status.isDacMutingGuardEnabled = enabled
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "set_shuffle":
            if let explicit = params["enabled"]?.boolValue ?? params["shuffle"]?.boolValue {
                status.shuffle = explicit
            } else {
                status.shuffle.toggle()
            }
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(["status": AnyCodable.string("ok"), "shuffle": AnyCodable.bool(status.shuffle)], action: action)

        case "set_repeat":
            if let explicitMode = params["mode"]?.stringValue ?? params["repeat"]?.stringValue {
                status.repeatMode = explicitMode
            } else {
                switch status.repeatMode {
                case "off": status.repeatMode = "all"
                case "all": status.repeatMode = "one"
                default: status.repeatMode = "off"
                }
            }
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(["status": "ok", "repeat": status.repeatMode], action: action)

        case "favorite":
            if var track = status.track {
                if let explicit = params["favorited"]?.boolValue ?? params["enabled"]?.boolValue {
                    track.favorited = explicit
                } else {
                    track.favorited.toggle()
                }
                status.track = track
                demoTracks[currentTrackIndex] = track
            }
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(status, action: action)

        case "add_to_library":
            let targetName = params["name"]?.stringValue ?? ""
            let targetArtist = params["artist"]?.stringValue ?? ""
            let targetAlbum = params["album"]?.stringValue ?? ""
            let targetId = params["id"]?.stringValue ?? ""
            var addedTrack: TrackInfo
            if let idx = demoTracks.firstIndex(where: { $0.name == targetName || (!targetId.isEmpty && $0.id == targetId) }) {
                demoTracks[idx].isLocal = true
                demoTracks[idx].inLibrary = true
                if idx == currentTrackIndex { status.track = demoTracks[idx] }
                addedTrack = demoTracks[idx]
            } else {
                addedTrack = TrackInfo(
                    id: targetId,
                    numericId: params["track_id"]?.intValue,
                    name: targetName,
                    artist: targetArtist,
                    album: targetAlbum,
                    isLocal: true,
                    inLibrary: true,
                    catalogId: targetId.isEmpty ? nil : targetId
                )
            }
            eventContinuation.yield(.trackAddedToLibrary(addedTrack))
            eventContinuation.yield(.statusUpdated(status))
            eventContinuation.yield(.libraryUpdated)
            return try .encoding([
                "status": AnyCodable.string("ok"),
                "type": AnyCodable.string("track"),
                "id": AnyCodable.string(addedTrack.catalogId ?? addedTrack.id),
                "name": AnyCodable.string(addedTrack.name),
                "artist": AnyCodable.string(addedTrack.artist),
                "album": AnyCodable.string(addedTrack.album)
            ], action: action)

        case "remove_from_library":
            let targetType = (params["type"]?.stringValue ?? "track").lowercased()
            let targetName = params["name"]?.stringValue ?? ""
            let targetArtist = params["artist"]?.stringValue ?? ""
            let targetId = params["id"]?.stringValue ?? ""
            switch targetType {
            case "playlist":
                playlists.removeAll { $0.id == targetId || $0.name.caseInsensitiveCompare(targetName) == .orderedSame }
                eventContinuation.yield(.playlistsLoaded(playlists))
            case "album":
                albums.removeAll { $0.id == targetId || $0.name.caseInsensitiveCompare(targetName) == .orderedSame }
                eventContinuation.yield(.albumsLoaded(albums))
            case "artist":
                let cleanArtist = !targetArtist.isEmpty ? targetArtist : targetName
                artists.removeAll { $0.name.caseInsensitiveCompare(cleanArtist) == .orderedSame }
                albums.removeAll { $0.artist.caseInsensitiveCompare(cleanArtist) == .orderedSame }
            default:
                if let idx = demoTracks.firstIndex(where: { $0.name == targetName || $0.id == targetId }) {
                    demoTracks[idx].isLocal = false
                    if idx == currentTrackIndex { status.track = demoTracks[idx] }
                }
            }
            eventContinuation.yield(.statusUpdated(status))
            eventContinuation.yield(.libraryUpdated)
            return AMRRPCEnvelope(action: action)

        case "get_queue":
            return try .encoding(currentQueueInfo(), action: action)

        case "queue_play_index", "play_queue_index":
            let upcomingIdx = params["index"]?.intValue ?? 0
            let targetIdx = currentTrackIndex + 1 + upcomingIdx
            if upcomingIdx >= 0 && demoTracks.indices.contains(targetIdx) {
                currentTrackIndex = targetIdx
                applyCurrentTrack(autoPlay: true)
            }
            return try .encoding(currentQueueInfo(), action: action)

        case "play_history_index":
            let historyIdx = params["index"]?.intValue ?? 0
            let targetIdx = currentTrackIndex - 1 - historyIdx
            if historyIdx >= 0 && demoTracks.indices.contains(targetIdx) {
                currentTrackIndex = targetIdx
                applyCurrentTrack(autoPlay: true)
            }
            return try .encoding(currentQueueInfo(), action: action)

        case "queue_play_next":
            var insertedCount = 0
            let insertBase = min(demoTracks.count, currentTrackIndex + 1)
            if let dict = params["track"]?.dictionaryValue,
               let name = dict["name"]?.stringValue, !name.isEmpty {
                let inserted = TrackInfo(
                    id: dict["id"]?.stringValue ?? UUID().uuidString,
                    name: name,
                    artist: dict["artist"]?.stringValue ?? "",
                    album: dict["album"]?.stringValue ?? "",
                    duration: dict["duration"]?.doubleValue ?? 210,
                    hasArtwork: true,
                    artworkUrl: dict["artwork_url"]?.stringValue ?? "/assets/stations/jazz.png"
                )
                demoTracks.insert(inserted, at: insertBase)
                insertedCount += 1
            }
            if let arr = params["tracks"]?.arrayValue {
                var offset = 0
                for item in arr {
                    guard let dict = item.dictionaryValue,
                          let name = dict["name"]?.stringValue, !name.isEmpty else { continue }
                    let inserted = TrackInfo(
                        id: dict["id"]?.stringValue ?? UUID().uuidString,
                        name: name,
                        artist: dict["artist"]?.stringValue ?? "",
                        album: dict["album"]?.stringValue ?? "",
                        duration: dict["duration"]?.doubleValue ?? 210,
                        hasArtwork: true,
                        artworkUrl: dict["artwork_url"]?.stringValue ?? "/assets/stations/jazz.png"
                    )
                    demoTracks.insert(inserted, at: min(demoTracks.count, insertBase + offset))
                    offset += 1
                    insertedCount += 1
                }
            }
            if insertedCount > 0 {
                queueRevision &+= 1
                eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            }
            return try .encoding(currentQueueInfo(), action: action)

        case "queue_move", "move_queue_track":
            let fromIdx = params["from"]?.intValue ?? params["from_index"]?.intValue ?? -1
            let toIdx = params["to"]?.intValue ?? params["to_index"]?.intValue ?? -1
            let upcomingStart = currentTrackIndex + 1
            let upcomingCount = max(0, demoTracks.count - upcomingStart)
            if fromIdx >= 0, toIdx >= 0, fromIdx < upcomingCount, toIdx < upcomingCount, fromIdx != toIdx {
                let moved = demoTracks.remove(at: upcomingStart + fromIdx)
                demoTracks.insert(moved, at: upcomingStart + toIdx)
                queueRevision &+= 1
                eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            }
            var ack: [String: AnyCodable] = [
                "status": .string("ok"),
                "from": .int(fromIdx),
                "to": .int(toIdx),
                "queue_revision": .int(Int(queueRevision))
            ]
            if let mutId = params["client_mutation_id"]?.intValue {
                ack["client_mutation_id"] = .int(mutId)
            }
            return try .encoding(ack, action: action)

        case "queue_add", "add_to_queue":
            var appendedAny = false
            if let dict = params["track"]?.dictionaryValue,
               let name = dict["name"]?.stringValue, !name.isEmpty {
                let appended = TrackInfo(
                    id: dict["id"]?.stringValue ?? UUID().uuidString,
                    name: name,
                    artist: dict["artist"]?.stringValue ?? "",
                    album: dict["album"]?.stringValue ?? "",
                    duration: dict["duration"]?.doubleValue ?? 210,
                    hasArtwork: true,
                    artworkUrl: dict["artwork_url"]?.stringValue ?? "/assets/stations/jazz.png"
                )
                demoTracks.append(appended)
                appendedAny = true
            }
            if let arr = params["tracks"]?.arrayValue {
                for item in arr {
                    guard let dict = item.dictionaryValue,
                          let name = dict["name"]?.stringValue, !name.isEmpty else { continue }
                    let appended = TrackInfo(
                        id: dict["id"]?.stringValue ?? UUID().uuidString,
                        name: name,
                        artist: dict["artist"]?.stringValue ?? "",
                        album: dict["album"]?.stringValue ?? "",
                        duration: dict["duration"]?.doubleValue ?? 210,
                        hasArtwork: true,
                        artworkUrl: dict["artwork_url"]?.stringValue ?? "/assets/stations/jazz.png"
                    )
                    demoTracks.append(appended)
                    appendedAny = true
                }
            }
            if appendedAny {
                queueRevision &+= 1
                eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            }
            return try .encoding(currentQueueInfo(), action: action)

        case "queue_remove":
            let upcomingIdx = params["index"]?.intValue ?? -1
            let targetIdx = currentTrackIndex + 1 + upcomingIdx
            if upcomingIdx >= 0 && demoTracks.indices.contains(targetIdx) {
                demoTracks.remove(at: targetIdx)
                queueRevision &+= 1
                eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            }
            return try .encoding(currentQueueInfo(), action: action)

        case "queue_clear":
            if currentTrackIndex + 1 < demoTracks.count {
                demoTracks = Array(demoTracks.prefix(currentTrackIndex + 1))
                queueRevision &+= 1
                eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            }
            return try .encoding(currentQueueInfo(), action: action)

        case "save_queue_to_playlist":
            let name = params["name"]?.stringValue ?? "Saved Queue"
            let saved = PlaylistInfo(
                name: name,
                trackCount: demoTracks.count,
                artworkUrl: demoTracks.first?.artworkUrl ?? "/assets/stations/jazz.png",
                id: "pl-saved-\(playlists.count + 1)",
                curatorName: "AMR Queue",
                isLocal: true
            )
            playlists.insert(saved, at: 0)
            eventContinuation.yield(.playlistsLoaded(playlists))
            return try .encoding(PlaylistsResponse(playlists: playlists), action: action)

        case "get_playlists":
            return try .encoding(PlaylistsResponse(playlists: playlists), action: action)

        case "get_playlist_tracks":
            let name = params["name"]?.stringValue ?? playlists.first?.name ?? "Audiophile Reference"
            return try .encoding(PlaylistTracksResponse(playlist: name, id: params["id"]?.stringValue, tracks: demoTracks), action: action)

        case "get_artists":
            return try .encoding(ArtistsResponse(artists: artists), action: action)

        case "get_artist_detail", "artist_detail", "get_library_artist_detail":
            let artistName = params["artist"]?.stringValue ?? params["name"]?.stringValue ?? ""
            let source = (params["source"]?.stringValue ?? (action == "get_library_artist_detail" ? "library" : "catalog")).lowercased()
            let matchedArtist = artists.first { $0.name.caseInsensitiveCompare(artistName) == .orderedSame }
            let matchedAlbums = albums.filter { $0.artist.caseInsensitiveCompare(artistName) == .orderedSame }
            let matchedSongs = demoTracks.filter { $0.artist.caseInsensitiveCompare(artistName) == .orderedSame }
            let artwork = matchedArtist?.artwork ?? matchedAlbums.first?.artwork ?? matchedSongs.first?.artworkUrl
            return try .encoding(
                ArtistDetailResponse(
                    artist: matchedArtist?.name ?? artistName,
                    id: matchedArtist?.id,
                    genre: matchedArtist?.genre ?? "Audiophile Jazz",
                    artwork: artwork,
                    inLibrary: !matchedSongs.isEmpty || !matchedAlbums.isEmpty,
                    isLibraryView: source == "library",
                    trackCount: matchedSongs.count,
                    albumCount: matchedAlbums.count,
                    libraryTrackCount: matchedSongs.count,
                    libraryAlbumCount: matchedAlbums.count,
                    catalogTrackCount: matchedSongs.count,
                    catalogAlbumCount: matchedAlbums.count,
                    albums: matchedAlbums,
                    songs: matchedSongs
                ),
                action: action
            )

        case "get_albums":
            return try .encoding(AlbumsResponse(albums: albums), action: action)

        case "get_album":
            let albumId = params["album_id"]?.stringValue ?? params["id"]?.stringValue
            let albumName = params["name"]?.stringValue ?? params["album"]?.stringValue
            let matched = albums.first(where: { $0.id == albumId })
                ?? albums.first(where: { !$0.name.isEmpty && $0.name.caseInsensitiveCompare(albumName ?? "") == .orderedSame })
                ?? AlbumInfo(
                    id: albumId ?? "demo-album-ad-hoc",
                    name: albumName ?? (status.track?.album ?? "Studio Reference Album"),
                    artist: params["artist"]?.stringValue ?? (status.track?.artist ?? "Kenji Sato Trio"),
                    artwork: status.track?.artworkUrl ?? "/assets/stations/jazz.png",
                    releaseDate: "2026",
                    trackCount: demoTracks.count,
                    tracks: demoTracks
                )
            return try .encoding(AlbumDetailEnvelope(album: matched), action: action)

        case "get_songs":
            return try .encoding(SongsResponse(songs: demoTracks), action: action)

        case "get_library_recent":
            return try .encoding(LibraryRecentResponse(albums: albums, songs: demoTracks), action: action)

        case "get_stations":
            return try .encoding(StationsResponse(stations: stations), action: action)

        case "get_explore":
            let heroCards = [
                ExploreHeroCard(
                    index: 0,
                    title: AMRLocalization.pick(en: "My Station", ru: "Моя станция"),
                    subtitle: AMRLocalization.pick(en: "Apple Music for Studio Mac", ru: "Apple Music для Studio Mac"),
                    tag: AMRLocalization.pick(en: "RADIO STATION", ru: "РАДИОСТАНЦИЯ"),
                    id: "station_personal",
                    type: "station",
                    artwork: "/assets/stations/personal.png"
                ),
                ExploreHeroCard(
                    index: 1,
                    title: AMRLocalization.pick(en: "Discovery Station", ru: "Станция открытий"),
                    subtitle: AMRLocalization.pick(en: "New music selected for your taste", ru: "Новая музыка специально для вас"),
                    tag: AMRLocalization.pick(en: "RADIO STATION", ru: "РАДИОСТАНЦИЯ"),
                    id: "station_discovery",
                    type: "station",
                    artwork: "/assets/stations/discovery.png"
                ),
                ExploreHeroCard(
                    index: 2,
                    title: AMRLocalization.pick(en: "Favorites Mix", ru: "В моём вкусе"),
                    subtitle: AMRLocalization.pick(en: "Updated every Tuesday", ru: "Обновляется каждый вторник"),
                    tag: AMRLocalization.pick(en: "PERSONAL MIX", ru: "МИКС"),
                    id: "favorites_mix",
                    type: "playlist",
                    artwork: "/assets/stations/favorites.png"
                ),
                ExploreHeroCard(
                    index: 3,
                    title: AMRLocalization.pick(en: "Heavy Rotation Mix", ru: "Сейчас на повторе"),
                    subtitle: AMRLocalization.pick(en: "Tracks you can't stop playing", ru: "Треки, которые вы слушаете чаще всего"),
                    tag: AMRLocalization.pick(en: "DAILY MIX", ru: "МИКС"),
                    id: "heavy_rotation_mix",
                    type: "playlist",
                    artwork: "/assets/stations/heavy.png"
                ),
                ExploreHeroCard(
                    index: 4,
                    title: "24-bit Studio Masters",
                    subtitle: "Kenji Sato Trio • Reference Session",
                    tag: AMRLocalization.pick(en: "HI-RES ALBUM", ru: "HI-RES АЛЬБОМ"),
                    id: albums.first?.id ?? "demo-album-1",
                    type: "album",
                    artwork: "/assets/stations/jazz.png"
                )
            ]
            let weeklyMixes: [PlaylistInfo] = [
                PlaylistInfo(name: AMRLocalization.pick(en: "Favorites Mix", ru: "В моём вкусе"), trackCount: 25, artworkUrl: "/assets/stations/favorites.png", id: "favorites_mix", curatorName: "Apple Music", isLocal: false),
                PlaylistInfo(name: AMRLocalization.pick(en: "New Music Mix", ru: "Новинки для вас"), trackCount: 25, artworkUrl: "/assets/stations/new_music.png", id: "new_music_mix", curatorName: "Apple Music", isLocal: false),
                PlaylistInfo(name: AMRLocalization.pick(en: "Chill Mix", ru: "Чилл-микс"), trackCount: 25, artworkUrl: "/assets/stations/chill.png", id: "chill_mix", curatorName: "Apple Music", isLocal: false),
                PlaylistInfo(name: AMRLocalization.pick(en: "Get Up! Mix", ru: "Драйв-микс"), trackCount: 25, artworkUrl: "/assets/stations/get_up.png", id: "get_up_mix", curatorName: "Apple Music", isLocal: false),
                PlaylistInfo(name: AMRLocalization.pick(en: "Friends Mix", ru: "Микс для друзей"), trackCount: 25, artworkUrl: "/assets/stations/friends.png", id: "friends_mix", curatorName: "Apple Music", isLocal: false)
            ]
            let recGroups = [
                PersonalRecommendationGroup(
                    id: "rec-masters",
                    title: AMRLocalization.pick(en: "Spatial & Hi-Res Picks", ru: "Эталонные Hi-Res записи"),
                    contents: albums.map {
                        RecommendationResource(id: $0.id, type: "albums", name: $0.name, subtitle: $0.artist, artworkUrl: $0.artwork)
                    }
                )
            ]
            return try .encoding(
                ExploreFeedResponse(
                    heroCards: heroCards,
                    stations: stations,
                    hotTracks: demoTracks,
                    topSongs: demoTracks,
                    topAlbums: albums,
                    newReleases: albums,
                    recentlyPlayed: demoTracks,
                    heavyRotation: [],
                    recommendedSimilar: [],
                    genres: ExploreGenre.defaultGenres,
                    personalMixes: weeklyMixes,
                    personalRecommendations: recGroups
                ),
                action: action
            )

        case "get_personal_mixes", "get_personal_recommendations":
            return try .encoding(PersonalMixesResponse(mixes: playlists, stations: stations), action: action)

        case "get_catalog_charts", "catalog_charts", "charts":
            struct DemoChartsPayload: Encodable {
                let songs: [TrackInfo]
            }
            return try .encoding(DemoChartsPayload(songs: demoTracks), action: action)

        case "append_search_results", "append_queue":
            eventContinuation.yield(.queueUpdated(currentQueueInfo()))
            return try .encoding(["status": "ok"], action: action)

        case "get_tv_library_config":
            return try .encoding(tvConfig, action: action)

        case "set_tv_library_config":
            if let v = params["show_my_station"]?.boolValue { tvConfig.showMyStation = v }
            if let v = params["show_discovery_station"]?.boolValue { tvConfig.showDiscoveryStation = v }
            if let v = params["show_favorites_mix"]?.boolValue { tvConfig.showFavoritesMix = v }
            if let v = params["show_heavy_rotation"]?.boolValue { tvConfig.showHeavyRotation = v }
            if let m = params["playlists_mode"]?.stringValue { tvConfig.playlistsMode = m }
            if let arr = params["selected_playlist_names"]?.arrayValue {
                tvConfig.selectedPlaylistNames = arr.compactMap(\.stringValue)
            }
            if let m = params["albums_mode"]?.stringValue { tvConfig.albumsMode = m }
            if let arr = params["selected_albums"]?.arrayValue {
                tvConfig.selectedAlbums = arr.compactMap { item -> TVLibraryAlbumSelection? in
                    guard let dict = item.dictionaryValue,
                          let name = dict["name"]?.stringValue, !name.isEmpty else { return nil }
                    return TVLibraryAlbumSelection(
                        key: dict["key"]?.stringValue,
                        id: dict["id"]?.stringValue ?? "",
                        name: name,
                        artist: dict["artist"]?.stringValue ?? ""
                    )
                }
            }
            eventContinuation.yield(.tvLibraryConfigUpdated(tvConfig))
            return try .encoding(tvConfig, action: action)

        case "deselect_dlna_renderer":
            if let local = audioDevices.devices.first(where: { !$0.isDLNA }) {
                applyDemoSelectedDevice(local)
            }
            return try .encoding(["status": "ok"], action: action)

        case "set_ducking", "ducking", "duck", "unduck":
            let enabled = params["enabled"]?.boolValue ?? (action != "unduck")
            if enabled {
                if !status.isDucked {
                    preDuckVolume = status.isExternalAmpActive ? (status.ampVolume ?? status.volume) : status.volume
                }
                let baseVol = preDuckVolume ?? status.volume
                let duckedVol = max(8, baseVol / 4)
                if status.isExternalAmpActive {
                    status.ampVolume = duckedVol
                } else {
                    status.volume = duckedVol
                }
            } else {
                let restoredVol = preDuckVolume ?? 42
                preDuckVolume = nil
                if status.isExternalAmpActive {
                    status.ampVolume = restoredVol
                } else {
                    status.volume = restoredVol
                }
            }
            status.isDucked = enabled
            eventContinuation.yield(.statusUpdated(status))
            struct DemoDuckAck: Encodable {
                let status: String
                let is_ducked: Bool
                let volume: Int
            }
            return try .encoding(DemoDuckAck(status: "ok", is_ducked: enabled, volume: status.effectiveVolume), action: action)

        case "trigger_cloud_sync":
            let synced = CloudSyncStatus(
                enabled: true,
                status: "ok",
                lastSyncAt: Date().timeIntervalSince1970,
                message: "iCloud Drive synchronized"
            )
            eventContinuation.yield(.cloudSyncUpdated(synced))
            return try .encoding(synced, action: action)

        case "update_wled_palette", "wled_palette":
            return try .encoding(["status": "ok"], action: action)

        case "get_dlna_discovery_status":
            return try .encoding(
                DLNADiscoveryStatus(enabled: dlnaDiscoveryEnabled, discoveredCount: dlnaDiscoveryEnabled ? 1 : 0),
                action: action
            )

        case "set_dlna_discovery":
            if let en = params["enabled"]?.boolValue {
                dlnaDiscoveryEnabled = en
            } else {
                dlnaDiscoveryEnabled.toggle()
            }
            return try .encoding(
                DLNADiscoveryStatus(enabled: dlnaDiscoveryEnabled, discoveredCount: dlnaDiscoveryEnabled ? 1 : 0),
                action: action
            )

        case "get_local_dmr_status":
            return try .encoding(LocalDMRStatus(enabled: localDMREnabled), action: action)

        case "set_local_dmr":
            if let en = params["enabled"]?.boolValue {
                localDMREnabled = en
            } else {
                localDMREnabled.toggle()
            }
            return try .encoding(LocalDMRStatus(enabled: localDMREnabled), action: action)

        case "get_share_access_qr", "generate_share_access_qr":
            return try .encoding(
                ShareAccessQRPayload(
                    shareURL: "http://192.168.1.42:8080/?invite=demo-guest-invite",
                    baseURL: "http://192.168.1.42:8080",
                    inviteToken: "demo-guest-invite",
                    lanIP: "192.168.1.42",
                    port: 8080
                ),
                action: action
            )

        case "get_motion_artwork":
            return try .encoding(MotionArtworkResponse(motionURL: ""), action: action)

        case "get_audio_devices":
            return try .encoding(audioDevices, action: action)

        case "set_audio_device":
            let targetUID = params["uid"]?.stringValue
            let targetID = params["id"]?.intValue
            if let chosen = audioDevices.devices.first(where: {
                $0.uid == targetUID || String($0.id) == targetUID || ($0.id == targetID && targetID != nil)
            }) {
                applyDemoSelectedDevice(chosen)
            }
            return try .encoding(audioDevices, action: action)

        case "get_dsp_settings":
            return try .encoding(dspState, action: action)

        case "select_dsp_preset":
            let presetKey = params["preset_id"]?.stringValue ?? params["id"]?.stringValue ?? params["name"]?.stringValue ?? "builtin_passthrough"
            if let matched = dspState.presets.first(where: {
                $0.id == presetKey
                    || $0.name == presetKey
                    || (presetKey == "Bit-Perfect Passthrough" && $0.id == "builtin_passthrough")
            }) {
                dspState.activePresetId = matched.id
                dspState.configuredPresetId = matched.id
                dspState.activePresetName = matched.name
                dspState.activePresetSubtitle = matched.subtitle
                dspState.mode = matched.mode
                dspState.configuredMode = matched.mode
                dspState.isRunning = (matched.mode != "passthrough")
                dspState.dsdRate = matched.dsdRate
                if matched.mode == "passthrough" {
                    dspState.outputSampleRate = 0
                    dspState.dopCarrierRate = 0
                } else if matched.mode == "sdm_dop" {
                    let carrier = matched.dsdRate >= 256 ? 705600 : (matched.dsdRate >= 128 ? 352800 : 176400)
                    dspState.outputSampleRate = carrier
                    dspState.dopCarrierRate = carrier
                } else {
                    let rate = matched.name.contains("768") ? 768000
                        : (matched.name.contains("705.6") ? 705600
                        : (matched.name.contains("384") ? 384000
                        : (matched.name.contains("352.8") ? 352800 : 192000)))
                    dspState.outputSampleRate = rate
                    dspState.dopCarrierRate = 0
                }
                status.dspMode = matched.mode
                status.dspConfiguredMode = matched.mode
                status.dspBadge = matched.mode == "passthrough" ? nil : matched.name
                status.dspOutputSampleRate = dspState.outputSampleRate > 0 ? dspState.outputSampleRate : nil
                recomputeBitPerfectState()
            }
            eventContinuation.yield(.dspPresetChanged(dspState))
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(dspState, action: action)

        case "get_room_acoustic_settings":
            return try .encoding(roomState, action: action)

        case "set_room_correction_enabled":
            roomState.enabled = params["enabled"]?.boolValue ?? !roomState.enabled
            status.roomCorrectionActive = roomState.enabled
            recomputeBitPerfectState()
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(roomState, action: action)

        case "select_room_profile":
            if let pid = params["profile_id"]?.stringValue ?? params["id"]?.stringValue,
               let prof = roomState.profiles.first(where: { $0.id == pid }) {
                roomState.activeProfileId = prof.id
                roomState.activeProfile = prof
                status.roomProfileName = prof.name
            }
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            return try .encoding(roomState, action: action)

        case "start_room_test_signal":
            roomState.isTestSignalPlaying = true
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            return try .encoding(roomState, action: action)

        case "stop_room_test_signal":
            roomState.isTestSignalPlaying = false
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            return try .encoding(roomState, action: action)

        case "submit_room_measurement":
            roomState.isTestSignalPlaying = false
            let profName = params["name"]?.stringValue ?? "Listening Room (Demo)"
            let rawBands = (params["bands_db"]?.arrayValue ?? []).compactMap(\.doubleValue)
            let measured = rawBands.count == 31 ? rawBands : Array(repeating: 0.0, count: 31)
            let target = RoomAcousticDSPAnalyzer.defaultHarmanTargetCurveDB()
            let corrected = zip(measured, target).map { ($0 * 0.25) + ($1 * 0.75) }
            let newProfile = RoomAcousticProfile(
                id: "demo-room-\(UUID().uuidString.prefix(6))",
                name: profName,
                measuredOnDevice: params["device_name"]?.stringValue ?? "iPhone Mic",
                bandsHz: RoomAcousticState.iso31BandsHz,
                measuredResponseDB: measured,
                targetCurveDB: target,
                correctedResponseDB: corrected,
                maxPeakDeviationDB: 6.2,
                eqBands: [
                    RoomEQBand(frequencyHz: 63, gainDB: -4.8, q: 3.2),
                    RoomEQBand(frequencyHz: 160, gainDB: 2.1, q: 1.4),
                    RoomEQBand(frequencyHz: 3150, gainDB: -1.6, q: 2.0)
                ],
                preampGainDB: -2.6
            )
            roomState.profiles.insert(newProfile, at: 0)
            roomState.activeProfileId = newProfile.id
            roomState.activeProfile = newProfile
            roomState.enabled = true
            status.roomCorrectionActive = true
            status.roomProfileName = newProfile.name
            recomputeBitPerfectState()
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(roomState, action: action)

        case "rename_room_profile":
            let pid = params["profile_id"]?.stringValue ?? params["id"]?.stringValue ?? ""
            let newName = params["name"]?.stringValue ?? ""
            if let idx = roomState.profiles.firstIndex(where: { $0.id == pid }), !newName.isEmpty {
                roomState.profiles[idx].name = newName
                if roomState.activeProfileId == pid {
                    roomState.activeProfile = roomState.profiles[idx]
                    status.roomProfileName = newName
                }
            }
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            return try .encoding(roomState, action: action)

        case "delete_room_profile":
            let pid = params["profile_id"]?.stringValue ?? params["id"]?.stringValue ?? ""
            roomState.profiles.removeAll { $0.id == pid }
            if roomState.activeProfileId == pid {
                roomState.activeProfile = roomState.profiles.first
                roomState.activeProfileId = roomState.profiles.first?.id
                if roomState.profiles.isEmpty { roomState.enabled = false }
            }
            eventContinuation.yield(.roomAcousticUpdated(roomState))
            return try .encoding(roomState, action: action)

        case "get_late_night_drc_settings":
            return try .encoding(lateNightState, action: action)

        case "set_late_night_drc":
            if let modeStr = params["mode"]?.stringValue {
                lateNightState.mode = modeStr
                lateNightState.enabled = (modeStr != "off")
            } else if let en = params["enabled"]?.boolValue {
                lateNightState.enabled = en
                lateNightState.mode = en ? "gentle" : "off"
            }
            status.lateNightDrcEnabled = lateNightState.enabled
            status.lateNightDrcMode = lateNightState.mode
            recomputeBitPerfectState()
            eventContinuation.yield(.lateNightDRCUpdated(lateNightState))
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(lateNightState, action: action)

        case "get_mastering_restoration_settings":
            return try .encoding(masteringState, action: action)

        case "set_mastering_restoration":
            if let declip = params["declip_mode"]?.stringValue {
                masteringState.declipMode = declip
                masteringState.declipEnabled = (declip != "off")
            }
            if let deesser = params["deesser_mode"]?.stringValue {
                masteringState.deesserMode = deesser
                masteringState.deesserEnabled = (deesser != "off")
            }
            if let en = params["enabled"]?.boolValue, params["declip_mode"] == nil && params["deesser_mode"] == nil {
                masteringState.declipMode = en ? "auto" : "off"
                masteringState.declipEnabled = en
            }
            masteringState.enabled = masteringState.declipEnabled || masteringState.deesserEnabled
            status.masteringDeclipMode = masteringState.declipMode
            status.masteringDeesserMode = masteringState.deesserMode
            recomputeBitPerfectState()
            eventContinuation.yield(.masteringRestorationUpdated(masteringState))
            eventContinuation.yield(.statusUpdated(status))
            return try .encoding(masteringState, action: action)

        case "get_wled_settings":
            return try .encoding(wledSettings, action: action)

        case "set_wled_settings":
            if let en = params["enabled"]?.boolValue { wledSettings.enabled = en }
            if let ip = params["ip"]?.stringValue { wledSettings.ip = ip }
            if let ledCount = params["led_count"]?.intValue { wledSettings.ledCount = min(max(ledCount, 1), 480) }
            if let mode = params["mode"]?.stringValue { wledSettings.mode = WLEDMode.normalize(mode) }
            if let br = params["brightness"]?.doubleValue {
                if br <= 1.0 {
                    wledSettings.brightness = min(255, max(0, Int((br * 255.0).rounded())))
                } else {
                    wledSettings.brightness = min(255, max(0, Int(br.rounded())))
                }
            }
            if let defTv = params["default_tv_mode"]?.boolValue { wledSettings.defaultTVMode = defTv }
            if let idle = params["idle_auto_off_seconds"]?.intValue { wledSettings.idleAutoOffSeconds = idle }
            eventContinuation.yield(.wledUpdated(wledSettings))
            return try .encoding(wledSettings, action: action)

        case "get_ai_curator_settings", "refresh_ai_prompts":
            if action == "refresh_ai_prompts" {
                aiSettings.suggestions.shuffle()
            }
            return try .encoding(aiSettings, action: action)

        case "get_spectral_analysis":
            if let spec = status.spectralAnalysis {
                return try .encoding(spec, action: action)
            }
            return AMRRPCEnvelope(action: action)

        case "get_spectral_rta":
            let bands = nextDemoRTABands()
            return try .encoding(bands, action: action)

        case "get_account_status":
            let acc = currentDemoAccountHealth()
            return try .encoding(acc, action: action)

        case "get_user_token_status":
            return try .encoding(currentDemoUserTokenStatus(), action: action)

        case "get_developer_token":
            return try .encoding(["token": "demo-developer-jwt"], action: action)

        case "prepare_apple_auth_redirect":
            return try .encoding(["invite_token": "demo-invite-token"], action: action)

        case "set_user_token", "user_token":
            let token = (params["user_token"]?.stringValue ?? params["token"]?.stringValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            demoUserTokenAuthorized = !token.isEmpty
            let tokenStatus = currentDemoUserTokenStatus()
            let accStatus = currentDemoAccountHealth()
            eventContinuation.yield(.userTokenStatusUpdated(tokenStatus))
            eventContinuation.yield(.accountStatusUpdated(accStatus))
            return try .encoding(tokenStatus, action: action)

        case "get_cloud_sync_status":
            return try .encoding(
                CloudSyncStatus(
                    enabled: true,
                    status: "synced",
                    message: AMRLocalization.pick(en: "Demo library ready", ru: "Демо-медиатека готова")
                ),
                action: action
            )

        case "get_info":
            return try .encoding(
                ServerInfoResponse(
                    port: 8080,
                    primaryUrl: "http://127.0.0.1:8080",
                    ips: ["127.0.0.1"],
                    version: "3.1.0-demo",
                    updateAvailable: false,
                    latestVersion: "3.1.0-demo",
                    aiCuratorEnabled: true,
                    isAppleSilicon: true,
                    platform: "macOS"
                ),
                action: action
            )

        case "get_software_update_status", "software_update_status":
            return try .encoding(softwareUpdateStatus, action: action)

        case "check_for_updates", "check_software_update":
            softwareUpdateStatus.phase = .upToDate
            softwareUpdateStatus.updateAvailable = false
            softwareUpdateStatus.isBusy = false
            softwareUpdateStatus.lastCheckedAt = Date().timeIntervalSince1970
            eventContinuation.yield(.softwareUpdateStatusUpdated(softwareUpdateStatus))
            return try .encoding(softwareUpdateStatus, action: action)

        case "install_software_update", "start_software_update":
            return try .encoding(softwareUpdateStatus, action: action)

        case "get_digital_booklet":
            let reqAlbum = params["album"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let reqAlbumId = (params["album_id"]?.stringValue ?? params["id"]?.stringValue)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let targetAlbum = (reqAlbum?.isEmpty == false ? reqAlbum : nil) ?? status.track?.album
            let hasDemoBooklet = (reqAlbumId == "demo-album-1")
                || (targetAlbum == "Blue Note Tokyo Sessions")

            guard hasDemoBooklet else {
                let emptyBooklet = BookletInfo(
                    albumId: reqAlbumId,
                    albumName: targetAlbum,
                    artistName: params["artist"]?.stringValue ?? status.track?.artist,
                    hasBooklet: false,
                    pageCount: 0
                )
                return try .encoding(emptyBooklet, action: action)
            }

            let booklet = BookletInfo(
                albumId: reqAlbumId ?? "demo-album-1",
                albumName: targetAlbum ?? "Blue Note Tokyo Sessions",
                artistName: params["artist"]?.stringValue ?? status.track?.artist ?? "Kenji Sato Trio",
                hasBooklet: true,
                source: AMRLocalization.pick(en: "Demo Liner Notes", ru: "Демо-буклет сессии"),
                pageCount: 1,
                pages: [
                    BookletPageInfo(
                        pageNumber: 1,
                        title: AMRLocalization.pick(en: "Session Recording Notes", ru: "Заметки со студийной сессии"),
                        caption: AMRLocalization.pick(
                            en: "Recorded direct to 24-bit/192kHz PCM at Blue Note Studio Tokyo.",
                            ru: "Прямая двухканальная запись в 24-бит / 192 кГц PCM в студии Blue Note Tokyo."
                        )
                    )
                ],
                editorial: BookletEditorialContent(
                    headline: AMRLocalization.pick(en: "Pure Acoustic Trio Session", ru: "Живая акустическая сессия трио"),
                    summary: AMRLocalization.pick(
                        en: "Captured with a single stereo ribbon pair and zero dynamic compression during mastering.",
                        ru: "Записано на стереопару ленточных микрофонов без динамической компрессии на мастеринге."
                    ),
                    recordLabel: "AMR Reference Masters",
                    releaseDate: "2026-09-14",
                    genres: [
                        AMRLocalization.pick(en: "Acoustic Jazz", ru: "Акустический джаз"),
                        AMRLocalization.pick(en: "Audiophile Reference", ru: "Аудиофильский эталон")
                    ]
                ),
                trackCredits: demoTracks.enumerated().map { idx, t in
                    BookletTrackCreditInfo(
                        trackNumber: idx + 1,
                        title: t.name,
                        composers: [t.artist],
                        producers: ["AMR Reference Labs"],
                        performers: [t.artist]
                    )
                }
            )
            return try .encoding(booklet, action: action)

        case "search":
            let q = (params["query"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let scope = (params["scope"]?.stringValue ?? "all").lowercased()
            let offset = max(0, params["offset"]?.intValue ?? 0)
            let limit = max(1, params["limit"]?.intValue ?? 25)

            let filteredSongs = q.isEmpty ? demoTracks : demoTracks.filter {
                $0.name.lowercased().contains(q)
                    || $0.artist.lowercased().contains(q)
                    || $0.album.lowercased().contains(q)
            }
            let filteredAlbums = q.isEmpty ? albums : albums.filter {
                $0.name.lowercased().contains(q) || $0.artist.lowercased().contains(q)
            }
            let filteredArtists = q.isEmpty ? artists : artists.filter {
                $0.name.lowercased().contains(q) || ($0.genre?.lowercased().contains(q) ?? false)
            }
            let filteredPlaylists = q.isEmpty ? playlists : playlists.filter {
                $0.name.lowercased().contains(q) || ($0.curatorName?.lowercased().contains(q) ?? false)
            }

            let scopedSongs: [TrackInfo] = (scope == "all" || scope == "songs") ? filteredSongs : []
            let pagedSongs: [TrackInfo] = offset < scopedSongs.count
                ? Array(scopedSongs[offset..<min(offset + limit, scopedSongs.count)])
                : []

            let resp = SearchResponse(
                songs: pagedSongs,
                albums: (scope == "all" || scope == "albums") ? filteredAlbums : [],
                artists: (scope == "all" || scope == "artists") ? filteredArtists : [],
                playlists: (scope == "all" || scope == "playlists") ? filteredPlaylists : [],
                requestId: params["request_id"]?.intValue,
                offset: offset,
                limit: limit,
                hasMore: (offset + pagedSongs.count) < scopedSongs.count
            )
            return try .encoding(resp, action: action)

        case "play_search_results":
            let shuffle = params["shuffle"]?.boolValue ?? false
            status.isRadio = false
            status.shuffle = shuffle
            if let qName = params["queue_name"]?.stringValue, !qName.isEmpty {
                status.playlist = qName
            }
            let tracksArr = params["tracks"]?.arrayValue ?? []
            let requestedIdx = max(0, params["start_index"]?.intValue ?? params["startIndex"]?.intValue ?? 0)
            let targetTrackDict = tracksArr.indices.contains(requestedIdx)
                ? tracksArr[requestedIdx].dictionaryValue
                : tracksArr.first?.dictionaryValue
            let requestedId = targetTrackDict?["id"]?.stringValue
            if shuffle {
                currentTrackIndex = demoTracks.isEmpty ? 0 : Int.random(in: 0..<demoTracks.count)
            } else if let requestedId,
                      let found = demoTracks.firstIndex(where: { $0.id == requestedId }) {
                currentTrackIndex = found
            } else if requestedIdx < demoTracks.count {
                currentTrackIndex = requestedIdx
            }
            applyCurrentTrack(autoPlay: true)
            return try .encoding(status, action: action)

        case "add_playlist_to_library":
            let isAlbum = params["is_album"]?.boolValue ?? false
            let name = (params["name"]?.stringValue ?? (isAlbum ? "Saved Album" : "AI Selection")).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTracks = params["tracks"]?.arrayValue ?? []
            if isAlbum {
                let artist = params["artist"]?.stringValue ?? "Studio Artist"
                let albumId = params["album_id"]?.stringValue ?? params["id"]?.stringValue ?? "demo-album-\(albums.count + 1)"
                let art = params["artwork"]?.stringValue ?? rawTracks.first?.dictionaryValue?["artwork_url"]?.stringValue ?? "/assets/stations/jazz.png"
                if !name.isEmpty && !albums.contains(where: { $0.id == albumId || $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    let newAlbum = AlbumInfo(
                        id: albumId,
                        name: name,
                        artist: artist,
                        artwork: art,
                        trackCount: max(1, rawTracks.count)
                    )
                    albums.insert(newAlbum, at: 0)
                    eventContinuation.yield(.albumsLoaded(albums))
                }
            } else if !name.isEmpty && !playlists.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                let firstArt = params["artwork"]?.stringValue ?? rawTracks.first?.dictionaryValue?["artwork_url"]?.stringValue ?? "/assets/stations/personal.png"
                let newPlaylist = PlaylistInfo(
                    name: name,
                    trackCount: max(1, rawTracks.count),
                    artworkUrl: firstArt,
                    id: params["id"]?.stringValue ?? "pl-custom-\(playlists.count + 1)",
                    curatorName: "AMR Library",
                    isLocal: true,
                    inLibrary: true
                )
                playlists.insert(newPlaylist, at: 0)
                eventContinuation.yield(.playlistsLoaded(playlists))
            }
            eventContinuation.yield(.libraryUpdated)
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{\"status\":\"ok\"}".utf8))

        case "toggle_ai_pin_prompt":
            let prompt = (params["prompt"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let label = params["label"]?.stringValue ?? prompt
            if !prompt.isEmpty {
                let key = prompt.lowercased()
                if let idx = aiSettings.pinned.firstIndex(where: { $0.prompt.lowercased() == key }) {
                    aiSettings.pinned.remove(at: idx)
                } else {
                    aiSettings.pinned.insert(
                        AIPromptItem(
                            label: label,
                            prompt: prompt,
                            labelRU: params["label_ru"]?.stringValue,
                            promptRU: params["prompt_ru"]?.stringValue,
                            labelEN: params["label_en"]?.stringValue,
                            promptEN: params["prompt_en"]?.stringValue,
                            isPinned: true
                        ),
                        at: 0
                    )
                }
                for i in aiSettings.suggestions.indices {
                    aiSettings.suggestions[i].isPinned = aiSettings.pinned.contains {
                        $0.prompt.lowercased() == aiSettings.suggestions[i].prompt.lowercased()
                    }
                }
            }
            return try .encoding(aiSettings, action: action)

        case "ai_curate", "ai_curate_from_track":
            let prompt = params["prompt"]?.stringValue
                ?? params["name"]?.stringValue
                ?? AMRLocalization.pick(en: "Audiophile Night Session", ru: "Ночная аудиофильская сессия")
            let autoPlay = params["auto_play"]?.boolValue ?? false
            if autoPlay {
                demoTracks.shuffle()
                currentTrackIndex = 0
                status.playlist = "✨ \(prompt)"
                applyCurrentTrack(autoPlay: true)
            }
            let res = AICurateResult(
                status: "ok",
                prompt: prompt,
                title: AMRLocalization.pick(en: "Neural Mix: \(prompt)", ru: "ИИ-подборка: \(prompt)"),
                subtitle: AMRLocalization.pick(
                    en: "Apple Neural Engine • DR14 Reference Wave",
                    ru: "Apple Neural Engine • Эталонный поток DR14"
                ),
                tags: [
                    AMRLocalization.pick(en: "24-bit Hi-Res", ru: "24-бит Hi-Res"),
                    "DR14",
                    "Bit-Perfect"
                ],
                engine: AMRLocalization.pick(en: "Neural Engine (Demo)", ru: "Neural Engine (Демо)"),
                seedQueries: ["Kenji Sato Trio", "Solenne Ensemble"],
                confidence: 0.96,
                songs: demoTracks,
                albums: albums,
                requestId: params["request_id"]?.intValue,
                autoPlay: autoPlay
            )
            return try .encoding(res, action: action)

        case "build_sonic_bridge":
            let fromQ = params["from_query"]?.stringValue ?? AMRLocalization.pick(en: "Acoustic Jazz", ru: "Акустический джаз")
            let toQ = params["to_query"]?.stringValue ?? AMRLocalization.pick(en: "Analog Electronica", ru: "Аналоговая электроника")
            let autoPlay = params["auto_play"]?.boolValue ?? false
            if autoPlay {
                currentTrackIndex = 0
                status.playlist = "🌉 \(fromQ) → \(toQ)"
                applyCurrentTrack(autoPlay: true)
            }
            let res = SonicBridgeResult(
                status: "ok",
                mode: "acoustic_gradient",
                fromQuery: fromQ,
                toQuery: toQ,
                fromLabel: fromQ,
                toLabel: toQ,
                title: AMRLocalization.pick(
                    en: "Sonic Bridge: \(fromQ) → \(toQ)",
                    ru: "Sonic Bridge: \(fromQ) → \(toQ)"
                ),
                subtitle: AMRLocalization.pick(
                    en: "6-step harmonic vector morph across tempo and timbre",
                    ru: "6-шаговый гармонический переход по темпу и тембру"
                ),
                tags: [
                    AMRLocalization.pick(en: "Smooth Transition", ru: "Плавный переход"),
                    "DR13"
                ],
                engine: AMRLocalization.pick(en: "Acoustic Vector Graph (Demo)", ru: "Акустический граф (Демо)"),
                stepCount: demoTracks.count,
                cosineDistance: 0.24,
                songs: demoTracks,
                albums: albums,
                requestId: params["request_id"]?.intValue,
                autoPlay: autoPlay
            )
            return try .encoding(res, action: action)

        case "play_playlist", "play_album", "play_station", "play_song", "play_cloud", "play_hero_card":
            if action == "play_station" || (action == "play_hero_card" && params["type"]?.stringValue == "station") {
                let stName = params["name"]?.stringValue ?? "Radio Station"
                status.isRadio = true
                status.playlist = stName
            } else {
                status.isRadio = false
                if let pName = params["playlist"]?.stringValue ?? params["name"]?.stringValue ?? params["album"]?.stringValue {
                    status.playlist = pName
                }
                if let shuffle = params["shuffle"]?.boolValue {
                    status.shuffle = shuffle
                }
            }
            if let trackId = params["track_id"]?.stringValue,
               let idx = demoTracks.firstIndex(where: { $0.id == trackId || "\($0.numericId ?? -1)" == trackId }) {
                currentTrackIndex = idx
            } else if action == "play_album",
                      let albumId = params["album_id"]?.stringValue ?? params["id"]?.stringValue {
                let albumMatches = demoTracks.enumerated().filter { $0.element.catalogId == albumId }.map(\.offset)
                let trackOffset = max(0, (params["track_index"]?.intValue ?? 1) - 1)
                if !albumMatches.isEmpty {
                    currentTrackIndex = albumMatches[min(trackOffset, albumMatches.count - 1)]
                }
            } else if let trackIndex = params["track_index"]?.intValue, trackIndex > 0 {
                currentTrackIndex = min(trackIndex - 1, max(0, demoTracks.count - 1))
            } else if let albumId = params["album_id"]?.stringValue,
                      let idx = demoTracks.firstIndex(where: { $0.catalogId == albumId }) {
                currentTrackIndex = idx
            }
            applyCurrentTrack(autoPlay: true)
            return try .encoding(status, action: action)

        default:
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
        }
    }

    public func fetchHTTPData(pathAndQuery: String) async throws -> Data {
        throw AMRTransportError.invalidURL
    }

    public func postHTTPData(
        pathAndQuery: String,
        contentType: String,
        additionalHeaders: [String: String],
        body: Data
    ) async throws -> Data {
        if pathAndQuery.contains("/api/room-measurement/analyze") {
            let env = try await request(
                action: "submit_room_measurement",
                params: [
                    "name": .string("Uploaded Sweep (Demo)"),
                    "bands_db": .array(Array(repeating: .double(0.0), count: 31))
                ],
                timeout: .seconds(5)
            )
            return env.dataJSON
        }
        throw AMRTransportError.invalidURL
    }

    // MARK: - Internal Helpers & Loops

    private func applyDemoSelectedDevice(_ chosen: AudioOutputDevice) {
        audioDevices.devices = audioDevices.devices.map { item in
            var copy = item
            copy.isDefault = (item.uid == chosen.uid)
            return copy
        }
        var active = chosen
        active.isDefault = true
        audioDevices.currentDevice = active
        status.audioDeviceName = active.name
        status.isDlnaActive = active.isDLNA
        status.isUpnpNativeDsd = active.isTrueNativeDSD
        status.upnpDsdContainer = active.preferredDSDContainer

        dspState.outputDeviceName = active.name
        dspState.isDlnaActive = active.isDLNA
        dspState.isSdmLink = active.isSDMLink
        dspState.sdmLinkTransport = active.sdmLinkTransport ?? (active.isSDMLink ? "udp-iso" : "")
        dspState.sdmLinkWireFormat = active.isSDMLink ? (active.preferredDSDContainer ?? "dsd_u32_be") : ""
        dspState.sdmLinkPort = active.sdmLinkPort ?? 0
        dspState.sdmLinkBufferPermille = active.isSDMLink ? 520 : 0
        dspState.isUpnpNativeDsd = active.isTrueNativeDSD
        dspState.upnpDsdContainer = active.preferredDSDContainer ?? "dff"
        dspState.upnpDsdMime = active.preferredDSDMimeType ?? "audio/x-dff"
        dspState.usbDacAvailable = !active.isDLNA && active.isUSB
        dspState.supportsNosPcm = active.supportsNOS
        dspState.supportsDsdDop = active.supportsDSDDoP
        dspState.maxDsdRate = active.maxDSDRate ?? 0
        dspState.activeOutputTransport = active.isNetworkDSPCapable
            ? "upnp_native_dsd"
            : (active.isDLNA ? (active.transportProtocol ?? "dlna") : "usb")

        let exceedsMaxDsd = dspState.mode == "sdm_dop"
            && dspState.dsdRate > 0
            && dspState.effectiveMaxDSDRate > 0
            && dspState.dsdRate > dspState.effectiveMaxDSDRate
        if (dspState.isBlockedNetworkDevice || exceedsMaxDsd) && dspState.mode != "passthrough" {
            dspState.mode = "passthrough"
            dspState.configuredMode = "passthrough"
            dspState.activePresetId = "builtin_passthrough"
            dspState.configuredPresetId = "builtin_passthrough"
            dspState.isRunning = false
            dspState.outputSampleRate = 0
            dspState.dopCarrierRate = 0
            status.dspMode = "passthrough"
            status.dspConfiguredMode = "passthrough"
            status.dspBadge = nil
            status.dspOutputSampleRate = nil
        }

        recomputeBitPerfectState()
        eventContinuation.yield(.audioDevicesUpdated(audioDevices))
        eventContinuation.yield(.dspSettingsUpdated(dspState))
        eventContinuation.yield(.statusUpdated(status))
    }

    private func recomputeBitPerfectState() {
        let anyProcessing = (dspState.mode != "passthrough")
            || roomState.enabled
            || lateNightState.enabled
            || masteringState.enabled
            || !status.isVolumeLockedTo100
        status.isBitPerfect = !anyProcessing
    }

    private func startTickers() {
        playbackTickerTask?.cancel()
        playbackTickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                await self.advancePlaybackSecond()
            }
        }
        rtaTickerTask?.cancel()
        rtaTickerTask = nil
    }

    private func advancePlaybackSecond() {
        guard status.isPlaying else { return }
        status.position += 1.0
        if status.position >= status.duration {
            if status.stopAfterCurrent == true {
                status.stopAfterCurrent = false
                status.playerState = "paused"
                status.position = 0
                eventContinuation.yield(.statusUpdated(status))
            } else if status.repeatMode == "one" {
                status.position = 0
                eventContinuation.yield(.statusUpdated(status))
            } else {
                advanceTrack(delta: 1)
            }
        }
    }

    private func nextDemoRTABands() -> [Double] {
        guard status.isPlaying else {
            return Array(repeating: 0.05, count: 32)
        }
        rtaTickCount += 1
        let phase = Double(rtaTickCount) * 0.28
        return (0..<32).map { idx -> Double in
            let freqWeight = max(0.18, 1.0 - Double(idx) * 0.022)
            let wave = (sin(phase + Double(idx) * 0.42) + 1.0) * 0.5
            let ripple = (cos(phase * 1.7 + Double(idx) * 0.85) + 1.0) * 0.5
            return min(1.0, max(0.05, (wave * 0.6 + ripple * 0.4) * freqWeight))
        }
    }

    private func advanceTrack(delta: Int) {
        guard !demoTracks.isEmpty else { return }
        let count = demoTracks.count
        currentTrackIndex = (currentTrackIndex + delta + count) % count
        applyCurrentTrack(autoPlay: true)
    }

    private func applyCurrentTrack(autoPlay: Bool) {
        let track = demoTracks[currentTrackIndex]
        status.track = track
        status.position = 0
        status.duration = track.duration
        let rate = track.sampleRate ?? 192000
        let bits = track.bitDepth ?? 24
        status.sourceSampleRate = rate
        status.sourceBitDepth = bits
        status.audioDeviceSampleRate = Double(rate)
        status.audioDeviceBitDepth = bits
        status.audioQuality = "Hi-Res Lossless (ALAC \(bits)-bit/\(rate / 1000)kHz)"
        if autoPlay {
            status.playerState = "playing"
        }
        eventContinuation.yield(.trackChanged(status))
        eventContinuation.yield(.queueUpdated(currentQueueInfo()))
    }

    private func currentQueueInfo() -> PlaybackQueueInfo {
        let history = currentTrackIndex > 0 ? Array(demoTracks[..<currentTrackIndex].reversed()) : []
        let upcoming = currentTrackIndex + 1 < demoTracks.count ? Array(demoTracks[(currentTrackIndex + 1)...]) : []
        return PlaybackQueueInfo(
            playlist: status.playlist,
            currentIndex: currentTrackIndex,
            totalTracks: demoTracks.count,
            shuffle: status.shuffle,
            revision: queueRevision,
            stopAfterCurrent: status.stopAfterCurrent ?? false,
            upcomingTracks: upcoming,
            tracks: demoTracks,
            historyTracks: history
        )
    }

    private func paletteForTrackIndex(_ index: Int) -> [[Int]] {
        let palettes: [[[Int]]] = [
            [[255, 62, 134], [116, 62, 255], [46, 213, 255]],
            [[62, 180, 255], [90, 82, 255], [20, 40, 120]],
            [[245, 166, 35], [220, 68, 92], [116, 42, 140]],
            [[46, 213, 175], [30, 136, 229], [108, 92, 231]]
        ]
        return palettes[index % palettes.count]
    }

    private static func demoAuth(registration: AMRClientRegistrationInfo) -> ClientDeviceAuth {
        ClientDeviceAuth(
            deviceId: registration.deviceId,
            shortId: String(registration.deviceId.prefix(6)).uppercased(),
            deviceName: registration.deviceName,
            deviceType: registration.deviceType,
            authorized: true,
            lockScreenControls: true,
            allowDACSelection: true,
            allowDSPPresetSelection: true,
            allowRoomMeasurement: true,
            allowLateNightMode: true,
            allowLibraryModification: true
        )
    }

    // MARK: - Demo Fixtures

    private static func makeDemoTracks() -> [TrackInfo] {
        [
            TrackInfo(
                id: "demo-track-1",
                name: "Midnight in Kyoto",
                artist: "Kenji Sato Trio",
                album: "Blue Note Tokyo Sessions",
                duration: 284,
                hasArtwork: true,
                artworkUrl: "/assets/stations/jazz.png",
                favorited: true,
                isLocal: true,
                sampleRate: 192000,
                bitDepth: 24,
                bitRate: 5120,
                catalogId: "demo-album-1"
            ),
            TrackInfo(
                id: "demo-track-2",
                name: "Shibuya Rain (Take 2)",
                artist: "Kenji Sato Trio",
                album: "Blue Note Tokyo Sessions",
                duration: 248,
                hasArtwork: true,
                artworkUrl: "/assets/stations/jazz.png",
                isLocal: true,
                sampleRate: 192000,
                bitDepth: 24,
                bitRate: 4880,
                catalogId: "demo-album-1"
            ),
            TrackInfo(
                id: "demo-track-3",
                name: "Glass Resonance (Studio Master)",
                artist: "Solenne Ensemble",
                album: "Acoustic Mirror",
                duration: 312,
                hasArtwork: true,
                artworkUrl: "/assets/stations/chill.png",
                isLocal: true,
                sampleRate: 96000,
                bitDepth: 24,
                bitRate: 2840,
                catalogId: "demo-album-2"
            ),
            TrackInfo(
                id: "demo-track-4",
                name: "Velvet Oscillations",
                artist: "Nordik Analogue",
                album: "Horizon Tape Loop",
                duration: 246,
                hasArtwork: true,
                artworkUrl: "/assets/stations/electronic.png",
                isLocal: true,
                sampleRate: 176400,
                bitDepth: 24,
                bitRate: 4210,
                catalogId: "demo-album-3"
            ),
            TrackInfo(
                id: "demo-track-5",
                name: "Magnetic Field (Dub)",
                artist: "Akira & The Tapes",
                album: "Magnetic Field",
                duration: 268,
                hasArtwork: true,
                artworkUrl: "/assets/stations/deep_house.png",
                isLocal: false,
                sampleRate: 192000,
                bitDepth: 24,
                bitRate: 4950,
                catalogId: "demo-album-4"
            ),
            TrackInfo(
                id: "demo-track-6",
                name: "Solaris Adagio",
                artist: "Clara Vance",
                album: "Nocturnes for Strings",
                duration: 340,
                hasArtwork: true,
                artworkUrl: "/assets/stations/personal.png",
                isLocal: true,
                sampleRate: 88200,
                bitDepth: 24,
                bitRate: 2410,
                catalogId: "demo-album-2"
            )
        ]
    }

    private static func makeDemoPlaylists() -> [PlaylistInfo] {
        [
            PlaylistInfo(name: "Audiophile Reference 24/192", trackCount: 24, artworkUrl: "/assets/stations/jazz.png", id: "pl-1", curatorName: "AMR Labs"),
            PlaylistInfo(name: "Late Night Vacuum Tube", trackCount: 18, artworkUrl: "/assets/stations/chill.png", id: "pl-2", curatorName: "Studio Host"),
            PlaylistInfo(name: "Modular & Analog Synth", trackCount: 31, artworkUrl: "/assets/stations/electronic.png", id: "pl-3", curatorName: "Studio Host"),
            PlaylistInfo(name: "Acoustic Soundstage Test", trackCount: 15, artworkUrl: "/assets/stations/discovery.png", id: "pl-4", curatorName: "AMR Labs")
        ]
    }

    private static func makeDemoArtists() -> [ArtistInfo] {
        [
            ArtistInfo(name: "Kenji Sato Trio", id: "ar-1", albumCount: 4),
            ArtistInfo(name: "Solenne Ensemble", id: "ar-2", albumCount: 3),
            ArtistInfo(name: "Nordik Analogue", id: "ar-3", albumCount: 5),
            ArtistInfo(name: "Clara Vance", id: "ar-4", albumCount: 2)
        ]
    }

    private static func makeDemoAlbums(tracks: [TrackInfo]) -> [AlbumInfo] {
        [
            AlbumInfo(id: "demo-album-1", name: "Blue Note Tokyo Sessions", artist: "Kenji Sato Trio", artwork: "/assets/stations/jazz.png", releaseDate: "2026", trackCount: 2, tracks: tracks.filter { $0.catalogId == "demo-album-1" }),
            AlbumInfo(id: "demo-album-2", name: "Acoustic Mirror", artist: "Solenne Ensemble", artwork: "/assets/stations/chill.png", releaseDate: "2025", trackCount: 2, tracks: tracks.filter { $0.catalogId == "demo-album-2" }),
            AlbumInfo(id: "demo-album-3", name: "Horizon Tape Loop", artist: "Nordik Analogue", artwork: "/assets/stations/electronic.png", releaseDate: "2026", trackCount: 1, tracks: tracks.filter { $0.catalogId == "demo-album-3" }),
            AlbumInfo(id: "demo-album-4", name: "Magnetic Field", artist: "Akira & The Tapes", artwork: "/assets/stations/deep_house.png", releaseDate: "2026", trackCount: 1, tracks: tracks.filter { $0.catalogId == "demo-album-4" })
        ]
    }

    private func currentDemoAccountHealth() -> AccountHealthStatus {
        let isAuthorized = demoUserTokenAuthorized
        return AccountHealthStatus(
            status: isAuthorized ? "synchronized" : "not_authorized",
            macAppleId: "listener@amraudio.app",
            isSubscriptionActive: true,
            macStorefront: "143441",
            macCountryCode: "us",
            webStorefront: isAuthorized ? "us" : nil,
            isTokenValid: isAuthorized,
            isTokenExpired: false,
            isAccountsMatched: isAuthorized,
            message: isAuthorized
                ? AMRLocalization.pick(en: "Apple Music synchronized • Demo Mode", ru: "Apple Music синхронизирована • Демо-режим")
                : AMRLocalization.pick(en: "Apple ID authorization required", ru: "Требуется вход через Apple ID")
        )
    }

    private func currentDemoUserTokenStatus() -> UserTokenStatus {
        UserTokenStatus(
            hasUserToken: demoUserTokenAuthorized,
            storefront: "us",
            locale: AMRLocalization.currentLanguageCode == "ru" ? "ru-RU" : "en-US"
        )
    }

    private static func makeDemoStations() -> [StationInfo] {
        [
            StationInfo(
                id: "st-personal",
                name: AMRLocalization.pick(en: "My Station", ru: "Моя станция"),
                artwork: "/assets/stations/personal.png",
                isPersonal: true
            ),
            StationInfo(
                id: "st-discovery",
                name: AMRLocalization.pick(en: "Discovery Station", ru: "Станция открытий"),
                artwork: "/assets/stations/discovery.png",
                isPersonal: true
            ),
            StationInfo(id: "st-jazz", name: "Hi-Res Jazz Lounge", artwork: "/assets/stations/jazz.png"),
            StationInfo(id: "st-electronic", name: "Analog Synthesis", artwork: "/assets/stations/electronic.png"),
            StationInfo(id: "st-chill", name: "Midnight Ambient", artwork: "/assets/stations/chill.png"),
            StationInfo(id: "st-am1", name: "Apple Music 1", artwork: "/assets/stations/apple_music_1.png", isLive: true)
        ]
    }
}
