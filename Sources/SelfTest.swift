import Darwin
import Foundation

enum SelfTest {
    static func run() {
        var failures = 0

        func check(_ condition: Bool, _ label: String) {
            if condition {
                print("ok  \(label)")
            } else {
                failures += 1
                print("FAIL \(label)")
            }
        }

        let synced = LyricsService.parseLRC(
            "[00:01.00]One\n[00:02.50][00:03.50]Two\nnot a timestamp\n[00:04.25]"
        )
        check(synced.count == 3, "LRC line count")
        check(synced.first?.at == 1.0, "LRC first timestamp")
        check(synced.last?.at == 3.5, "LRC multi-timestamp")
        check(synced.first?.text == "One", "LRC text")

        check(LyricsService.cleanTitle("Song (feat. Someone) [Remastered 2011]") == "Song", "clean feat/remaster")
        check(LyricsService.cleanTitle("Track - Live at Home") == "Track", "clean live suffix")
        check(LyricsService.cleanTitle("Song (Intro)") == "Song (Intro)", "keep non-removable parenthesis")

        let items: [[String: Any]] = [
            ["duration": 200, "syncedLyrics": ""],
            ["duration": 241, "syncedLyrics": "[00:01.00]A"],
            ["duration": 260, "syncedLyrics": "[00:01.00]B"]
        ]
        let best = LyricsService.pickBest(items, duration: 240)
        check((best?["duration"] as? Int) == 241, "pick best duration")

        var state = IslandLyricsView()
        state.lines = [
            IslandLyricLine(at: 0, text: "a"),
            IslandLyricLine(at: 10, text: "b"),
            IslandLyricLine(at: 20, text: "c")
        ]
        check(state.lineIndex(position: 15, duration: 100) == 1, "line index middle")
        check(state.lineIndex(position: 50, duration: 100) == 2, "line index last")

        var plain = IslandLyricsView()
        plain.plain = ["a", "b", "c", "d"]
        check(plain.lineIndex(position: 50, duration: 100) == 2, "plain index")

        if failures == 0 {
            print("\nself-test OK")
            exit(0)
        } else {
            print("\n\(failures) failure(s)")
            exit(1)
        }
    }
}
