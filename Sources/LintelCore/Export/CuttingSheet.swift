import CoreGraphics
import Foundation

/// The cutting list drawn to scale, for the saw.
public enum CuttingSheet {
    public static func pdf(_ t: Takeoff, fonts: Fonts = Fonts()) -> Data {
        let cut = t.cutting, r = t.setup.rules, margin = 40.0, right = 595 - margin
        let longest = max(1, cut.patterns.map(\.stock).max() ?? 1), left = margin + 78, k = (right - 46 - left) / longest

        func head(_ p: Paper) {
            let top = p.page.height
            p.pen.text("Cutting list", margin, top - 58, 22, font: fonts.display)
            p.pen.text("\(t.project), \(t.scope)", margin, top - 75, 9.5, color: Pen.soft, width: 360)
            p.pen.text(t.dateText, right, top - 58, 9.5, color: Pen.soft, right: true)
            p.pen.text("Frame \(Int(r.frameDepth)) x \(Int(r.frameFace)) mm", right, top - 75, 9.5, color: Pen.soft, right: true)
            p.pen.line(margin, top - 88, right, top - 88, 1.2, Pen.ink)
            p.y = top - 112
        }
        return Paper.make(title: "Cutting list, \(t.project)", fonts: fonts, margin: margin, draft: t.draftReason(.cutting),
                          foot: "Millimetres. Each piece loses \(OrderExport.plain(r.kerf)) to the saw\(r.endTrim > 0 ? ", and each bar \(OrderExport.plain(r.endTrim)) to squaring its end" : "").", head: head) { p in
            let pen = p.pen
            pen.text("\(cut.bars) bar\(cut.bars == 1 ? "" : "s")", margin, p.y, 13, font: fonts.display)
            pen.text("\(OrderExport.plain(cut.total / 1000)) m of timber, \(String(format: "%.1f", cut.waste * 100))% not used in a piece", margin + 90, p.y, 9.5, color: Pen.soft)
            p.y -= 30
            for c in cut.patterns {
                // A bar with its name, and which doors each piece is for.
                let doors = groups(c), lines = doors.flatMap { pen.wrap($0, 7.5, width: right - left) }
                p.need(46 + 10 * Double(lines.count))
                pen.text("\(c.count) x", margin, p.y - 13, 15, font: fonts.display)
                pen.text("\(OrderExport.plain(c.stock))", margin + 72, p.y - 9, 9.5, font: fonts.strong, right: true)
                pen.text(c.owned ? "in stock" : "to buy", margin + 72, p.y - 19, 7, color: Pen.soft, right: true)
                var x = left
                for piece in c.pieces {
                    let w = piece.length * k, isHead = piece.name == "head"
                    pen.box(CGRect(x: x, y: p.y - 22, width: max(1, w - 0.6), height: 22), isHead ? Pen.red.copy(alpha: 0.2)! : CGColor(gray: 0.86, alpha: 1))
                    pen.text(OrderExport.plain(piece.length), x + w / 2, p.y - 14, 8.5, font: fonts.strong, center: true, width: w - 2)
                    x += w + c.cuts[0].sawn / Double(max(1, c.pieces.count)) * k
                }
                pen.ctx.setStrokeColor(Pen.soft); pen.ctx.setLineWidth(0.6)
                pen.ctx.stroke(CGRect(x: left, y: p.y - 22, width: c.stock * k, height: 22))
                pen.text(OrderExport.plain(c.offcut), right, p.y - 14, 8.5, color: Pen.soft, right: true)
                p.y -= 33
                for l in lines { pen.text(l, left, p.y, 7.5, color: Pen.soft); p.y -= 10 }
                p.y -= 10
            }
            p.need(30)
            pen.box(CGRect(x: margin, y: p.y - 1, width: 12, height: 8), CGColor(gray: 0.86, alpha: 1)); pen.text("Posts", margin + 17, p.y, 8, color: Pen.soft)
            pen.box(CGRect(x: margin + 54, y: p.y - 1, width: 12, height: 8), Pen.red.copy(alpha: 0.2)!); pen.text("Heads", margin + 71, p.y, 8, color: Pen.soft)
            pen.text("Right-hand column: what is left of each bar", right, p.y, 8, color: Pen.soft, right: true)
            p.y -= 18
            OrderSheet.list(t.blocking(.cutting), p, fonts, "Settle these before cutting")
        }
    }

    /// "3 twice, 4" for doors 3, 3 and 4.
    private static func doors(_ ids: [Int]) -> String {
        Dictionary(grouping: ids, by: { $0 }).sorted { $0.key < $1.key }.map { $0.value.count == 1 ? "\($0.key)" : $0.value.count == 2 ? "\($0.key) twice" : "\($0.key) \($0.value.count) times" }.joined(separator: ", ")
    }

    /// "2150 posts, 3 in all, for D1 (3 twice), D2 (4)": every piece can be traced to its opening.
    static func groups(_ p: CutList.Pattern) -> [String] {
        let all = p.cuts.flatMap(\.pieces)
        var out: [String] = []
        for list in Dictionary(grouping: all, by: { "\($0.name)|\($0.length)" }).values.sorted(by: { ($0[0].length, $0[0].name) > ($1[0].length, $1[0].name) }) {
            let tags = Dictionary(grouping: list, by: { $0.tag ?? "no tag" }).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map { tag, l in
                "\(tag) (\(doors(l.compactMap(\.door))))"
            }
            out.append("\(OrderExport.plain(list[0].length)) \(list[0].name)\(list.count == 1 ? "" : "s"), \(list.count) in all, for \(tags.joined(separator: ", "))")
        }
        return out
    }
}
