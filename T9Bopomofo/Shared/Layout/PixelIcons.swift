import UIKit

/// Crisp nearest-neighbor bitmap pixel icons and background pattern for the Y2K pixel theme.
enum PixelIcons {
    /// Retro backspace tag with an `x` inside (15x11).
    static let backspace: UIImage = renderMask([
        ".....##########",
        "....#.........#",
        "...#..#.....#.#",
        "..#....#...#..#",
        ".#......#.#...#",
        "#........#....#",
        ".#......#.#...#",
        "..#....#...#..#",
        "...#..#.....#.#",
        "....#.........#",
        ".....##########",
    ], pixelSize: 1.8)

    /// Bent return arrow `↵` (13x11).
    static let returnArrow: UIImage = renderMask([
        "...........##",
        "...........##",
        "...........##",
        "...#.......##",
        "..##.......##",
        ".############",
        "#############",
        ".##..........",
        "..##.........",
        "...#.........",
        ".............",
    ], pixelSize: 1.8)

    /// Hollow shift arrow `⇧` (11x11).
    static let shift: UIImage = renderMask([
        ".....#.....",
        "....#.#....",
        "...#...#...",
        "..#.....#..",
        ".#.......#.",
        "###.....###",
        "..#.....#..",
        "..#.....#..",
        "..#.....#..",
        "..#######..",
        "...........",
    ], pixelSize: 1.8)

    /// Filled caps-lock arrow with base bar `⇪` (11x11).
    static let capsLock: UIImage = renderMask([
        ".....#.....",
        "....###....",
        "...#####...",
        "..#######..",
        ".#########.",
        "###########",
        "..#######..",
        "..#######..",
        "...........",
        "..#######..",
        "..#######..",
    ], pixelSize: 1.8)

    /// Cute retro pixel smiley `☺` (13x13).
    static let smiley: UIImage = renderMask([
        "...#######...",
        "..#.......#..",
        ".#.........#.",
        "#...#...#...#",
        "#...#...#...#",
        "#...........#",
        "#...........#",
        "#..#.....#..#",
        "#...#...#...#",
        "#....###....#",
        ".#.........#.",
        "..#.......#..",
        "...#######...",
    ], pixelSize: 1.6)

    /// Tiny pink Y2K pixel heart with a white sparkle highlight (9x8), always original colors.
    static let heart: UIImage = renderColor([
        ".##...##.",
        "#w##.##p#",
        "#w#####p#",
        "#ffffffp#",
        ".##ppp##.",
        "..#ppp#..",
        "...#p#...",
        "....#....",
    ], palette: [
        "#": UIColor(red: 0.72, green: 0.25, blue: 0.56, alpha: 1), // plum outline
        "p": UIColor(red: 0.96, green: 0.36, blue: 0.67, alpha: 1), // bubblegum pink
        "w": UIColor(red: 1.00, green: 0.78, blue: 0.90, alpha: 1), // light pink highlight
        "f": UIColor(red: 0.99, green: 0.56, blue: 0.79, alpha: 1), // mid pink fill
    ], pixelSize: 2.0)

    /// 4x4 subtle pastel lavender pixel dither pattern for the keyboard chassis background.
    static let ditherPattern: UIImage = {
        let size = CGSize(width: 4, height: 4)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let base = UIColor(red: 0.902, green: 0.835, blue: 0.973, alpha: 1) // #E6D5F8
        let dot  = UIColor(red: 0.871, green: 0.788, blue: 0.961, alpha: 1) // #DEC9F5
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .none
            cg.setFillColor(base.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
            cg.setFillColor(dot.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            cg.fill(CGRect(x: 2, y: 2, width: 1, height: 1))
        }
    }()

    private static func renderMask(_ rows: [String], pixelSize: CGFloat) -> UIImage {
        let h = rows.count
        let w = rows.first?.count ?? 1
        let size = CGSize(width: CGFloat(w) * pixelSize, height: CGFloat(h) * pixelSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0 // screen scale
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .none
            cg.setShouldAntialias(false)
            cg.setFillColor(UIColor.black.cgColor)
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() where ch == "#" {
                    cg.fill(CGRect(
                        x: CGFloat(x) * pixelSize,
                        y: CGFloat(y) * pixelSize,
                        width: pixelSize,
                        height: pixelSize
                    ))
                }
            }
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    private static func renderColor(_ rows: [String], palette: [Character: UIColor], pixelSize: CGFloat) -> UIImage {
        let h = rows.count
        let w = rows.first?.count ?? 1
        let size = CGSize(width: CGFloat(w) * pixelSize, height: CGFloat(h) * pixelSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .none
            cg.setShouldAntialias(false)
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let color = palette[ch] else { continue }
                    cg.setFillColor(color.cgColor)
                    cg.fill(CGRect(
                        x: CGFloat(x) * pixelSize,
                        y: CGFloat(y) * pixelSize,
                        width: pixelSize,
                        height: pixelSize
                    ))
                }
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}
