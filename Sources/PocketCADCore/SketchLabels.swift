/// Finds places for the numbers and signs of constraints, so that they cover neither the sketch nor each other. Everything
/// is in screen positions. Where there is no free place, the one that covers least is taken.
struct LabelLayout {
    /// One way to show a constraint: thin lines, of which the first is the dimension line, and a text.
    struct Option {
        var lines: [(Vec2, Vec2)] = []
        let at: Vec2
        /// It runs across the sketch.
        var isInside = false
    }

    private struct Box {
        let low: Vec2
        let high: Vec2

        init(_ text: String, _ at: Vec2) {
            // A little more than the letters need at the size at which the app writes them.
            let half = Vec2(Double(text.count) * 4.5 + 4, 9)
            low = at - half
            high = at + half
        }

        func holds(_ p: Vec2) -> Bool { p.x > low.x && p.x < high.x && p.y > low.y && p.y < high.y }

        func touches(_ other: Box) -> Bool {
            low.x < other.high.x && other.low.x < high.x && low.y < other.high.y && other.low.y < high.y
        }

        /// Cuts the line off at each side of the box and looks whether anything is left.
        func touches(_ a: Vec2, _ b: Vec2) -> Bool {
            var from = 0.0, to = 1.0
            let d = b - a
            for (start, step, low, high) in [(a.x, d.x, low.x, high.x), (a.y, d.y, low.y, high.y)] {
                if step == 0 {
                    if start <= low || start >= high { return false }
                    continue
                }
                let s = (low - start) / step, t = (high - start) / step
                from = max(from, min(s, t))
                to = min(to, max(s, t))
            }
            return from < to
        }
    }

    private let curves: [(Vec2, Vec2)]
    private let dots: [Vec2]
    private let viewSize: Vec2
    private var boxes: [Box] = []
    private var lines: [(Vec2, Vec2)] = []
    /// The middle of the sketch. Dimensions go away from it.
    let middle: Vec2
    /// A drawing with very many curves gets the first place for each, so that it can still be moved smoothly.
    private let isSimple: Bool

    init(curves: [(Vec2, Vec2)], dots: [Vec2], viewSize: Vec2, count: Int) {
        self.curves = curves
        self.dots = dots
        self.viewSize = viewSize
        isSimple = curves.count * count > 100_000
        var low = Vec2(.infinity, .infinity), high = Vec2(-.infinity, -.infinity)
        for p in curves.flatMap({ [$0.0, $0.1] }) + dots {
            low = Vec2(min(low.x, p.x), min(low.y, p.y))
            high = Vec2(max(high.x, p.x), max(high.y, p.y))
        }
        middle = low.x <= high.x ? (low + high) / 2 : viewSize / 2
    }

    /// Takes the best of the options. The first one wins when several are as good.
    mutating func place(_ text: String, _ options: [Option]) -> Option? {
        guard var best = options.first else { return nil }
        if !isSimple {
            var least = Int.max
            for option in options {
                let cost = cost(text, option)
                if cost < least { (best, least) = (option, cost) }
                if cost == 0 { break }
            }
        }
        boxes.append(Box(text, best.at))
        lines += best.lines
        return best
    }

    private func cost(_ text: String, _ option: Option) -> Int {
        let box = Box(text, option.at)
        var cost = option.isInside ? 4 : 0
        if box.low.x < 0 || box.low.y < 0 || box.high.x > viewSize.x || box.high.y > viewSize.y { cost += 6 }
        cost += 8 * boxes.count { $0.touches(box) }
        cost += 4 * min(2, curves.count { box.touches($0.0, $0.1) })
        cost += 4 * dots.count { box.holds($0) }
        cost += 3 * lines.count { box.touches($0.0, $0.1) }
        for line in option.lines { cost += 3 * boxes.count { $0.touches(line.0, line.1) } }
        if let line = option.lines.first {
            cost += 5 * lines.count { LabelLayout.runAlong(line, $0) }
            cost += 3 * min(2, curves.count { LabelLayout.runAlong(line, $0) })
        }
        return cost
    }

    /// Two lines in nearly the same direction, beside each other and so close that they look like one.
    private static func runAlong(_ one: (Vec2, Vec2), _ two: (Vec2, Vec2)) -> Bool {
        let d = one.1 - one.0, e = two.1 - two.0
        let size = length(d), other = length(e)
        guard size > 1, other > 1, abs(d.x * e.y - d.y * e.x) < 0.1 * size * other else { return false }
        func along(_ p: Vec2) -> Double { ((p.x - one.0.x) * d.x + (p.y - one.0.y) * d.y) / size }
        let s = along(two.0), t = along(two.1)
        guard min(max(s, t), size) - max(min(s, t), 0) > 2 else { return false }
        let w = (two.0 + two.1) / 2 - one.0
        return abs(d.x * w.y - d.y * w.x) / size < 12
    }

    // MARK: Options

    /// A dimension line beside two points, moved out by `across` and further in steps. All places on the side away from the
    /// middle come first, because a dimension line inside runs across the sketch. `a` and `b` are the ends when it is not moved.
    func beside(_ a: Vec2, _ b: Vec2, from p: Vec2, _ q: Vec2, across: Vec2) -> [Option] {
        let isOutward = { () -> Bool in
            let w = (a + b) / 2 - middle
            return w.x * across.x + w.y * across.y >= 0
        }()
        // A number that is larger than its line goes past the end that is nearer to the middle. At the other end the lines of
        // longer dimensions begin.
        var text = (a + b) / 2
        let size = length(b - a)
        if size > 0, size < 24 {
            let isLast = length(b - middle) < length(a - middle)
            let end = isLast ? b : a
            text = end + (isLast ? b - a : a - b) / size * 12
        }
        return [isOutward ? 1.0 : -1, isOutward ? -1.0 : 1].flatMap { side in
            (0..<7).map { k in
                let move = across * (side * (26 + 22 * Double(k)))
                return Option(lines: [(a + move, b + move), (p, a + move), (q, b + move)], at: text + move, isInside: side > 0 ? !isOutward : isOutward)
            }
        }
    }

    /// Texts around a place, the nearest first.
    static func around(_ p: Vec2) -> [Option] {
        (0..<5).flatMap { k in
            [(1.0, 1.0), (-1, 1), (1, -1), (-1, -1)].map { x, y in Option(at: p + Vec2(x * (14 + 16 * Double(k)), y * 15)) }
        }
    }

    /// Texts on both sides of a line from `a` to `b`, and past its end.
    static func along(_ a: Vec2, _ b: Vec2) -> [Option] {
        let d = b - a
        let size = max(length(d), 1e-9)
        let unit = d / size
        // Far enough beside the line for a text that is wider than high.
        let across = Vec2(-unit.y * 26, unit.x * 14)
        var out: [Option] = []
        for t in [0.6, 0.4, 0.8, 0.2] {
            for side in [-1.0, 1] { out.append(Option(lines: [(a, b)], at: a + d * t + across * side)) }
        }
        for past in [20.0, 36, 52] { out.append(Option(lines: [(a, b)], at: b + unit * past)) }
        for past in [20.0, 36] { out.append(Option(lines: [(a, b)], at: a - unit * past)) }
        return out
    }
}
