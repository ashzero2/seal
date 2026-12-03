import ShuinCore

// LineSyntax as a flat Int32 array for Kotlin (decoded by app.shuin.editor.LineSyntaxDecoder).
// Layout, all offsets UTF-16 into the line, flags 0/1:
//   block:  0 paragraph | 1 title | 2 heading level hashes0 hashes1 marker0 marker1 revealed
//           | 3 quote depth prefix0 prefix1 revealed
//           | 4 list kind(0 bullet,1 ordered,2 task,3 done) level indent0 indent1 marker0 marker1
//               after0 after1 box0 box1 (-1 -1 without a box) contentStart
//           | 5 rule revealed | 6 code position(1..3) isFence revealed
//           | 7 table kind revealed n (pipeKind(0 leading,1 separator,2 closing) at cellStart){n}
//   then:   n, and n inlines:
//           0 escape at revealed | 1 code s e markerLength revealed | 2 image s e alt0 alt1 revealed
//           | 3 link s e label0 label1 revealed | 4 autolink s e revealed | 5 bareURL s e
//           | 6 strike s e revealed | 7 highlight s e revealed | 8 emphasis open0 open1 close0 close1 strong revealed
//           | 9 tag s e closingHash revealed
// URLs are not sent: the Android editor doesn't open links yet.
enum LineSyntaxCode {
    static func encode(_ s: LineSyntax) -> [Int32] {
        var out: [Int] = []
        func flag(_ b: Bool) -> Int { b ? 1 : 0 }
        func r(_ x: Range<Int>) { out += [x.lowerBound, x.upperBound] }

        switch s.block {
        case .paragraph: out.append(0)
        case .title: out.append(1)
        case .heading(let level, let hashes, let marker, let revealed):
            out += [2, level]; r(hashes); r(marker); out.append(flag(revealed))
        case .quote(let depth, let prefix, let revealed):
            out += [3, depth]; r(prefix); out.append(flag(revealed))
        case .listItem(let item):
            let kind: Int
            switch item.marker {
            case .bullet: kind = 0
            case .ordered: kind = 1
            case .task(let checked): kind = checked ? 3 : 2
            }
            out += [4, kind, item.level]
            r(item.indent); r(item.markerRange); r(item.afterMarker)
            if let box = item.box { r(box) } else { out += [-1, -1] }
            out.append(item.contentStart)
        case .rule(let revealed): out += [5, flag(revealed)]
        case .code(let position, let isFence, let revealed):
            out += [6, position.rawValue, flag(isFence), flag(revealed)]
        case .tableRow(let kind, let pipes, let revealed):
            out += [7, kind.rawValue, flag(revealed), pipes.count]
            for pipe in pipes {
                switch pipe {
                case .leading(let at): out += [0, at, 0]
                case .separator(let at, let cellStart): out += [1, at, cellStart]
                case .closing(let at): out += [2, at, 0]
                }
            }
        }

        out.append(s.inlines.count)
        for inline in s.inlines {
            switch inline {
            case .escape(let at, let revealed): out += [0, at, flag(revealed)]
            case .code(let x, let n, let revealed): out.append(1); r(x); out += [n, flag(revealed)]
            case .image(let x, let alt, _, let revealed): out.append(2); r(x); r(alt); out.append(flag(revealed))
            case .link(let x, let label, _, let revealed): out.append(3); r(x); r(label); out.append(flag(revealed))
            case .autolink(let x, _, let revealed): out.append(4); r(x); out.append(flag(revealed))
            case .bareURL(let x, _): out.append(5); r(x)
            case .strike(let x, let revealed): out.append(6); r(x); out.append(flag(revealed))
            case .highlight(let x, let revealed): out.append(7); r(x); out.append(flag(revealed))
            case .emphasis(let open, let close, let strong, let revealed):
                out.append(8); r(open); r(close); out += [flag(strong), flag(revealed)]
            case .tag(let x, let closingHash, let revealed):
                out.append(9); r(x); out += [flag(closingHash), flag(revealed)]
            }
        }
        return out.map { Int32($0) }
    }
}
