// Test source for the perf gate: plays a quiet clip and publishes Now Playing info with artwork,
// so Zenith shows the media activity (art + live bars).  Usage: player <audio file> <seconds>
import AppKit
import AVFoundation
import MediaPlayer
let p = try! AVAudioPlayer(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
p.volume = 0.03
p.numberOfLoops = -1
p.play()
let img = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
    NSGradient(colors: [NSColor(red: 0.95, green: 0.35, blue: 0.45, alpha: 1), NSColor(red: 0.35, green: 0.2, blue: 0.85, alpha: 1)])!.draw(in: r, angle: 45); return true }
let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
let c = MPNowPlayingInfoCenter.default()
func publish() {
    c.nowPlayingInfo = [MPMediaItemPropertyTitle: "Zenith Test Track", MPMediaItemPropertyArtist: "Zenith M2", MPMediaItemPropertyAlbumTitle: "Pulse",
                        MPMediaItemPropertyArtwork: art, MPMediaItemPropertyPlaybackDuration: 215.0,
                        MPNowPlayingInfoPropertyPlaybackRate: p.isPlaying ? 1.0 : 0.0, MPNowPlayingInfoPropertyElapsedPlaybackTime: p.currentTime.truncatingRemainder(dividingBy: 215)]
    c.playbackState = p.isPlaying ? .playing : .paused
}
publish()
let rc = MPRemoteCommandCenter.shared()
rc.playCommand.addTarget { _ in p.play(); publish(); print("PLAY"); return .success }
rc.pauseCommand.addTarget { _ in p.pause(); publish(); print("PAUSE"); return .success }
rc.togglePlayPauseCommand.addTarget { _ in if p.isPlaying { p.pause() } else { p.play() }; publish(); print("TOGGLE"); return .success }
rc.nextTrackCommand.addTarget { _ in print("NEXT"); return .success }
rc.previousTrackCommand.addTarget { _ in print("PREV"); return .success }
setvbuf(stdout, nil, _IOLBF, 0)
RunLoop.main.run(until: Date().addingTimeInterval(Double(CommandLine.arguments[2])!))
