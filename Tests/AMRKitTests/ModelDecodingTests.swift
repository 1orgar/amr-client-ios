import AMRKit
import Foundation
import Testing

@Suite("AMRKit Model Decoding")
struct ModelDecodingTests {
    @Test("Decodes PlayerStatus with external amp and hi-res spectral analysis")
    func decodePlayerStatus() throws {
        let json = """
        {
          "player_state": "playing",
          "position": 42.5,
          "duration": 240.0,
          "volume": 38,
          "lock_volume_100": true,
          "amp_volume_control": true,
          "amp_brand_name": "Rotel A14 MKII",
          "amp_volume": 38,
          "amp_max_volume": 75,
          "amp_muted": false,
          "is_bit_perfect": true,
          "audio_quality": "Hi-Res Lossless (ALAC 24-bit/192kHz)",
          "audio_device_name": "Chord Qutest",
          "spectral_analysis": {
            "sample_rate": 192000,
            "verdict": "true_hires",
            "verdict_title": "Verified Hi-Res",
            "tt_dr_score": 14
          },
          "track": {
            "id": "t-1",
            "name": "Midnight in Kyoto",
            "artist": "Kenji Sato Trio",
            "album": "Blue Note Sessions",
            "duration": 240,
            "artwork_url": "/assets/stations/jazz.png"
          }
        }
        """

        let status = try JSONDecoder().decode(PlayerStatus.self, from: Data(json.utf8))
        #expect(status.isPlaying == true)
        #expect(status.isExternalAmpActive == true)
        #expect(status.effectiveMaxVolume == 75)
        #expect(status.effectiveVolume == 38)
        #expect(status.spectralAnalysis?.ttDrScore == 14)
        #expect(status.spectralAnalysis?.verdictTitle == "Verified Hi-Res")
        #expect(status.track?.name == "Midnight in Kyoto")
    }

    @Test("Decodes ClientDeviceAuth supporting authorized and is_authorized keys")
    func decodeClientDeviceAuth() throws {
        let json = """
        {
          "device_id": "abc-123",
          "short_id": "ABC123",
          "device_name": "Studio iPhone",
          "device_type": "mobile",
          "is_authorized": true,
          "lock_screen_controls": true,
          "allow_dac_selection": true,
          "allow_dsp_preset_selection": true,
          "allow_room_measurement": false,
          "allow_late_night_mode": true,
          "allow_library_modification": true,
          "device_secret": "sec_xyz"
        }
        """

        let auth = try JSONDecoder().decode(ClientDeviceAuth.self, from: Data(json.utf8))
        #expect(auth.deviceId == "abc-123")
        #expect(auth.shortId == "ABC123")
        #expect(auth.authorized == true)
        #expect(auth.allowDACSelection == true)
        #expect(auth.allowRoomMeasurement == false)
        #expect(auth.deviceSecret == "sec_xyz")
    }

    @Test("Decodes AIPromptItem with string pinned flag and BookletInfo")
    func decodeAIAndBooklet() throws {
        let aiJSON = """
        {
          "label": "Warm Jazz",
          "prompt": "Warm acoustic jazz trio",
          "label_ru": "Тёплый джаз",
          "prompt_ru": "Акустический джаз",
          "pinned": "true"
        }
        """
        let prompt = try JSONDecoder().decode(AIPromptItem.self, from: Data(aiJSON.utf8))
        #expect(prompt.isPinned == true)
        #expect(prompt.localizedLabel(languageCode: "ru") == "Тёплый джаз")
        #expect(prompt.localizedPrompt(languageCode: "en") == "Warm acoustic jazz trio")

        let bookletJSON = """
        {
          "album_id": "al-1",
          "has_booklet": true,
          "page_count": 1,
          "pages": [{"index": 1, "title": "Cover"}],
          "track_credits": [{"track_number": 1, "title": "Track 1", "performers": ["Alice"]}]
        }
        """
        let booklet = try JSONDecoder().decode(BookletInfo.self, from: Data(bookletJSON.utf8))
        #expect(booklet.hasBooklet == true)
        #expect(booklet.pages.first?.pageNumber == 1)
        #expect(booklet.trackCredits.first?.performers == ["Alice"])
    }

