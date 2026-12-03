import SwiftUI

/// Simeon himself, pixel for pixel: his still frames, and his run cycle (five frames in a bigger
/// box, from brand/sprites/simeon-run.gif).
/// Written by src/make_icon.py from src/simeon_frames.json and src/simeon_run.json — don't edit.
enum SimeonFrame: String, CaseIterable {
    case idleA, idleB, runA, runB, run1, run2, run3, run4, run5
    /// The run cycle, frame n (any n: it goes round).
    static func run(_ n: Int) -> SimeonFrame {
        let all: [SimeonFrame] = [.run1, .run2, .run3, .run4, .run5]
        return all[((n % all.count) + all.count) % all.count]
    }
}

struct SimeonSprite: View {
    var pixel: CGFloat = 4
    var frame: SimeonFrame = .idleA
    /// The grids are drawn facing left; mirrored, as on the study app's home screen.
    var facingRight: Bool = true
    /// Drawn in the run's box, so standing and running take the same space and share the same
    /// feet: for anything that runs. Off, a still frame is its own size, as before.
    var boxed: Bool = false

    static let pixelsWide = 26, pixelsTall = 16
    /// The run's box, and where a still frame sits in it.
    static let boxWide = 31, boxTall = 19, boxX = 2, boxY = 3

    static let grids: [SimeonFrame: [String]] = [
        .idleA: [
            "....................BBBB..",
            "...................BBBBBB.",
            "..................BBBBBBBB",
            "..................BBBBBBBB",
            "......BB..........BBB..BBB",
            "......BB..........BBB...BB",
            "...BBBB...BBBB.....BBB..B.",
            ".BBEEBB.BBBBBBBBB..BBB....",
            "KBBEEBBBBBBBBDBBBB..BB....",
            "BBBBBBBBBBBDDDBBBBBBBB....",
            ".BBBBBBDBBBDDDDBBBBBB.....",
            "....LDDLLLBDDDDDBBB.......",
            "......DDLLLLDDDDBB........",
            "......DD.LLLLDDDM.........",
            ".....DDD...DDDDDD.........",
            ".....DD....DDDD...........",
        ],
        .idleB: [
            "....................BBBB..",
            "...................BBBBBB.",
            "..................BBBBBBBB",
            "..................BBBBBBBB",
            "......BB..........BBB..BBB",
            "......BB..........BBB...BB",
            "...BBBB...BBBB.....BBB..B.",
            ".BBBBBB.BBBBBBBBB..BBB....",
            "KBBEEBBBBBBBBDBBBB..BB....",
            "BBBBBBBBBBBDDDBBBBBBBB....",
            ".BBBBBBDBBBDDDDBBBBBB.....",
            "....LDDLLLBDDDDDBBB.......",
            "......DDLLLLDDDDBB........",
            "......DD.LLLLDDDM.........",
            ".....DDD...DDDDDD.........",
            ".....DD....DDDD...........",
        ],
        .runA: [
            "....................BBBB..",
            "...................BBBBBB.",
            "..................BBBBBBBB",
            "..................BBBBBBBB",
            "......BB..........BBB..BBB",
            "......BB..........BBB...BB",
            "...BBBB...BBBB.....BBB..B.",
            ".BBEEBB.BBBBBBBBB..BBB....",
            "KBBEEBBBBBBBBDBBBB..BB....",
            "BBBBBBBBBBBDDDBBBBBBBB....",
            ".BBBBBBDBBBDDDDBBBBBB.....",
            "....LDDLLLBDDDDDBBB.......",
            "......DDLLLLDDDDBB........",
            "......DD.LLLLDDDM.........",
            "....DDD....DDDDDDD........",
            "...DDD......DD...DDD......",
        ],
        .runB: [
            "....................BBBB..",
            "...................BBBBBB.",
            "..................BBBBBBBB",
            "..................BBBBBBBB",
            "......BB..........BBB..BBB",
            "......BB..........BBB...BB",
            "...BBBB...BBBB.....BBB..B.",
            ".BBEEBB.BBBBBBBBB..BBB....",
            "KBBEEBBBBBBBBDBBBB..BB....",
            "BBBBBBBBBBBDDDBBBBBBBB....",
            ".BBBBBBDBBBDDDDBBBBBB.....",
            "....LDDLLLBDDDDDBBB.......",
            "......DDLLLLDDDDBB........",
            "......DD.LLLLDDDM.........",
            "......DDD..DDDDDD.........",
            ".......DD...DDDD..........",
        ],
        .run1: [
            "...............................",
            "...............................",
            "...............................",
            "......................BBBB.....",
            ".....................BBBBBB....",
            "....................BBBBBBBB...",
            "....................BBBBBBBB...",
            "........BB..........BBB..BBB...",
            "........BB..........BBB...BB...",
            ".....BBBB...BBBB.....BBB..B....",
            "...BBEEBB.BBBBBBBBB..BBB.......",
            "..KBBEEBBBBBBBBDBBBB..BB.......",
            "..BBBBBBBBBBBDDDBBBBBBBB.......",
            "...BBBBBBDBBBDDDDBBBBBB........",
            "......LDDLLLBDDDDDBBB..........",
            "........DDLLLLDDDDBB...........",
            "........DD.LLLLDDDM............",
            ".......DDD...DDDDDD............",
            ".......DD....DDDD..............",
        ],
        .run2: [
            "...............................",
            "....................BBBB.......",
            "..................BBBBBBB......",
            ".................BBBBBBBBB.....",
            ".................BBBBBBBBB.....",
            ".................BBBBB...B.....",
            "........BB.......BBB...........",
            "........BB........BBB..........",
            ".....BBBB.........BBBB.........",
            "...BBEEBB.BBBBB....BBB.........",
            "..KBBEEBBBBBBBBBBB..BBB........",
            "..BBBBBBBBBBBBDBBBB.BBB........",
            "...BBBBBBDBBDDDDBBBBBBB........",
            "......LLDDLLDDDDBBBBBB.........",
            "........DDLLDDDDBBBBB..........",
            "........DDDLLDDDDBB............",
            ".........DD.LLDDDM.............",
            "........DD.DDDDD...............",
            "........DD.DDDD................",
        ],
        .run3: [
            "...............................",
            "..................BBBB.........",
            "..................BBBBBB.......",
            "...................BBBBB.......",
            "........BB..........BBBBB......",
            "........BB...........BBBB......",
            "....BBBB.............BBBB......",
            "..BBEEBB..BBB........BBBB......",
            ".KBBEEBBBBBBBBB.......BBB......",
            ".BBBBBBBBBBBBBBBBB....BBB......",
            "..BBBBBBDBBBBBDBBBB...BBB......",
            ".....LDDDLLBDDDBBBBB.BBB.......",
            ".......DDLLBDDDDBBBBBBB........",
            "......DD.LLBDDDDDBBBBB.........",
            ".....DDD..LLLDDDDBB............",
            ".....DD.....LLLDDD.............",
            "...............DDD.............",
            "..............DDD..............",
            ".............DDD...............",
        ],
        .run4: [
            ".........................BBBB..",
            ".......................BBBBBBB.",
            "......................BBBBBBBBB",
            "......................BBBBBB...",
            ".....................BBBBBB....",
            "....................BBBBBB.....",
            ".......BB...........BBBBBB.....",
            "......BBB...BBBBB..BBBBB.......",
            "...BBBB...BBBBBBBBBBBBB........",
            ".BBEEBB.BBBBBDBBBBBBB..........",
            "KBBEEBBBBBBDDDBBBB.............",
            "BBBBBBBBBBBDDDDBBB.............",
            ".BBBBBBDBBBDDDDDD..............",
            "....LDDLLLLLDDDDDD.............",
            "......DDLLLLLLDDDD.............",
            "......DD.LLL.....DD............",
            ".....DDD.........DD............",
            ".....DD........................",
            "...............................",
        ],
        .run5: [
            "...............................",
            "........................BBB....",
            "......................BBBBBBB..",
            ".....................BBBBBBBB..",
            "....................BBBBBBBBBB.",
            "....................BBBB...BBB.",
            "....................BBB......B.",
            ".......BB...........BBBB.......",
            ".......BB...BBBB.....BBB.......",
            "....BBBB...BBBBBBB...BBB.......",
            "..BBEEBB.BBBBBDBBBB.BBBB.......",
            ".KBBEEBBBBBBDDDBBBBBBBB........",
            ".BBBBBBBBBBBDDDDBBBBBB.........",
            "..BBBBBBDBBBDDDDDBBB...........",
            ".....LDDLLBBBDDDDDB............",
            ".......DDLLLLLDDDD.............",
            ".......DD.LLL.DDD..............",
            "......DDD....DDD...............",
            "......DD.....DDD...............",
        ],
    ]
    static let palette: [Character: UInt32] = ["B": 0xAF5E2D, "D": 0x8C4317, "L": 0xD6AF97, "M": 0xD1A488, "E": 0x363636, "K": 0x000000]

    var body: some View {
        let rows = Self.grids[frame] ?? Self.grids[.idleA]!
        let isRun = frame.rawValue.hasPrefix("run") && rows[0].count == Self.boxWide
        let w = boxed ? Self.boxWide : rows[0].count
        let h = boxed ? Self.boxTall : rows.count
        let dx = boxed && !isRun ? Self.boxX : 0, dy = boxed && !isRun ? Self.boxY : 0
        Canvas { ctx, _ in
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let hex = Self.palette[ch] else { continue }
                    let color = Color(red: Double((hex >> 16) & 0xFF) / 255,
                                      green: Double((hex >> 8) & 0xFF) / 255,
                                      blue: Double(hex & 0xFF) / 255)
                    let bx = x + dx
                    let fx = (facingRight ? CGFloat(w - 1 - bx) : CGFloat(bx)) * pixel
                    ctx.fill(Path(CGRect(x: fx, y: CGFloat(y + dy) * pixel, width: pixel, height: pixel)),
                             with: .color(color))
                }
            }
        }
        .frame(width: CGFloat(w) * pixel, height: CGFloat(h) * pixel)
        .accessibilityHidden(true)
    }
}
