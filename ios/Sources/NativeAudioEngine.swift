import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class NativeAudioEngine: ObservableObject {
    static let shared = NativeAudioEngine()

    @Published var isPlaying: Bool = false
    @Published var currentTitle: String = ""
    @Published var currentArtist: String = ""

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var currentAlbum: String = "VunguyenCloud Lossless"
    private var currentArtwork: MPMediaItemArtwork?

    var onStateUpdate: ((Bool, Double, Double) -> Void)?
    var onCommand: ((String) -> Void)?

    private init() {
        configureAudioSession()
        configureRemoteCommands()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            print("[VunguyenCloud Audio] Session error:", error)
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.resume()
                self?.onCommand?("play")
            }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pause()
                self?.onCommand?("pause")
            }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?("next") }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?("prev") }
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let ev = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: ev.positionTime) }
            return .success
        }
    }

    func play(urlString: String, title: String, artist: String, album: String, coverUrl: String?, seekSec: Double = 0) {
        guard let url = URL(string: urlString) else { return }
        configureAudioSession()
        cleanupObservers()

        currentTitle = title
        currentArtist = artist
        currentAlbum = album
        currentArtwork = nil

        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        player = newPlayer

        if seekSec > 1 {
            let cm = CMTime(seconds: seekSec, preferredTimescale: 600)
            newPlayer.seek(to: cm)
        }
        newPlayer.play()
        isPlaying = true
        updateNowPlayingInfo(elapsed: seekSec, duration: 0)

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, let p = self.player else { return }
                let cur = time.seconds.isFinite ? time.seconds : 0
                let rawDur = p.currentItem?.duration.seconds ?? 0
                let dur = rawDur.isFinite ? rawDur : 0
                let playing = p.rate > 0
                self.isPlaying = playing
                self.updateNowPlayingInfo(elapsed: cur, duration: dur)
                self.onStateUpdate?(playing, cur, dur)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                self?.onCommand?("ended")
            }
        }

        if let coverUrl, let cUrl = URL(string: coverUrl) {
            Task.detached {
                if let (data, _) = try? await URLSession.shared.data(from: cUrl),
                   let img = UIImage(data: data) {
                    let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                    await MainActor.run {
                        self.currentArtwork = art
                        let cur = self.player?.currentTime().seconds ?? 0
                        let dur = self.player?.currentItem?.duration.seconds ?? 0
                        self.updateNowPlayingInfo(elapsed: cur.isFinite ? cur : 0, duration: dur.isFinite ? dur : 0)
                    }
                }
            }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        let cur = player?.currentTime().seconds ?? 0
        let dur = player?.currentItem?.duration.seconds ?? 0
        updateNowPlayingInfo(elapsed: cur.isFinite ? cur : 0, duration: dur.isFinite ? dur : 0)
    }

    func resume() {
        configureAudioSession()
        player?.play()
        isPlaying = true
    }

    func seek(to sec: Double) {
        let cm = CMTime(seconds: max(0, sec), preferredTimescale: 600)
        player?.seek(to: cm)
    }

    func stop() {
        cleanupObservers()
        player?.pause()
        player = nil
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func cleanupObservers() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        endObserver = nil
    }

    private func updateNowPlayingInfo(elapsed: Double, duration: Double) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTitle,
            MPMediaItemPropertyArtist: currentArtist,
            MPMediaItemPropertyAlbumTitle: currentAlbum,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let art = currentArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