    @Test("Decodes live AMRMac register_device, WLED, account status, cloud sync, and hydration payloads")
    func decodeLiveServerPayloads() throws {
        let authJSON = """
        {
          "device_id": "5b203651-2baf-4e70-9ab1-a54f7e776b1f",
          "short_id": "5B2036",
          "device_name": "iPhone 18 Pro",
          "device_type": "mobile",
          "authorized": true,
          "is_authorized": true,
          "removed": false,
          "first_seen_at": 1796130596.343614,
          "last_seen_at": 1796130596.343614,
          "last_ip": "10.195.121.244"
        }
        """
        let auth = try JSONDecoder().decode(ClientDeviceAuth.self, from: Data(authJSON.utf8))
        #expect(auth.authorized == true)
        #expect(auth.firstSeenAt == "1796130596.343614")
        #expect(auth.lastSeenAt == "1796130596.343614")
        #expect(auth.lastIP == "10.195.121.244")

        let wledJSON = """
        {
          "udp_port": 21324,
          "ip": "10.10.30.25",
          "enabled": false,
          "mode": "off",
          "default_tv_mode": false,
          "led_count": 60,
          "brightness": 0.92,
          "idle_sleeping": false,
          "idle_auto_off_seconds": 300
        }
        """
        let wled = try JSONDecoder().decode(WLEDSettings.self, from: Data(wledJSON.utf8))
        #expect(wled.udpPort == 21324)
        #expect(wled.brightness == 235)
        #expect(wled.defaultTVMode == "false")

        let accountJSON = """
        {
          "status": "synchronized",
          "is_accounts_matched": true,
          "is_subscription_active": true,
          "is_token_valid": true,
          "is_token_expired": false,
          "mac_storefront": "143441",
          "web_storefront": "us",
          "checked_at": 817824654.307181,
          "message": "OK"
        }
        """
        let account = try JSONDecoder().decode(AccountHealthStatus.self, from: Data(accountJSON.utf8))
        #expect(account.status == "synchronized")
        #expect(account.checkedAt == "817824654.307181")

        let syncJSON = """
        {
          "enabled": true,
          "is_syncing": false,
          "icloud_signed_in": true,
          "last_sync_timestamp": 1796130500,
          "provider": "icloud_drive"
        }
        """
        let sync = try JSONDecoder().decode(CloudSyncStatus.self, from: Data(syncJSON.utf8))
        #expect(sync.enabled == true)
        #expect(sync.status == "synced")
        #expect(sync.lastSyncAt == 1796130500)

        let queueJSON = """
        {
          "tracks": [{"id": "6902", "name": "Open Your Eyes", "artist": "Guano Apes", "album": "Proud Like a God", "duration": 188}],
          "total_tracks": 1,
          "playlist": "Apple Music",
          "shuffle": false,
          "upcoming_tracks": [],
          "history_tracks": [],
          "current_index": 0
        }
        """
        let queue = try JSONDecoder().decode(PlaybackQueueInfo.self, from: Data(queueJSON.utf8))
        #expect(queue.tracks.count == 1)
        #expect(queue.playlist == "Apple Music")

        let roomJSON = """
        {
          "profiles": [],
          "bands_hz": [20, 25, 31.5, 40],
          "enabled": false,
          "active_profile_id": "",
          "is_test_signal_playing": false,
          "active_profile": null
        }
        """
        let room = try JSONDecoder().decode(RoomAcousticState.self, from: Data(roomJSON.utf8))
        #expect(room.bandsHz.count == 4)
        #expect(room.enabled == false)

        let dspJSON = """
        {
          "mode": "passthrough",
          "profile": "balanced",
          "dsd_rate": 256,
          "headroom_db": -3.5,
          "is_running": false,
          "active_preset_id": "builtin_passthrough",
          "active_preset_name": "Bit-Perfect Passthrough",
          "presets": [{"id": "builtin_passthrough", "name": "Bit-Perfect", "subtitle": "Direct PCM", "is_builtin": true, "mode": "passthrough", "dsd_rate": 256, "profile": "7EC-Balanced", "updated_at": 0}],
          "late_night_drc": {
            "enabled": false,
            "mode": "off",
            "profile": "concert",
            "updated_at": 1795550960.0177,
            "profiles": [{"id": "gentle", "title": "Gentle", "short_label": "Gentle", "subtitle": "Soft"}],
            "modes": [{"id": "off", "title": "Off", "short_label": "Off", "subtitle": "Bypass"}]
          },
          "mastering_restoration": {
            "enabled": false,
            "declip_mode": "off",
            "deesser_mode": "off",
            "updated_at": 1795550936.545518,
            "declip_modes": [{"id": "off", "title": "Off", "short_label": "Off", "subtitle": "Bypass"}],
            "deesser_modes": [{"id": "off", "title": "Off", "short_label": "Off", "subtitle": "Bypass"}]
          }
        }
        """
        let dsp = try JSONDecoder().decode(DSPSettingsState.self, from: Data(dspJSON.utf8))
        #expect(dsp.presets.count == 1)
        #expect(dsp.lateNightDrc?.profile == "concert")
        #expect(dsp.masteringRestoration?.declipMode == "off")

        let devicesJSON = """
        {
          "current_device": {"id": 79, "uid": "BuiltInSpeakerDevice", "name": "MacBook Air Speakers", "isDefault": true, "transportType": "builtin", "availableSampleRates": [44100, 48000]},
          "devices": [{"id": 79, "uid": "BuiltInSpeakerDevice", "name": "MacBook Air Speakers", "isDefault": true, "transportType": "builtin", "availableSampleRates": [44100, 48000]}]
        }
        """
        let devices = try JSONDecoder().decode(AudioDevicesResponse.self, from: Data(devicesJSON.utf8))
        #expect(devices.devices.count == 1)
        #expect(devices.currentDevice?.uid == "BuiltInSpeakerDevice")

        let aiJSON = """
        {
          "enabled": true,
          "engine": "Apple Neural Engine",
          "is_apple_silicon": true,
          "suggestions": [{"label": "Warm", "prompt": "Warm jazz", "label_en": "Warm", "prompt_en": "Warm jazz", "label_ru": "Тёплый", "prompt_ru": "Тёплый джаз"}]
        }
        """
        let ai = try JSONDecoder().decode(AICuratorSettings.self, from: Data(aiJSON.utf8))
        #expect(ai.enabled == true)
        #expect(ai.suggestions.count == 1)

        let exploreJSON = """
        {
          "country": "us",
          "hero_cards": [{"index": 0, "id": "h-1", "title": "Hero", "name": "Hero", "sub": "Tagline", "tag": "HI-RES", "type": "playlist", "url": "https://music.apple.com", "artwork": "/a.jpg"}],
          "stations": [{"id": "st-1", "name": "AM 1", "subtitle": "Live", "color": "linear-gradient(135deg, #1c1c1e, #3a3a3c)", "is_live": true, "artwork": "/s.png", "url": "https://music.apple.com"}],
          "genres": [{"name": "Rock", "query": "rock", "color": "#ff0000"}],
          "personal_recommendations": [{"id": "rec-1", "title": "Made for You", "contents": [{"id": "al-1", "type": "albums", "name": "Album 1", "artwork": "/al.jpg"}]}]
        }
        """
        let explore = try JSONDecoder().decode(ExploreFeedResponse.self, from: Data(exploreJSON.utf8))
        #expect(explore.heroCards.first?.subtitle == "Tagline")
        #expect(explore.stations.first?.isLive == true)
        #expect(explore.personalRecommendations.first?.contents.count == 1)

        let unavailableBookletJSON = """
        {
          "available": false,
          "booklet_id": "bk-none",
          "album": "Single",
          "artist": "Artist",
          "page_count": 0,
          "pages": []
        }
        """
        let emptyBooklet = try JSONDecoder().decode(BookletInfo.self, from: Data(unavailableBookletJSON.utf8))
        #expect(emptyBooklet.hasBooklet == false)
        #expect(emptyBooklet.isAvailable == false)

        let liveBookletJSON = """
        {
          "available": true,
          "booklet_id": "bk-1",
          "album": "Discovery",
          "artist": "Daft Punk",
          "page_count": 2,
          "pages": [{"page_index": 0, "page_number": 1, "width": 595.0, "height": 842.0, "image_url": "/api/booklet/page?id=bk-1&page=0"}],
          "editorial": {
            "summary_quote": "French Touch Classic",
            "editorial_paragraphs": ["Para 1"],
            "tracks": [{"number": 1, "title": "One More Time", "artist": "Daft Punk", "duration_seconds": 320}]
          }
        }
        """
        let liveBooklet = try JSONDecoder().decode(BookletInfo.self, from: Data(liveBookletJSON.utf8))
        #expect(liveBooklet.hasBooklet == true)
        #expect(liveBooklet.isAvailable == true)
        #expect(liveBooklet.albumName == "Discovery")
        #expect(liveBooklet.pages.first?.width == 595)
        #expect(liveBooklet.trackCredits.first?.durationLabel == "5:20")

        let zeroPagesBookletJSON = """
        {
          "available": true,
          "booklet_id": "bk-zero",
          "album": "Empty",
          "artist": "Artist",
          "page_count": 0,
          "pages": [],
          "editorial": {}
        }
        """
        let zeroPagesBooklet = try JSONDecoder().decode(BookletInfo.self, from: Data(zeroPagesBookletJSON.utf8))
        #expect(zeroPagesBooklet.hasBooklet == true)
        #expect(zeroPagesBooklet.isAvailable == false)
    }

