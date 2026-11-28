import IslandCore
@testable import Providers
import XCTest

final class NowPlayingExtrasTests: XCTestCase {
    func testCapabilitiesFromCommandIDs() {
        // Spotify on macOS 27 (probed): play/pause/toggle, next/prev, FF/rewind, seek.
        let spotify = MediaCapabilities(commands: [24, 10, 11, 8, 9, 5, 4, 2, 1, 0])
        XCTAssertEqual(spotify, [.nextPrevious, .seek])
        let music = MediaCapabilities(commands: [0, 1, 2, 4, 5, 6, 7, 19, 21, 24])
        XCTAssertTrue(music.isSuperset(of: [.shuffle, .repeat, .rate, .like, .seek]))
        let podcast = MediaCapabilities(commands: [0, 1, 2, 17, 18, 19, 24])
        XCTAssertTrue(podcast.contains(.skipInterval))
        XCTAssertFalse(podcast.contains(.nextPrevious))
    }

    func testRepeatModeDecoding() {
        XCTAssertEqual(RepeatMode(mediaRemote: 1), .off)
        XCTAssertEqual(RepeatMode(mediaRemote: 2), .one)
        XCTAssertEqual(RepeatMode(mediaRemote: 3), .all)
        XCTAssertNil(RepeatMode(mediaRemote: 0))
    }

    func testParsesCommandsAndModes() {
        let line = #"{"type":"state","playing":true,"title":"T","commands":[0,1,6,7,21],"shuffle":3,"repeat":2,"liked":true,"explicit":true,"elapsedAt":0}"#
        guard case .state(let s) = NowPlayingMessage(line: Data(line.utf8)) else { return XCTFail() }
        XCTAssertEqual(s.commands, [0, 1, 6, 7, 21])
        XCTAssertEqual(s.shuffleMode, 3)
        XCTAssertEqual(s.repeatMode, 2)
        XCTAssertEqual(s.liked, true)
        XCTAssertTrue(s.explicit)
        let bare = #"{"type":"state","playing":false,"title":"T","shuffle":null,"elapsedAt":0}"#
        guard case .state(let b) = NowPlayingMessage(line: Data(bare.utf8)) else { return XCTFail() }
        XCTAssertNil(b.commands)
        XCTAssertNil(b.shuffleMode)
        XCTAssertFalse(b.explicit)
    }

    func testTitleCleaner() {
        XCTAssertEqual(TitleCleaner.clean("Here Comes the Sun (Remastered 2009)"), "Here Comes the Sun")
        XCTAssertEqual(TitleCleaner.clean("Song - Radio Edit"), "Song")
        XCTAssertEqual(TitleCleaner.clean("Song - 2011 Remaster"), "Song")
        XCTAssertEqual(TitleCleaner.clean("Track [Official Music Video]"), "Track")
        XCTAssertEqual(TitleCleaner.clean("Live and Let Die"), "Live and Let Die")     // not an annotation
        XCTAssertEqual(TitleCleaner.clean("Mr. Brightside"), "Mr. Brightside")
        XCTAssertEqual(TitleCleaner.clean("(Live)"), "(Live)")                           // never empties a title
    }

    func testSpotifyLink() {
        XCTAssertEqual(PlayerScripting.spotifyWebURL(fromURI: "spotify:track:4uLU6hMCjMI75M1A2tKUQC")?.absoluteString,
                       "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC")
        XCTAssertNil(PlayerScripting.spotifyWebURL(fromURI: "nonsense"))
    }

    func testModeChangesAreNotRedundant() {
        let a = NowPlayingState(isPlaying: true, title: "S", duration: 100, elapsed: 1, elapsedAt: Date(timeIntervalSince1970: 0), rate: 1, shuffleMode: 1)
        var b = a
        b.shuffleMode = 3
        XCTAssertFalse(NowPlayingProvider.isRedundant(b, after: a))
    }
}
