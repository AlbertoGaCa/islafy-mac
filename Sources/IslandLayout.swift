import CoreGraphics

enum IslandMetrics {
    static let collapsedWidth: CGFloat = 250
    static let collapsedHeight: CGFloat = 38
    static let expandedWidth: CGFloat = 430
    static let expandedHeight: CGFloat = 178
    static let lyricsWidth: CGFloat = 470
    static let lyricsHeight: CGFloat = 196
    static let cardTop: CGFloat = 6
    static let sidePadding: CGFloat = 10
    static let bottomPadding: CGFloat = 8
    static let toastHeight: CGFloat = 26
    static let toastGap: CGFloat = 8
    static let toastExtra: CGFloat = 34
    static let canvasWidth: CGFloat = 520
    static let canvasHeight: CGFloat = 220
}

func islandLerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

func islandEaseOut(_ value: CGFloat) -> CGFloat {
    let t = min(max(value, 0), 1)
    return 1 - pow(1 - t, 3)
}

struct IslandLayout {
    let card: CGRect
    let cover: CGRect
    let previous: CGRect
    let play: CGRect
    let next: CGRect
    let like: CGRect
    let volume: CGRect
    let lyricsButton: CGRect
    let back: CGRect
    let grip: CGRect

    init(anim: CGFloat, lyricsOpen: Bool) {
        let t = islandEaseOut(anim)
        let width = islandLerp(
            IslandMetrics.collapsedWidth,
            lyricsOpen ? IslandMetrics.lyricsWidth : IslandMetrics.expandedWidth,
            t
        )
        let height = islandLerp(
            IslandMetrics.collapsedHeight,
            lyricsOpen ? IslandMetrics.lyricsHeight : IslandMetrics.expandedHeight,
            t
        )
        card = CGRect(x: 0, y: 0, width: width, height: height)

        if lyricsOpen && t > 0.55 {
            cover = CGRect(x: 18, y: 14, width: 38, height: 38)
        } else if t > 0.55 {
            cover = CGRect(x: 18, y: 18, width: 64, height: 64)
        } else {
            cover = CGRect(x: 9, y: 4, width: 30, height: 30)
        }

        let controlsY = card.minY + 102
        previous = CGRect(x: 18, y: controlsY, width: 32, height: 32)
        play = CGRect(x: 56, y: controlsY - 4, width: 40, height: 40)
        next = CGRect(x: 102, y: controlsY, width: 32, height: 32)
        like = CGRect(x: 136, y: controlsY + 1, width: 28, height: 28)
        volume = CGRect(x: 186, y: controlsY + 10, width: 94, height: 12)
        lyricsButton = CGRect(x: card.maxX - 102, y: controlsY, width: 84, height: 30)
        back = CGRect(x: card.maxX - 42, y: 14, width: 26, height: 26)
        grip = CGRect(x: card.midX - 18, y: card.minY + 5, width: 36, height: 4)
    }

}

enum IslandControl {
    case cover
    case previous
    case play
    case next
    case like
    case volume
    case lyrics
    case back
    case background
}

func islandExpanded(anim: CGFloat) -> Bool {
    islandEaseOut(anim) > 0.55
}
