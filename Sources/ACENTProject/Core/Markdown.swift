import Foundation

package struct MarkdownTable: Equatable {

    package init(alignments: [Alignment], header: [AttributedString], rows: [[AttributedString]]) {
        self.alignments = alignments

        self.header = header

        self.rows = rows

    }

    package enum Alignment: Equatable { case leading, center, trailing }

    package var alignments: [Alignment]
    package var header: [AttributedString]
    package var rows: [[AttributedString]]
}

package struct MarkdownListItem: Equatable {

    package init(number: Int?, checked: Bool?, blocks: [MarkdownBlock]) {
        self.number = number

        self.checked = checked

        self.blocks = blocks

    }

    package var number: Int?
    package var checked: Bool?
    package var blocks: [MarkdownBlock]
}

package enum MarkdownBlock: Equatable {
    case paragraph(AttributedString)
    case heading(Int, AttributedString)
    case list(ordered: Bool, items: [MarkdownListItem])
    case quote([MarkdownBlock])
    case code(language: String?, text: String)
    case table(MarkdownTable)
    case rule
    case details(summary: AttributedString, open: Bool, blocks: [MarkdownBlock])

    package static func parse(_ text: String, repository: String? = nil) -> [MarkdownBlock] {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            let plain = AttributedString(text.trimmingCharacters(in: .whitespacesAndNewlines))
            return plain.characters.isEmpty ? [] : [.paragraph(plain)]
        }
        let root = MarkdownNode(nil)
        for run in parsed.runs {
            var node = root
            for component in (run.presentationIntent?.components ?? []).reversed() {
                if let last = node.children.last, last.identity == component.identity {
                    node = last
                } else {
                    let child = MarkdownNode(component)
                    node.children.append(child)
                    node = child
                }
            }
            let piece = AttributedString(parsed[run.range])
            if run.inlinePresentationIntent?.contains(.blockHTML) == true {
                if let last = node.children.last, last.html {
                    last.text += piece
                } else {
                    let child = MarkdownNode(nil, html: true)
                    child.text = piece
                    node.children.append(child)
                }
            } else {
                node.text += piece
            }
        }
        return root.content(repository: repository)
    }
}

private final class MarkdownNode {
    package let kind: PresentationIntent.Kind?
    package let identity: Int?
    package let html: Bool
    package var children: [MarkdownNode] = []
    package var text = AttributedString()

    package init(_ component: PresentationIntent.IntentType?, html: Bool = false) {
        kind = component?.kind
        identity = component?.identity
        self.html = html
    }

    package func content(repository: String? = nil) -> [MarkdownBlock] {
        var folder = MarkdownFolder(repository: repository)
        folder.emit(MarkdownInline.paragraph(text, repository: repository))
        for child in children {
            if child.html {
                folder.html(String(child.text.characters))
            } else {
                folder.emit(child.blocks(repository: repository))
            }
        }
        return folder.finish()
    }

    private func blocks(repository: String? = nil) -> [MarkdownBlock] {
        switch kind {
        case .paragraph?:
            return MarkdownInline.paragraph(text, repository: repository)
        case .header(let level)?:
            let line = MarkdownInline.convert(text, repository: repository)
            return line.characters.isEmpty ? [] : [.heading(level, line)]
        case .orderedList?:
            return [.list(ordered: true, items: children.filter { !$0.html }.map { $0.item(ordered: true, repository: repository) })]
        case .unorderedList?:
            return [.list(ordered: false, items: children.filter { !$0.html }.map { $0.item(ordered: false, repository: repository) })]
        case .blockQuote?:
            let inner = content(repository: repository)
            return inner.isEmpty ? [] : [.quote(inner)]
        case .codeBlock(let language)?:
            var code = String(text.characters)
            if code.hasSuffix("\n") { code.removeLast() }
            return [.code(language: language, text: code)]
        case .thematicBreak?:
            return [.rule]
        case .table(let columns)?:
            return [.table(table(columns, repository: repository))]
        default:
            return content(repository: repository)
        }
    }

    private func item(ordered: Bool, repository: String? = nil) -> MarkdownListItem {
        var inner = content(repository: repository)
        var checked: Bool?
        if case .paragraph(let first)? = inner.first, let task = MarkdownInline.task(first) {
            checked = task.checked
            if task.rest.characters.isEmpty {
                inner.removeFirst()
            } else {
                inner[0] = .paragraph(task.rest)
            }
        }
        var number: Int?
        if ordered, case .listItem(let ordinal)? = kind { number = ordinal }
        return MarkdownListItem(number: number, checked: checked, blocks: inner)
    }

