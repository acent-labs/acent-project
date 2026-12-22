import SwiftUI

/// 1. 현황·팔로업
struct DashboardView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store

    @State private var expanded: Set<String> = []

    private enum Anchor: Hashable { case review, mineAction, late, fails, soon, owner, mine, assigned }

    var body: some View {
        GeometryReader { geometry in
            dashboard(width: geometry.size.width)
        }
        .navigationTitle("현황·팔로업")
        .navigationSubtitle(subtitle)
    }

    private func dashboard(width: CGFloat) -> some View {
        let d = store.dash
        let fu = store.followups
        let warming = store.projectsWarming
        let fails = store.failingRepos

        let tileCount = width >= 6 * fonts.points * 8 + 86 ? 6 : 3
        let panelCount = width >= 3 * fonts.points * 17 + 64 ? 3 : 2
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    WarningBanner(messages: [store.dashError].compactMap { $0 } + store.homeWarnings + store.warnings)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: tileCount), spacing: 10) {
                        Tile(value: d.map { "\($0.review.count)" } ?? "–", label: "내 리뷰를 기다리는 PR", hot: (d?.review.count ?? 0) > 0) { proxy.scrollTo(Anchor.review, anchor: .top) }
                        Tile(value: store.repos == nil ? "–" : "\(fails.count)", label: "기본 브랜치 CI 실패", hot: !fails.isEmpty) { proxy.scrollTo(Anchor.fails, anchor: .top) }
                        Tile(value: warming && fu.late.isEmpty ? "–" : "\(fu.late.count)", label: "기한 지난 프로젝트 항목", hot: !fu.late.isEmpty) { proxy.scrollTo(Anchor.late, anchor: .top) }
                        Tile(value: warming && fu.soon.isEmpty ? "–" : "\(fu.soon.count)", label: "7일 안에 마감") { proxy.scrollTo(Anchor.soon, anchor: .top) }
                        Tile(value: d.map { "\($0.mine.count)" } ?? "–", label: "내가 연 PR") { proxy.scrollTo(Anchor.mine, anchor: .top) }
                        Tile(value: d.map { "\($0.assigned.count)" } ?? "–", label: "나에게 할당된 이슈") { proxy.scrollTo(Anchor.assigned, anchor: .top) }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: panelCount), alignment: .leading, spacing: 14) {
                        workPanel("리뷰 요청받은 PR", d?.review.items, empty: "리뷰할 PR이 없습니다", hot: true).id(Anchor.review)
                        workPanel("내 PR 조치 필요", d?.mineNeedsAction, empty: "조치할 PR이 없습니다", hot: true).id(Anchor.mineAction)
                        followPanel("기한 지남", fu.late, warming: warming, empty: "기한 지난 항목이 없습니다", hot: true) { ref in
                            ref.span.map { "\(Day.between($0.end, Day.today))일 지남" } ?? ""
                        }.id(Anchor.late)
                        repoPanel(fails).id(Anchor.fails)
                        followPanel("7일 안에 마감", fu.soon, warming: warming, empty: "임박한 마감이 없습니다", hot: false) { ref in
                            ref.span.map { let n = Day.between(Day.today, $0.end); return n == 0 ? "오늘" : "\(n)일 남음" } ?? ""
                        }.id(Anchor.soon)
                        ownerStalePanel(fu, warming: warming).id(Anchor.owner)
                        workPanel("내가 연 PR", d?.mine.items, empty: "열린 PR이 없습니다").id(Anchor.mine)
                        workPanel("나에게 할당된 이슈", d?.assigned.items, empty: "할당된 이슈가 없습니다").id(Anchor.assigned)
                        favoritesPanel
                    }

                    Text("팔로업은 조회된 전체 프로젝트 카드 기준입니다. 기한은 프로젝트별 종료일 또는 반복 주기에서 가져옵니다.")
                        .font(fonts.caption)
                        .foregroundStyle(Theme.fgMuted)
                }
                .padding(18)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        parts.append(store.orgs.isEmpty ? "개인" : "개인 + 조직 \(store.orgs.count)곳")
        if let r = store.repos { parts.append("저장소 \(r.count)") }
        if let p = store.projects { parts.append("프로젝트 \(p.filter { !$0.closed }.count)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func workPanel(_ title: String, _ items: [Work]?, empty: String, hot: Bool = false) -> some View {
        Panel(title: title, count: items.map { "\($0.count)" } ?? "", hot: hot && !(items?.isEmpty ?? true)) {
            if let items {
                if items.isEmpty { EmptyLine(text: empty) }
                ForEach(items.prefix(expanded.contains(title) ? items.count : 6)) { w in
                    PanelDivider()
                    WorkRow(work: w)
                }
                expandButton(title, count: items.count)
            } else {
                LoadingLine()
            }
        }
    }

    @ViewBuilder
    private func followPanel(_ title: String, _ refs: [FollowRef], warming: Bool, empty: String, hot: Bool, trailing: @escaping (FollowRef) -> String) -> some View {
        Panel(title: title, count: warming && refs.isEmpty ? "" : "\(refs.count)", hot: hot && !refs.isEmpty) {
            if refs.isEmpty {
                if warming { LoadingLine(text: "프로젝트 불러오는 중") } else { EmptyLine(text: empty) }
            }
            ForEach(refs.prefix(expanded.contains(title) ? refs.count : 6)) { r in
                PanelDivider()
                FollowRow(ref: r, trailing: trailing(r), trailingHot: hot)
            }
            expandButton(title, count: refs.count)
        }
    }

    @ViewBuilder
    private func repoPanel(_ fails: [Repo]) -> some View {
        Panel(title: "CI 실패 저장소", count: store.repos == nil ? "" : "\(fails.count)", hot: !fails.isEmpty) {
            if store.repos == nil { LoadingLine(text: "개인·조직 저장소 불러오는 중") }
            else if fails.isEmpty { EmptyLine(text: "기본 브랜치가 모두 정상입니다") }
            ForEach(fails.prefix(expanded.contains("ci") ? fails.count : 6)) { r in
                PanelDivider()
                RepoMiniRow(repo: r)
            }
            expandButton("ci", count: fails.count)
        }
    }

    @ViewBuilder
    private func ownerStalePanel(_ fu: Followups, warming: Bool) -> some View {
        let unassigned = Set(fu.noOwner.map(\.id))
        let merged = fu.noOwner + fu.stale.filter { !unassigned.contains($0.id) }
        Panel(title: "담당자 없음 · 14일 이상 멈춤", count: warming && merged.isEmpty ? "" : "\(merged.count)") {
            if merged.isEmpty {
                if warming { LoadingLine(text: "프로젝트 불러오는 중") } else { EmptyLine(text: "담당자 없거나 멈춘 항목이 없습니다") }
            }
            ForEach(merged.prefix(expanded.contains("owner") ? merged.count : 6)) { r in
                PanelDivider()
                let stale = r.item.lastChange.map { Day.between($0, Date()) } ?? 0
                FollowRow(ref: r, trailing: stale >= 14 ? "\(stale)일 멈춤" : Fmt.rel(r.item.lastChange))
            }
            expandButton("owner", count: merged.count)
        }
    }

    @ViewBuilder
    private func expandButton(_ key: String, count: Int) -> some View {
        if count > 6 {
            Button(expanded.contains(key) ? "접기" : "전체 \(count)건 보기") {
                if !expanded.insert(key).inserted { expanded.remove(key) }
            }
            .buttonStyle(ACENTLinkButtonStyle()).padding(10)
        }
    }

    private var favoritesPanel: some View {
        let favs = (store.repos ?? []).filter { store.favorites.contains($0.nwo) }
        return Panel(title: "즐겨찾는 저장소", count: "\(favs.count)") {
            if favs.isEmpty { EmptyLine(text: "저장소 목록에서 ☆를 눌러 추가하세요") }
            ForEach(favs) { r in
                PanelDivider()
                RepoMiniRow(repo: r)
            }
        }
    }
}

struct RepoMiniRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let repo: Repo

    var body: some View {
        Button {
            store.selectedRepo = repo.nwo
            store.section = .repos
        } label: {
            HStack(spacing: 10) {
                Dot(color: ciColor(repo.ci))
                VStack(alignment: .leading, spacing: 3) {
                    Text(repo.nwo).lineLimit(1)
                    HStack(spacing: 8) {
                        if let b = repo.branch { Text(b) }
                        Text("열린 PR \(repo.openPRs)")
                        Text("이슈 \(repo.openIssues)")
                    }
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                }
                Spacer()
                Text(repo.pushed.map { Fmt.rel($0) + " 푸시" } ?? "").font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let url = repo.url {
                Button("GitHub에서 열기") { store.open(url) }
                Button("링크 복사") { store.copy(url.absoluteString) }
            }
            Button("이 저장소 이슈 보기") { store.openIssues(repo: repo.nwo) }
            Button("Actions 열기") { store.open(URL(string: "https://github.com/\(repo.nwo)/actions")) }
        }
    }
}
