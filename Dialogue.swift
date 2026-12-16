import AVFoundation
import UIKit

enum Mood { case gentle, broken, whisper }

/// Реплики Миры: субтитры + голос системного синтезатора (ru-RU).
/// Позже синтезатор можно заменить на настоящую озвучку.
final class Dialogue {
    static let shared = Dialogue()

    /// Вызывается на главном потоке. nil — скрыть субтитр.
    var onSubtitle: ((NSAttributedString?) -> Void)?
    /// 0...1 — насколько Мира «сломана».
    var glitch: Double = 0

    private let synth = AVSpeechSynthesizer()
    private var token = 0

    func say(_ text: String, mood: Mood = .gentle, speaker: String? = "Мира") {
        DispatchQueue.main.async {
            self.token += 1
            let t = self.token
            let level = max(self.glitch, mood == .broken ? 0.5 : 0.0)
            let shown = level > 0.2 ? self.distort(text, level: level) : text
            self.onSubtitle?(self.format(shown, speaker: speaker, mood: mood))
            self.speak(text, mood)
            let duration = max(2.8, Double(text.count) * 0.08)
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                if self.token == t { self.onSubtitle?(nil) }
            }
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.token += 1
            self.synth.stopSpeaking(at: .immediate)
            self.onSubtitle?(nil)
        }
    }

    private func speak(_ text: String, _ mood: Mood) {
        if synth.isSpeaking { synth.stopSpeaking(at: .word) }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "ru-RU")
        switch mood {
        case .gentle:
            u.pitchMultiplier = Float(1.2 - glitch * 0.3)
            u.rate = 0.46
        case .broken:
            u.pitchMultiplier = 0.75
            u.rate = 0.40
        case .whisper:
            u.pitchMultiplier = 0.55
            u.rate = 0.36
            u.volume = 0.8
        }
        synth.speak(u)
    }

    private func format(_ text: String, speaker: String?, mood: Mood) -> NSAttributedString {
        let color: UIColor
        switch mood {
        case .gentle: color = UIColor(red: 0.55, green: 0.9, blue: 1.0, alpha: 1)
        case .broken: color = UIColor(red: 1.0, green: 0.7, blue: 0.3, alpha: 1)
        case .whisper: color = UIColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1)
        }
        let result = NSMutableAttributedString()
        if let speaker = speaker {
            result.append(NSAttributedString(string: speaker + ": ", attributes: [
                .font: UIFont.boldSystemFont(ofSize: 17),
                .foregroundColor: color
            ]))
        }
        result.append(NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 17, weight: .medium),
            .foregroundColor: UIColor.white
        ]))
        return result
    }

    private func distort(_ text: String, level: Double) -> String {
        let junk = Array("▒░█#%")
        var out = ""
        for ch in text {
            if ch != " " && Double.random(in: 0...1) < level * 0.06 {
                out.append(junk.randomElement()!)
            } else {
                out.append(ch)
            }
        }
        return out
    }
}