    private func table(_ columns: [PresentationIntent.TableColumn], repository: String? = nil) -> MarkdownTable {
        let width = columns.count
        let empty = Array(repeating: AttributedString(), count: width)
        func cells(_ row: MarkdownNode) -> [AttributedString] {
            var line = empty
            for cell in row.children {
                if case .tableCell(let column)? = cell.kind, line.indices.contains(column) {
                    line[column] = MarkdownInline.convert(cell.text, repository: repository)
                }
            }
            return line
        }
        var header = empty
        var body: [Int: [AttributedString]] = [:]
        for row in children {
            switch row.kind {
            case .tableHeaderRow?: header = cells(row)
            case .tableRow(let index)?: body[index] = cells(row)
            default: break
            }
        }
        var rows: [[AttributedString]] = []
        if let first = body.keys.min(), let last = body.keys.max() {
            rows = (first...last).map { body[$0] ?? empty }
        }
        let alignments = columns.map { column -> MarkdownTable.Alignment in
            switch column.alignment {
            case .center: return .center
            case .right: return .trailing
            default: return .leading
            }
        }
        return MarkdownTable(alignments: alignments, header: header, rows: rows)
    }
}

private struct MarkdownFolder {
    package let repository: String?
    private var output: [MarkdownBlock] = []
    private var sections: [(summary: AttributedString, open: Bool, blocks: [MarkdownBlock])] = []
    private var line = AttributedString()
    private var summary: AttributedString?
    private var styles = MarkdownStyles()

    package init(repository: String? = nil) {
        self.repository = repository
    }

    package mutating func emit(_ blocks: [MarkdownBlock]) {
        guard !blocks.isEmpty else { return }
        flush()
        blocks.forEach { append($0) }
    }

    package mutating func html(_ source: String) {
        for token in MarkdownHTML.tokens(source) {
            switch token {
            case .open("details", let attributes):
                flush()
                sections.append((AttributedString(), attributes["open"] != nil, []))
            case .close("details"):
                flush()
                if let section = sections.popLast() { append(.details(summary: section.summary, open: section.open, blocks: section.blocks)) }
            case .open("summary", _):
                flush()
                summary = AttributedString()
            case .close("summary"):
                if let text = summary.map(MarkdownInline.trimmed) {
                    if sections.isEmpty {
                        if !text.characters.isEmpty { append(.paragraph(text)) }
                    } else {
                        sections[sections.count - 1].summary = text
                    }
                }
                summary = nil
            case .open("br", _):
                write(AttributedString("\n"))
            case .open("hr", _):
                flush()
                append(.rule)
            case .open("img", let attributes):
                if let image = MarkdownInline.image(attributes) { write(image) }
            case .open(let name, let attributes):
                if MarkdownHTML.blockTags.contains(name) { flush() } else { styles.push(name, attributes) }
            case .close(let name):
                if MarkdownHTML.blockTags.contains(name) { flush() } else { styles.pop(name) }
            case .text(let text):
                writeText(text)
            }
        }
    }

    package mutating func finish() -> [MarkdownBlock] {
        flush()
        if let text = summary.map(MarkdownInline.trimmed), !text.characters.isEmpty { append(.paragraph(text)) }
        summary = nil
        while let section = sections.popLast() { append(.details(summary: section.summary, open: section.open, blocks: section.blocks)) }
        return output
    }

    private mutating func writeText(_ raw: String) {
        var text = ""
        var space = false
        for character in raw {
            if character.isWhitespace && character != "\u{00A0}" {
                space = true
            } else {
                if space { text.append(" ") }
                space = false
                text.append(character)
            }
        }
        if space { text.append(" ") }
        let target = summary ?? line
        if target.characters.isEmpty || target.characters.last == "\n", text.hasPrefix(" ") { text.removeFirst() }
        guard !text.isEmpty else { return }
        var piece = AttributedString(text)
        styles.apply(&piece)
        write(MarkdownInline.linkReferences(piece, repository: repository))
    }

    private mutating func write(_ piece: AttributedString) {
        if summary != nil {
            summary?.append(piece)
        } else {
            line.append(piece)
        }
    }

