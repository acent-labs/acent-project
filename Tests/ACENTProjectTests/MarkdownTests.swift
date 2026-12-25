import AppKit
import SwiftUI
import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class MarkdownTests: XCTestCase {
    func testBlockSyntaxBecomesStructure() throws {
        let blocks = MarkdownBlock.parse("""
        ## 목적
        첫 줄
        둘째 줄은 **굵게**와 `코드`
        끝에 역슬래시\\
        다음 줄

        ---

        ```swift
        let a = 1
        let b = 2
        ```

            들여쓴 코드

        > 인용
        > > 이중 인용
        > - 인용 목록
        """)

        XCTAssertEqual(blocks.map(kind), ["heading", "paragraph", "rule", "code", "code", "quote"])
        guard blocks.count == 6, case .heading(2, let title) = blocks[0] else { return XCTFail("\(blocks)") }
        XCTAssertEqual(String(title.characters), "목적")
        XCTAssertEqual(text(blocks[1]), "첫 줄\n둘째 줄은 굵게와 코드\n끝에 역슬래시\n다음 줄")
        guard case .paragraph(let paragraph) = blocks[1] else { return XCTFail() }
        XCTAssertTrue(paragraph.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        XCTAssertTrue(paragraph.runs.contains { $0.inlinePresentationIntent?.contains(.code) == true })
        XCTAssertEqual(blocks[2], .rule)
        XCTAssertEqual(blocks[3], .code(language: "swift", text: "let a = 1\nlet b = 2"))
        XCTAssertEqual(blocks[4], .code(language: nil, text: "들여쓴 코드"))
        guard case .quote(let quote) = blocks[5], quote.count == 3 else { return XCTFail("\(blocks[5])") }
        XCTAssertEqual(text(quote[0]), "인용")
        guard case .quote(let inner) = quote[1] else { return XCTFail("\(quote[1])") }
        XCTAssertEqual(inner.map(text), ["이중 인용"])
        guard case .list(false, let items) = quote[2] else { return XCTFail("\(quote[2])") }
        XCTAssertEqual(items.map { $0.blocks.map(text) }, [["인용 목록"]])
    }

    func testListsKeepNumbersNestingAndTasks() throws {
        let blocks = MarkdownBlock.parse("""
        3. 셋
        4. 넷
           - 중첩

        - [ ] 할 일
        - [x] 끝난 일
        - [X]
        - [링크](https://example.com) 그대로
        - [ ]붙은 글
        """)

        XCTAssertEqual(blocks.count, 2)
        guard case .list(true, let ordered) = blocks[0] else { return XCTFail("\(blocks[0])") }
        XCTAssertEqual(ordered.map(\.number), [3, 4])
        XCTAssertEqual(ordered.map(\.checked), [nil, nil])
        XCTAssertEqual(text(ordered[1].blocks[0]), "넷")
        guard case .list(false, let nested) = ordered[1].blocks[1] else { return XCTFail("\(ordered[1].blocks)") }
        XCTAssertEqual(nested.map { $0.blocks.map(text) }, [["중첩"]])

        guard case .list(false, let tasks) = blocks[1] else { return XCTFail("\(blocks[1])") }
        XCTAssertEqual(tasks.map(\.checked), [false, true, true, nil, nil])
        XCTAssertEqual(tasks.map { $0.blocks.map(text) }, [["할 일"], ["끝난 일"], [], ["링크 그대로"], ["[ ]붙은 글"]])
        XCTAssertEqual(tasks.map(\.number), [nil, nil, nil, nil, nil])
    }

    func testTablesKeepAlignmentEmptyCellsAndInlineMarks() throws {
        let blocks = MarkdownBlock.parse("""
        | 왼쪽 | 가운데 | 오른쪽 |
        | :--- | :---: | ---: |
        | `x \\| y` | [링크](https://example.com) | 첫 줄<br>둘째 줄 |
        | | 빈칸 | |
        """)

        XCTAssertEqual(blocks.count, 1)
        guard case .table(let table) = blocks[0] else { return XCTFail("\(blocks[0])") }
        XCTAssertEqual(table.alignments, [.leading, .center, .trailing])
        XCTAssertEqual(table.header.map { String($0.characters) }, ["왼쪽", "가운데", "오른쪽"])
        XCTAssertEqual(table.rows.map { $0.map { String($0.characters) } }, [["x | y", "링크", "첫 줄\n둘째 줄"], ["", "빈칸", ""]])
        XCTAssertEqual(table.rows[0][0].runs.first?.inlinePresentationIntent, .code)
        XCTAssertEqual(table.rows[0][1].runs.first?.link, URL(string: "https://example.com"))
    }

    func testHTMLIsHiddenOrInterpreted() throws {
        let blocks = MarkdownBlock.parse("""
        <!-- 템플릿 안내 -->
        <details><summary>코드 위치</summary>

        - 새 이슈: `IssuesView.swift`

        <details open>
        <summary>안쪽</summary>

        안쪽 본문

        </details>
        </details>

        <p align="center">가운데 &amp; 글</p>
        누르기: <kbd>Cmd</kbd>+<b>K</b> <span>남은 글</span><br/>다음 줄 <!-- 줄 안 주석 -->
        """)

        XCTAssertEqual(blocks.count, 3)
        guard case .details(let summary, false, let section) = blocks[0] else { return XCTFail("\(blocks[0])") }
        XCTAssertEqual(String(summary.characters), "코드 위치")
        XCTAssertEqual(section.count, 2)
        guard case .list(false, let items) = section[0] else { return XCTFail("\(section[0])") }
        XCTAssertEqual(items.map { $0.blocks.map(text) }, [["새 이슈: IssuesView.swift"]])
        guard case .details(let innerSummary, true, let inner) = section[1] else { return XCTFail("\(section[1])") }
        XCTAssertEqual(String(innerSummary.characters), "안쪽")
        XCTAssertEqual(inner.map(text), ["안쪽 본문"])

        XCTAssertEqual(text(blocks[1]), "가운데 & 글")
        XCTAssertEqual(text(blocks[2]), "누르기: Cmd+K 남은 글\n다음 줄")
        guard case .paragraph(let line) = blocks[2] else { return XCTFail() }
        let marks = Dictionary(line.runs.map { (String(line[$0.range].characters), $0.inlinePresentationIntent ?? []) },
                               uniquingKeysWith: { first, _ in first })
        XCTAssertEqual(marks["Cmd"], .code)
        XCTAssertEqual(marks["K"], .stronglyEmphasized)
    }

    func testImagesBecomeLabeledLinks() throws {
        let blocks = MarkdownBlock.parse("""
        앞 ![스크린샷](https://example.com/s.png) 뒤

        <img width="320" alt="재현 화면" src="https://github.com/user-attachments/assets/abc" />

        ![](https://example.com/files/capture.png)
        """)

        XCTAssertEqual(blocks.map(text), ["앞 스크린샷 뒤", "재현 화면", "capture.png"])
        let images = blocks.compactMap { block -> (String, URL?, URL?)? in
            guard case .paragraph(let line) = block, let run = line.runs.first(where: { $0.imageURL != nil }) else { return nil }
            return (String(line[run.range].characters), run.imageURL, run.link)
        }
        XCTAssertEqual(images.map(\.0), ["스크린샷", "재현 화면", "capture.png"])
        XCTAssertEqual(images.map(\.1), images.map(\.2))
        XCTAssertEqual(images[1].1, URL(string: "https://github.com/user-attachments/assets/abc"))
    }

    func testWindowsLineEndingsMatchUnixLineEndings() {
        let sample = """
        ## 현황
        첫 줄
        둘째 줄

        ```sh
        swift test
        ```

        | 버튼 | 위치 |
        | --- | --- |
        | 새 이슈 | 도구 막대 |

        <details><summary>코드 위치</summary>

        - [x] 확인함

        </details>
        """
        let windows = MarkdownBlock.parse(sample.replacingOccurrences(of: "\n", with: "\r\n"))
        XCTAssertEqual(windows, MarkdownBlock.parse(sample))
        XCTAssertEqual(windows.count, 5)
        XCTAssertEqual(windows[2], .code(language: "sh", text: "swift test"))
    }

    func testEmptyAndHiddenBodiesHaveNoBlocks() {
        XCTAssertEqual(MarkdownBlock.parse(""), [])
        XCTAssertEqual(MarkdownBlock.parse("  \n\n "), [])
        XCTAssertEqual(MarkdownBlock.parse("<!-- 이슈 템플릿 안내 -->\n"), [])
    }

    func testRepositoryIssueBodyKeepsSectionsTableDetailsAndChecklist() throws {
        let blocks = MarkdownBlock.parse("""
        로드맵 #2

        ## 현황
        | 버튼 | 위치 | 모양 |
        | --- | --- | --- |
        | 새 이슈 | 창 도구 막대 오른쪽 끝(`primaryAction`) | 시스템 기본(`.automatic`), 회색 |
        | 막힘 | 목록 머리줄 `이슈 N건 … [막힘] [초기화]` | 칩 토글 |

        <details><summary>코드 위치</summary>

        - 새 이슈: `Sources/ACENTProject/Views/IssuesView.swift:45-56`
        - 버튼 스타일: `Sources/ACENTProject/Views/DesignSystem.swift:35`

        </details>

        ## 완료 기준
        - [ ] [새 이슈]가 목록 머리줄에 보임
        - [x] 라이트·다크 모드 전후 캡처를 PR에 첨부
        """)

        XCTAssertEqual(blocks.map(kind), ["paragraph", "heading", "table", "details", "heading", "list"])
        guard case .table(let table) = blocks[2] else { return XCTFail() }
        XCTAssertEqual(table.header.count, 3)
        XCTAssertEqual(table.rows.count, 2)
        guard case .details(_, false, let section) = blocks[3], case .list(_, let paths) = section.first else { return XCTFail() }
        XCTAssertEqual(paths.count, 2)
        guard case .list(false, let checklist) = blocks[5] else { return XCTFail() }
        XCTAssertEqual(checklist.map(\.checked), [false, true])
        XCTAssertEqual(text(checklist[0].blocks[0]), "[새 이슈]가 목록 머리줄에 보임")
    }

    func testTableColumnsShareNarrowWidthByContent() {
        let layout = MarkdownTableLayout(columns: 3, floor: 72)
        XCTAssertEqual(layout.columnWidths(ideal: [50, 120, 100], available: 348), [50, 120, 100])
        let narrow = layout.columnWidths(ideal: [50, 400, 300], available: 348)
        XCTAssertEqual(narrow.reduce(0, +), 348, accuracy: 0.001)
        XCTAssertEqual(narrow[0], 50, accuracy: 0.001)
        XCTAssertGreaterThan(narrow[1], narrow[2])
        let crowded = MarkdownTableLayout(columns: 6, floor: 72).columnWidths(ideal: Array(repeating: 300, count: 6), available: 348)
        XCTAssertEqual(crowded.reduce(0, +), 348, accuracy: 0.001)
    }

    @MainActor
    func testRenderedBodyFitsNarrowDetailPanel() throws {
        let wide = (1...6).map { "열 \($0) 머리글" }.joined(separator: " | ")
        let row = (1...6).map { "아주 긴 칸 내용 \($0) " + String(repeating: "가나다라마바사", count: 6) }.joined(separator: " | ")
        let blocks = MarkdownBlock.parse("""
        | \(wide) |
        |\(String(repeating: " --- |", count: 6))
        | \(row) |

        ```
        \(String(repeating: "let value = longFunctionName(argument) ", count: 20))
        ```

        https://example.com/\(String(repeating: "segment/", count: 40))
        """)
        let host = NSHostingController(rootView: MarkdownBlocks(blocks: blocks).modifier(DeskTypography()))
        let width: CGFloat = 348
        let size = host.sizeThatFits(in: CGSize(width: width, height: 100_000))
        XCTAssertLessThanOrEqual(size.width, width)
        XCTAssertGreaterThan(size.height, 0)
    }

    @MainActor
    func testDetailsStartCollapsedUnlessOpen() throws {
        func height(_ markdown: String) -> CGFloat {
            NSHostingController(rootView: MarkdownBlocks(blocks: MarkdownBlock.parse(markdown)).modifier(DeskTypography()))
                .sizeThatFits(in: CGSize(width: 348, height: 100_000)).height
        }
        let content = "\n\n" + (1...8).map { "- 항목 \($0)" }.joined(separator: "\n") + "\n\n</details>"
        let closed = height("<details><summary>코드 위치</summary>" + content)
        let open = height("<details open><summary>코드 위치</summary>" + content)
        XCTAssertEqual(closed, height("<details><summary>코드 위치</summary>\n\n</details>"), accuracy: 0.5)
        XCTAssertGreaterThan(open, closed + 100)
        XCTAssertEqual(height("<details>\n\n요약 없는 내용\n\n</details>"), height("<details><summary>Details</summary></details>"), accuracy: 0.5)
    }

    func testReferencesBecomeGitHubLinks() throws {
        let blocks = MarkdownBlock.parse("로드맵 #2와 acent-labs/acent-project#55, 담당 @starlessrider", repository: "acent-labs/acent-project")
        guard blocks.count == 1, case .paragraph(let paragraph) = blocks[0] else { return XCTFail("\(blocks)") }
        XCTAssertEqual(String(paragraph.characters), "로드맵 #2와 acent-labs/acent-project#55, 담당 @starlessrider")
        XCTAssertEqual(linkList(paragraph), [
            "#2 → https://github.com/acent-labs/acent-project/issues/2",
            "acent-labs/acent-project#55 → https://github.com/acent-labs/acent-project/issues/55",
            "@starlessrider → https://github.com/starlessrider",
        ])
    }

    func testReferencesWithoutRepositoryLinkOnlyQualifiedAndMentions() throws {
        let blocks = MarkdownBlock.parse("#2와 acent-labs/acent-project#55, @starlessrider")
        guard blocks.count == 1, case .paragraph(let paragraph) = blocks[0] else { return XCTFail("\(blocks)") }
        XCTAssertEqual(linkList(paragraph), [
            "acent-labs/acent-project#55 → https://github.com/acent-labs/acent-project/issues/55",
            "@starlessrider → https://github.com/starlessrider",
        ])
    }

    func testReferencesSkipCodeAndExistingLinks() throws {
        let blocks = MarkdownBlock.parse("`#42`와 `acent-labs/acent-project#42`와 [링크 #43](https://example.com) 그리고 #44", repository: "acent-labs/acent-project")
        guard blocks.count == 1, case .paragraph(let paragraph) = blocks[0] else { return XCTFail("\(blocks)") }
        XCTAssertEqual(linkList(paragraph), [
            "링크 #43 → https://example.com",
            "#44 → https://github.com/acent-labs/acent-project/issues/44",
        ])
        let bold = MarkdownBlock.parse("**#45**", repository: "acent-labs/acent-project")
        guard case .paragraph(let strong) = bold[0] else { return XCTFail("\(bold)") }
        XCTAssertEqual(linkList(strong), ["#45 → https://github.com/acent-labs/acent-project/issues/45"])
        XCTAssertTrue(strong.runs.contains { $0.link != nil && $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        guard case .code(_, let code) = MarkdownBlock.parse("```\n#42\n```")[0] else { return XCTFail("code block expected") }
        XCTAssertEqual(code, "#42")
    }

    func testReferencesSkipEmailsAndFragments() throws {
        let blocks = MarkdownBlock.parse("foo@bar.com 과 owner#12 와 #abc 와 @-bad", repository: "acent-labs/acent-project")
        guard blocks.count == 1, case .paragraph(let paragraph) = blocks[0] else { return XCTFail("\(blocks)") }
        XCTAssertEqual(linkList(paragraph), ["foo@bar.com → mailto:foo@bar.com"])
    }

    private func linkList(_ text: AttributedString) -> [String] {
        text.runs.compactMap { run in
            guard let url = run.link else { return nil }
            return "\(String(text[run.range].characters)) → \(url.absoluteString)"
        }
    }

    func testImagePolicyLoadsOnlyGitHubHTTPS() throws {
        XCTAssertTrue(MarkdownImagePolicy.loadable(URL(string: "https://github.com/user-attachments/assets/abc")!))
        XCTAssertTrue(MarkdownImagePolicy.loadable(URL(string: "https://user-images.githubusercontent.com/1/2.png")!))
        XCTAssertTrue(MarkdownImagePolicy.loadable(URL(string: "https://raw.githubusercontent.com/owner/repo/main/a.png")!))
        XCTAssertFalse(MarkdownImagePolicy.loadable(URL(string: "https://example.com/s.png")!))
        XCTAssertFalse(MarkdownImagePolicy.loadable(URL(string: "http://github.com/user-attachments/assets/abc")!))
        XCTAssertFalse(MarkdownImagePolicy.loadable(URL(string: "https://notgithub.com/x.png")!))
        XCTAssertFalse(MarkdownImagePolicy.loadable(URL(string: "https://githubusercontent.com.evil.example/x.png")!))
    }

    private func text(_ block: MarkdownBlock) -> String {
        switch block {
        case .paragraph(let text), .heading(_, let text): return String(text.characters)
        default: return "<\(kind(block))>"
        }
    }

    private func kind(_ block: MarkdownBlock) -> String {
        switch block {
        case .paragraph: return "paragraph"
        case .heading: return "heading"
        case .list: return "list"
        case .quote: return "quote"
        case .code: return "code"
        case .table: return "table"
        case .rule: return "rule"
        case .details: return "details"
        }
    }
}
