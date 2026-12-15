import CoreGraphics

/// Shared vector artwork for the app icon, navigation and weekly review.
/// Coordinates use a top-left origin, including when drawing the .icns.
struct ClockArt {
    let context: CGContext
    private let ink = 0x21251e
    private let paper = 0xfff5d6
    private let gold = 0xffc34d
    private let orange = 0xe67840

    private func color(_ rgb: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    private func paint(_ fill: Int?, _ width: CGFloat, _ stroke: Int? = nil) {
        if let fill { context.setFillColor(color(fill)) }
        context.setStrokeColor(color(stroke ?? ink))
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.drawPath(using: fill == nil ? .stroke : width > 0 ? .fillStroke : .fill)
    }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: Int, _ width: CGFloat = 0) {
        context.addEllipse(in: CGRect(x: x, y: y, width: w, height: h))
        paint(fill, width)
    }
    private func start(_ x: CGFloat, _ y: CGFloat) { context.move(to: CGPoint(x:x, y:y)) }
    private func line(_ x: CGFloat, _ y: CGFloat) { context.addLine(to: CGPoint(x:x, y:y)) }
    private func bend(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) {
        context.addQuadCurve(to: CGPoint(x:a, y:b), control: CGPoint(x:x, y:y))
    }

    // The dial alone fits in a 100 × 100 square.
    func dial(wink: Bool = false, glasses: Bool = false) {
        context.saveGState()
        context.translateBy(x: 50, y: 53)
        context.rotate(by: -0.13)
        context.translateBy(x: -50, y: -53)
        for side in [1.0, -1.0] {
            context.saveGState()
            context.translateBy(x: 50, y: 0)
            context.scaleBy(x: side, y: 1)
            start(19,29); line(33,10); paint(nil, 4)
            oval(28,4,8,8,gold,2.5)
            start(15,10); bend(30,-5,42,12); bend(50,22,43,32)
            line(14,14); bend(12,12,15,10)
            paint(orange, 3)
            start(24,9); bend(32,7,36,12); paint(nil, 2.5, paper)
            context.restoreGState()
        }
        start(50,13); line(50,21); paint(nil, 4)
        start(45,13); line(55,13); paint(nil, 5)
        oval(6,16,86,81,orange,3)
        oval(11,16,84,81,gold,3)
        oval(18,23,70,67,paper,2.5)
        for i in 0..<12 {
            context.saveGState()
            context.translateBy(x:53,y:56.5)
            context.rotate(by: CGFloat(i) * .pi / 6)
            start(0,-29); line(0, i.isMultiple(of:3) ? -25 : -27)
            paint(nil, i.isMultiple(of:3) ? 2.4 : 1.6)
            context.restoreGState()
        }
        // The hands double as eyebrows.
        start(42,39); line(53,46); line(67,36); paint(nil,3.3)
        oval(50,43,6,6,ink)
        oval(32,62,10,5,0xffad83)
        oval(65,62,10,5,0xffad83)
        if glasses {
            oval(33,49,18,16,paper,2.4)
            oval(56,49,18,16,paper,2.4)
            start(51,56); bend(53,54,56,56); paint(nil,2)
        }
        oval(40.5,52,5.5,10,ink)
        if wink {
            start(61,58); bend(66,51,69,58); paint(nil, 2.7)
        } else {
            oval(62,52,5.5,10,ink)
        }
        start(46,68); bend(53,76,61,67); paint(nil,2.7)
        context.restoreGState()
    }

    // Full character bounds are 160 × 148.
    func runner(wink: Bool, glasses: Bool) {
        oval(29,136,106,6,0x122d23)
        // The trailing leg and high-top.
        start(72,90); bend(61,124,36,114); paint(nil,7)
        start(43,108); line(38,122); line(30,120); line(35,105); line(43,108)
        paint(paper,2.5)
        start(35,106); line(30,122); bend(21,126,21,111); bend(21,102,27,95)
        bend(34,87,39,93); bend(44,99,35,106)
        paint(orange,2.7)
        start(27,119); bend(22,108,34,93); paint(nil,2.6,paper)
        // Leading leg, sock and sneaker.
        start(88,94); bend(115,86,112,118); paint(nil,7)
        start(105,113); line(119,111); line(120,120); line(106,122); line(105,113)
        paint(paper,2.5)
        start(104,120); line(120,117); bend(132,102,140,112); bend(145,116,143,123)
        line(106,132); line(104,120)
        paint(orange,2.7)
        start(105,128); line(143,119); line(144,124); line(106,133); line(105,128)
        paint(paper,2.3)
        start(121,116); line(124,119); start(126,112); line(129,115); paint(nil,2,paper)

        start(45,64); bend(22,55,15,81); paint(nil,5.5)
        start(11,75); bend(0,80,7,91); bend(9,97,15,94); bend(22,97,23,90)
        bend(33,92,24,81); line(23,77); line(11,75)
        paint(paper,2.6)
        start(13,88); line(15,94); start(19,85); bend(19,90,23,90); paint(nil,1.7)
        start(115,66); bend(141,76,143,49); paint(nil,5.5)
        start(136,52); bend(125,48,126,40); bend(126,35,133,40)
        bend(127,22,135,25); line(140,35); bend(140,15,147,22)
        line(147,35); bend(155,23,157,34); bend(157,44,149,52); line(136,52)
        paint(paper,2.6)
        start(133,40); bend(142,39,141,46); paint(nil,2)
        start(136,50); line(149,51); bend(152,57,147,58); line(136,57); bend(132,54,136,50)
        paint(paper,2.4)
        context.saveGState()
        context.translateBy(x: 26,y: 7)
        dial(wink: wink, glasses: glasses)
        context.restoreGState()
    }
}