    private mutating func flush() {
        let text = MarkdownInline.trimmed(line)
        line = AttributedString()
        if !text.characters.isEmpty { append(.paragraph(text)) }
    }

    private mutating func append(_ block: MarkdownBlock) {
        if sections.isEmpty {
            output.append(block)
        } else {
            sections[sections.count - 1].blocks.append(block)
        }
    }
}

private enum MarkdownInline {
    package static func paragraph(_ source: AttributedString, repository: String? = nil) -> [MarkdownBlock] {
        let text = convert(source, repository: repository)
        return text.characters.isEmpty ? [] : [.paragraph(text)]
    }

    package static func convert(_ source: AttributedString, repository: String? = nil) -> AttributedString {
        var styles = MarkdownStyles()
        var result = AttributedString()
        for run in source.runs {
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.softBreak) {
                result.append(AttributedString("\n"))
                continue
            }
            if intent.contains(.inlineHTML) {
                for token in MarkdownHTML.tokens(String(source[run.range].characters)) {
                    switch token {
                    case .open("br", _):
                        result.append(AttributedString("\n"))
                    case .open("img", let attributes):
                        if let image = image(attributes) { result.append(image) }
                    case .open(let name, let attributes):
                        styles.push(name, attributes)
                    case .close(let name):
                        styles.pop(name)
                    case .text(let text):
                        var piece = AttributedString(text)
                        styles.apply(&piece)
                        result.append(piece)
                    }
                }
                continue
            }
            var piece = AttributedString(source[run.range])
            piece.presentationIntent = nil
            if let url = run.imageURL, let image = image(alt: String(piece.characters), url: url) {
                piece = image
                piece.inlinePresentationIntent = run.inlinePresentationIntent
            }
            styles.apply(&piece)
            result.append(linkReferences(piece, repository: repository))
        }
        return trimmed(result)
    }

    /// 평문 실행(코드·기존 링크·이미지가 아닌 것)에서 `#번호`, `owner/repo#번호`, `@계정`을 링크로 바꾼다.
    /// 링크는 GitHub 주소로 만들며, 현재 렌더러의 `openURL` 환경이 브라우저에서 연다.
    package static func linkReferences(_ piece: AttributedString, repository: String? = nil) -> AttributedString {
        let intent = piece.inlinePresentationIntent ?? []
        guard piece.link == nil, piece.imageURL == nil, !intent.contains(.code) else { return piece }
        let text = String(piece.characters)
        guard !text.isEmpty else { return piece }
        var result = AttributedString()
        var cursor = text.startIndex
        for match in references(in: text, repository: repository) {
            if match.range.lowerBound > cursor {
                result.append(segment(text[cursor..<match.range.lowerBound], intent: intent))
            }
            var linked = segment(text[match.range], intent: intent)
            linked.link = match.url
            result.append(linked)
            cursor = match.range.upperBound
        }
        if cursor < text.endIndex { result.append(segment(text[cursor...], intent: intent)) }
        return result.characters.isEmpty ? piece : result
    }

    private static func segment(_ text: Substring, intent: InlinePresentationIntent) -> AttributedString {
        var piece = AttributedString(text)
        if !intent.isEmpty { piece.inlinePresentationIntent = intent }
        return piece
    }

    private struct Reference: Equatable {
        package let range: Range<String.Index>
        package let url: URL
    }

    private static func references(in text: String, repository: String?) -> [Reference] {
        var found: [Reference] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "#", let match = numberReference(in: text, at: index, repository: repository) {
                found.append(match)
                index = match.range.upperBound
            } else if character == "@", let match = mentionReference(in: text, at: index) {
                found.append(match)
                index = match.range.upperBound
            } else if isNameStart(character), let match = qualifiedReference(in: text, at: index) {
                found.append(match)
                index = match.range.upperBound
            } else {
                index = text.index(after: index)
            }
        }
        return found
    }

    private static func blockedPreceded(_ text: String, at index: String.Index) -> Bool {
        guard index > text.startIndex else { return false }
        let previous = text[text.index(before: index)]
        return previous.isLetter || previous.isNumber || "_-.@".contains(previous)
    }

    private static func numberReference(in text: String, at start: String.Index, repository: String?) -> Reference? {
        guard let repository, !blockedPreceded(text, at: start) else { return nil }
        let digitsStart = text.index(after: start)
        guard digitsStart < text.endIndex, text[digitsStart].isNumber else { return nil }
        var end = digitsStart
        while end < text.endIndex, text[end].isNumber { end = text.index(after: end) }
        guard let url = URL(string: "https://github.com/\(repository)/issues/\(text[digitsStart..<end])") else { return nil }
        return Reference(range: start..<end, url: url)
    }

    private static func qualifiedReference(in text: String, at start: String.Index) -> Reference? {
        guard !blockedPreceded(text, at: start) else { return nil }
        var cursor = start
        guard let owner = scanName(in: text, from: &cursor) else { return nil }
        guard cursor < text.endIndex, text[cursor] == "/" else { return nil }
        cursor = text.index(after: cursor)
        guard let repo = scanName(in: text, from: &cursor) else { return nil }
        guard cursor < text.endIndex, text[cursor] == "#" else { return nil }
        cursor = text.index(after: cursor)
        guard cursor < text.endIndex, text[cursor].isNumber else { return nil }
        let digitsStart = cursor
        while cursor < text.endIndex, text[cursor].isNumber { cursor = text.index(after: cursor) }
        guard let url = URL(string: "https://github.com/\(owner)/\(repo)/issues/\(text[digitsStart..<cursor])") else { return nil }
        return Reference(range: start..<cursor, url: url)
    }

    private static func mentionReference(in text: String, at start: String.Index) -> Reference? {
        guard !blockedPreceded(text, at: start) else { return nil }
        var cursor = text.index(after: start)
        guard cursor < text.endIndex, text[cursor].isLetter || text[cursor].isNumber else { return nil }
        let nameStart = cursor
        while cursor < text.endIndex, text[cursor].isLetter || text[cursor].isNumber || text[cursor] == "-" {
            cursor = text.index(after: cursor)
        }
        var end = cursor
        while end > nameStart, text[text.index(before: end)] == "-" { end = text.index(before: end) }
        let name = text[nameStart..<end]
        guard !name.isEmpty, name.count <= 39, let url = URL(string: "https://github.com/\(name)") else { return nil }
        return Reference(range: start..<end, url: url)
    }

    private static func scanName(in text: String, from cursor: inout String.Index) -> String? {
        let start = cursor
        while cursor < text.endIndex, text[cursor].isLetter || text[cursor].isNumber || "_-." .contains(text[cursor]) {
            cursor = text.index(after: cursor)
        }
        return cursor > start ? String(text[start..<cursor]) : nil
    }

    private static func isNameStart(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    package static func task(_ text: AttributedString) -> (checked: Bool, rest: AttributedString)? {
        let head = Array(text.characters.prefix(4))
        guard head.count >= 3, head[0] == "[", head[2] == "]", head.count == 3 || head[3].isWhitespace else { return nil }
        let checked: Bool
        switch head[1] {
        case " ": checked = false
        case "x", "X": checked = true
        default: return nil
        }
        var rest = text
        rest.characters.removeFirst(head.count)
        return (checked, trimmed(rest))
    }

    package static func image(_ attributes: [String: String]) -> AttributedString? {
        image(alt: attributes["alt"] ?? "", url: attributes["src"].flatMap { URL(string: $0) })
    }

    package static func image(alt: String, url: URL?) -> AttributedString? {
        let name = alt.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url else { return name.isEmpty ? nil : AttributedString(name) }
        let label = name.isEmpty ? (url.lastPathComponent.isEmpty ? url.absoluteString : url.lastPathComponent) : name
        var piece = AttributedString(label)
        piece.imageURL = url
        piece.link = url
        return piece
    }

    package static func trimmed(_ text: AttributedString) -> AttributedString {
        var text = text
        while let first = text.characters.first, first.isWhitespace { text.characters.removeFirst() }
        while let last = text.characters.last, last.isWhitespace { text.characters.removeLast() }
        return text
    }
}

