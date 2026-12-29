import AppKit

/// Plays the alarm sound once, or again and again until stopped.
final class Ringer {
    private var sound: NSSound?
    private var timer: Timer?

    func playOnce(soundName: String) {
        sound?.stop()
        sound = NSSound(named: soundName)
        if sound?.play() != true { NSSound.beep() }
    }

    func start(soundName: String) {
        stop()
        playOnce(soundName: soundName)
        let timer = Timer(timeInterval: 2.5, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.playOnce(soundName: soundName) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        sound?.stop()
    }
}