    @Test("Volume control availability requires either unlocked system volume or external amp control")
    func volumeControlAvailabilityLogic() throws {
        let lockedNoAmpJSON = """
        {
          "lock_volume_100": true,
          "amp_volume_control": false
        }
        """
        let lockedNoAmp = try JSONDecoder().decode(PlayerStatus.self, from: Data(lockedNoAmpJSON.utf8))
        #expect(lockedNoAmp.isVolumeControlAvailable == false)

        let lockedWithAmpJSON = """
        {
          "lock_volume_100": true,
          "amp_volume_control": true
        }
        """
        let lockedWithAmp = try JSONDecoder().decode(PlayerStatus.self, from: Data(lockedWithAmpJSON.utf8))
        #expect(lockedWithAmp.isVolumeControlAvailable == true)

        let softwareVolumeJSON = """
        {
          "lock_volume_100": false,
          "amp_volume_control": false
        }
        """
        let softwareVolume = try JSONDecoder().decode(PlayerStatus.self, from: Data(softwareVolumeJSON.utf8))
        #expect(softwareVolume.isVolumeControlAvailable == true)
    }

    @Test("Decodes full SearchResponse including playlists, artists, and pagination")
    func decodesFullSearchResponse() throws {
        let searchJSON = """
        {
          "songs": [{"id": "101", "name": "Midnight", "artist": "M83", "album": "Hurry Up", "is_local": true}],
          "albums": [{"id": "202", "name": "Hurry Up", "artist": "M83", "artwork_url": "https://example.com/alb.jpg"}],
          "playlists": [{"id": "pl.u-1", "name": "Synth Essentials", "curator": "Apple Music", "in_library": true, "track_count": 40}],
          "artists": [{"id": "303", "name": "M83", "genre": "Electronic"}],
          "offset": 0,
          "limit": 25,
          "has_more": true,
          "request_id": 7
        }
        """
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: Data(searchJSON.utf8))
        #expect(decoded.songs.first?.isLocal == true)
        #expect(decoded.albums.first?.name == "Hurry Up")
        #expect(decoded.playlists.first?.curatorName == "Apple Music")
        #expect(decoded.playlists.first?.inLibrary == true)
        #expect(decoded.artists.first?.genre == "Electronic")
        #expect(decoded.hasMore == true)
        #expect(decoded.requestId == 7)
    }

    @Test("Decodes wrapped get_album envelope and partial library metadata")
    func decodesWrappedAlbumDetailEnvelope() throws {
        let json = """
        {
          "album": {
            "id": "alb-42",
            "name": "Blue Note Tokyo Sessions",
            "artist": "Kenji Sato Trio",
            "artwork": "/assets/stations/jazz.png",
            "release_date": "2026",
            "track_count": 2,
            "is_library_view": true,
            "is_complete_in_library": false,
            "catalog_track_count": 8,
            "catalog_album_id": "cat-42",
            "tracks": [
              {"id": "t1", "name": "Midnight in Kyoto", "artist": "Kenji Sato Trio", "duration": 284},
              {"id": "t2", "name": "Shibuya Rain", "artist": "Kenji Sato Trio", "duration": 248}
            ]
          }
        }
        """
        let envelope = try JSONDecoder().decode(AlbumDetailEnvelope.self, from: Data(json.utf8))
        let album = try #require(envelope.album)
        #expect(album.id == "alb-42")
        #expect(album.name == "Blue Note Tokyo Sessions")
        #expect(album.artist == "Kenji Sato Trio")
        #expect(album.isLibraryView == true)
        #expect(album.isCompleteInLibrary == false)
        #expect(album.catalogTrackCount == 8)
        #expect(album.tracks?.count == 2)
        #expect(album.tracks?.first?.name == "Midnight in Kyoto")
    }

    @Test("Decodes ArtistLibraryDetailResponse and PlaylistTracksResponse safely")
    func decodesArtistLibraryAndPlaylistResponses() throws {
        let artistJSON = """
        {
          "artist": "Kenji Sato Trio",
          "track_count": 5,
          "album_count": 2,
          "artwork_url": "/assets/stations/jazz.png",
          "albums": [{"id": "a1", "name": "Tokyo", "artist": "Kenji Sato Trio"}],
          "songs": [{"id": "s1", "name": "Kyoto", "artist": "Kenji Sato Trio"}]
        }
        """
        let artistDetail = try JSONDecoder().decode(ArtistLibraryDetailResponse.self, from: Data(artistJSON.utf8))
        #expect(artistDetail.artist == "Kenji Sato Trio")
        #expect(artistDetail.trackCount == 5)
        #expect(artistDetail.albumCount == 2)
        #expect(artistDetail.artwork == "/assets/stations/jazz.png")
        #expect(artistDetail.albums.count == 1)
        #expect(artistDetail.songs.count == 1)

        let playlistJSON = """
        {
          "playlist": "Late Night",
          "playlist_id": "pl-99"
        }
        """
        let plTracks = try JSONDecoder().decode(PlaylistTracksResponse.self, from: Data(playlistJSON.utf8))
        #expect(plTracks.playlist == "Late Night")
        #expect(plTracks.id == "pl-99")
        #expect(plTracks.tracks.isEmpty)
    }

    @Test("Decodes PlaybackQueueInfo with upcoming_tracks and history_tracks")
    func decodesQueueUpcomingAndHistory() throws {
        let queueJSON = """
        {
          "playlist": "Evening Jazz",
          "current_index": 2,
          "total_tracks": 5,
          "shuffle": false,
          "history_tracks": [
            {"id": "h1", "name": "Previous One", "artist": "Artist A"},
            {"id": "h0", "name": "Older Track", "artist": "Artist B"}
          ],
          "upcoming_tracks": [
            {"id": "u0", "name": "Next Track", "artist": "Artist C"}
          ]
        }
        """
        let queue = try JSONDecoder().decode(PlaybackQueueInfo.self, from: Data(queueJSON.utf8))
        #expect(queue.playlist == "Evening Jazz")
        #expect(queue.historyTracks.map(\.name) == ["Previous One", "Older Track"])
        #expect(queue.upcomingTracks.map(\.name) == ["Next Track"])
    }
}