private struct MarkdownStyles {
    private var stack: [(name: String, intent: InlinePresentationIntent, link: URL?)] = []

    package mutating func push(_ name: String, _ attributes: [String: String]) {
        switch name {
        case "b", "strong": stack.append((name, .stronglyEmphasized, nil))
        case "i", "em": stack.append((name, .emphasized, nil))
        case "code", "kbd", "samp", "tt": stack.append((name, .code, nil))
        case "del", "s", "strike": stack.append((name, .strikethrough, nil))
        case "a": stack.append((name, [], attributes["href"].flatMap { URL(string: $0) }))
        default: break
        }
    }

    package mutating func pop(_ name: String) {
        if let index = stack.lastIndex(where: { $0.name == name }) { stack.remove(at: index) }
    }

    package func apply(_ piece: inout AttributedString) {
        guard !stack.isEmpty else { return }
        let extra = stack.reduce(into: InlinePresentationIntent()) { $0.formUnion($1.intent) }
        if !extra.isEmpty { piece.inlinePresentationIntent = (piece.inlinePresentationIntent ?? []).union(extra) }
        if let link = stack.last(where: { $0.link != nil })?.link { piece.link = link }
    }
}

package enum MarkdownHTML {
    package enum Token: Equatable {
        case text(String)
        case open(String, [String: String])
        case close(String)
    }

    package static let blockTags: Set<String> = [
        "p", "div", "pre", "blockquote", "ul", "ol", "li", "dl", "dt", "dd", "table", "thead", "tbody", "tfoot",
        "tr", "th", "td", "h1", "h2", "h3", "h4", "h5", "h6", "section", "article", "header", "footer", "figure",
        "figcaption", "center", "picture"
    ]

    package static func tokens(_ html: String) -> [Token] {
        var tokens: [Token] = []
        var text = ""
        var index = html.startIndex
        while index < html.endIndex {
            if html[index...].hasPrefix("<!--") {
                index = html[index...].range(of: "-->")?.upperBound ?? html.endIndex
                continue
            }
            if html[index] == "<", let (token, next) = tag(in: html, at: index) {
                if !text.isEmpty { tokens.append(.text(decode(text))) }
                text = ""
                tokens.append(token)
                index = next
                continue
            }
            text.append(html[index])
            index = html.index(after: index)
        }
        if !text.isEmpty { tokens.append(.text(decode(text))) }
        return tokens
    }

    private static func tag(in html: String, at start: String.Index) -> (Token, String.Index)? {
        var index = html.index(after: start)
        var closing = false
        if index < html.endIndex, html[index] == "/" {
            closing = true
            index = html.index(after: index)
        }
        let nameStart = index
        while index < html.endIndex, html[index].isASCII, html[index].isLetter || html[index].isNumber || html[index] == "-" {
            index = html.index(after: index)
        }
        guard index > nameStart, html[nameStart].isLetter else { return nil }
        let name = html[nameStart..<index].lowercased()
        var attributes: [String: String] = [:]
        while index < html.endIndex {
            let character = html[index]
            if character == ">" {
                return (closing ? .close(name) : .open(name, attributes), html.index(after: index))
            }
            if character == "<" { return nil }
            if character.isWhitespace || character == "/" || character == "=" {
                index = html.index(after: index)
                continue
            }
            let keyStart = index
            while index < html.endIndex, !html[index].isWhitespace, !"=<>/".contains(html[index]) {
                index = html.index(after: index)
            }
            let key = html[keyStart..<index].lowercased()
            var probe = index
            while probe < html.endIndex, html[probe].isWhitespace { probe = html.index(after: probe) }
            var value = ""
            if probe < html.endIndex, html[probe] == "=" {
                index = html.index(after: probe)
                while index < html.endIndex, html[index].isWhitespace { index = html.index(after: index) }
                if index < html.endIndex, html[index] == "\"" || html[index] == "'" {
                    let quote = html[index]
                    let valueStart = html.index(after: index)
                    guard let end = html[valueStart...].firstIndex(of: quote) else { return nil }
                    value = String(html[valueStart..<end])
                    index = html.index(after: end)
                } else {
                    let valueStart = index
                    while index < html.endIndex, !html[index].isWhitespace, html[index] != ">", html[index] != "<" {
                        index = html.index(after: index)
                    }
                    value = String(html[valueStart..<index])
                }
            }
            attributes[key] = decode(value)
        }
        return nil
    }

    package static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "&", let end = text[index...].prefix(12).firstIndex(of: ";"),
               let character = entity(text[text.index(after: index)..<end]) {
                result.append(character)
                index = text.index(after: end)
                continue
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }

    private static func entity(_ name: Substring) -> Character? {
        switch name {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return "\u{00A0}"
        default:
            let hex = name.hasPrefix("#x") || name.hasPrefix("#X")
            guard name.hasPrefix("#"), let value = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10),
                  let scalar = Unicode.Scalar(value) else { return nil }
            return Character(scalar)
        }
    }
}
