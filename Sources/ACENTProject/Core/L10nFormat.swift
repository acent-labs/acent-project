import Foundation

package extension L10n {
    package static func copyReference(_ reference: String) -> String {
        pick("\(reference) 복사", "Copy \(reference)")
    }

    package static func daysOverdue(_ days: Int) -> String {
        pick("\(days)일 지남", days == 1 ? "1 day overdue" : "\(days) days overdue")
    }

    package static func daysLeft(_ days: Int) -> String {
        pick("\(days)일 남음", days == 1 ? "1 day left" : "\(days) days left")
    }

    package static func daysIdle(_ days: Int) -> String {
        pick("\(days)일 멈춤", days == 1 ? "Idle 1 day" : "Idle \(days) days")
    }

    package static func personalAndOrgs(_ count: Int) -> String {
        pick("개인 + 조직 \(count)곳", "Personal + \(count) organizations")
    }

    package static func repoCount(_ count: Int) -> String {
        pick("저장소 \(count)", "\(count) repositories")
    }

    package static func projectCount(_ count: Int) -> String {
        pick("프로젝트 \(count)", "\(count) projects")
    }

    package static func orgCount(_ count: Int) -> String {
        pick("조직 \(count)곳", "\(count) organizations")
    }

    package static func synced(_ relative: String) -> String {
        pick("\(relative) 동기화", "Synced \(relative)")
    }

    package static func pushed(_ relative: String) -> String {
        pick("\(relative) 푸시", "Pushed \(relative)")
    }

    package static func updated(_ relative: String) -> String {
        pick("\(relative) 변경", "Updated \(relative)")
    }

    package static func due(_ date: String) -> String {
        pick("\(date) 마감", "Due \(date)")
    }

    package static func showAll(_ count: Int) -> String {
        pick("전체 \(count)건 보기", "Show all \(count)")
    }

    package static func hiddenProjects(_ count: Int) -> String {
        pick("숨긴 프로젝트 \(count)개 보기", "Show \(count) hidden projects")
    }

    package static func itemCount(_ count: Int) -> String {
        pick("항목 \(count)", "\(count) items")
    }

    package static func ownerItems(owner: String, count: Int) -> String {
        pick("\(owner) · 항목 \(count)", "\(owner) · \(count) items")
    }

    package static func cannotConnect(_ reason: String) -> String {
        pick("GitHub에 연결할 수 없습니다. \(reason)", "Can’t connect to GitHub. \(reason)")
    }

    package static func retryAfter() -> String { pick(" 뒤 다시 시도", " until retry") }

    package static func deviceCodePrompt(_ appName: String) -> String {
        pick(
            "GitHub에 아래 코드를 입력하고 앱 이름이 ‘\(appName)’인지 확인한 뒤 승인하세요. 코드는 다른 사람에게 보내지 마세요.",
            "Enter the code below on GitHub, confirm the app name is “\(appName)”, then approve. Do not share this code."
        )
    }

    package static func expires(_ time: String) -> String { pick("만료 \(time)", "Expires \(time)") }

    package static func appVersion(_ name: String) -> String { pick("\(name) 버전", "\(name) Version") }

    package static func textSize(_ points: Int, standard: Bool) -> String {
        standard ? pick("\(points) pt (기본)", "\(points) pt (Default)") : "\(points) pt"
    }

    package static func previewHome(_ name: String) -> String {
        pick("프로젝트 홈 · \(name) #128", "Project Home · \(name) #128")
    }

    package static func comments(_ count: Int) -> String { pick("댓글 \(count)", "\(count) comments") }

    package static func moreProperties(filled: Int, expanded: Bool) -> String {
        if expanded { return t("속성 접기") }
        if filled > 0 {
            return pick("속성 더보기 · 입력됨 \(filled)", "More properties · \(filled) set")
        }
        return t("속성 더보기")
    }

    package static func propertiesChip(filled: Int) -> String {
        filled > 0 ? pick("속성 \(filled)", "Properties \(filled)") : t("속성")
    }

    package static func linkedPulls(_ count: Int) -> String {
        pick("연결된 PR \(count)", count == 1 ? "1 linked pull request" : "\(count) linked pull requests")
    }

    package static func changeField(_ field: String) -> String { pick("\(field) 변경", "Change \(field)") }

    package static func parentIssue(_ reference: String, _ title: String) -> String {
        pick("상위 이슈 · \(reference)  \(title)", "Parent issue · \(reference)  \(title)")
    }

    package static func personalOrgRepos(_ count: Int) -> String {
        pick("개인·조직 \(count)개", "\(count) personal and organization repositories")
    }

    package static func openPRCount(_ count: Int) -> String { pick("열린 PR \(count)", "\(count) open PRs") }
    package static func openIssueCount(_ count: Int) -> String { pick("열린 이슈 \(count)", "\(count) open issues") }
    package static func issueCount(_ count: Int) -> String { pick("이슈 \(count)", "\(count) issues") }
    package static func linkedProjects(_ count: Int) -> String { pick("연결된 프로젝트 \(count)", "\(count) linked projects") }
    package static func attempt(_ n: Int) -> String { pick("\(n)차", "Attempt \(n)") }

    package static func retryConfirmBody(repo: String, branch: String, title: String, attempt: Int, sha: String) -> String {
        pick(
            "\(repo) · \(branch)\n\(title) · \(attempt)차\n\(sha)\n\n실패한 작업과 그에 의존하는 작업을 다시 실행합니다. 실행 시간과 비용이 발생할 수 있습니다.",
            "\(repo) · \(branch)\n\(title) · Attempt \(attempt)\n\(sha)\n\nFailed jobs and jobs that depend on them will run again. This can take time and incur runner cost."
        )
    }

    package static func blockedCount(_ count: Int) -> String { pick("막힘 \(count)", "Blocked \(count)") }
    package static func subIssueProgress(_ done: Int, _ total: Int) -> String { pick("하위 \(done)/\(total)", "Sub-issues \(done)/\(total)") }
    package static func subIssuePercent(_ percent: Int) -> String { pick("하위 이슈 \(percent)% 완료", "\(percent)% of sub-issues complete") }
    package static func blockingCount(_ count: Int) -> String { pick("후속 \(count)", "Blocking \(count)") }
    package static func parentHelp(_ reference: String) -> String { pick("상위 이슈 \(reference)", "Parent issue \(reference)") }
    package static func blockedByCount(_ count: Int) -> String { pick("선행 \(count)", "Blocked by \(count)") }
    package static func progressLine(_ done: Int, _ total: Int, _ percent: Int) -> String {
        pick("\(done)/\(total) 완료 · \(percent)%", "\(done)/\(total) done · \(percent)%")
    }
    package static func blockedOpen(_ count: Int) -> String {
        pick("막힘 · 미완료 선행 이슈 \(count)건", "Blocked · \(count) open blockers")
    }
    package static func openBlockers(_ count: Int) -> String {
        pick("열린 선행 이슈 \(count)건", "\(count) open blockers")
    }
    package static func waitingIssues(_ count: Int) -> String {
        pick("이 작업을 기다리는 열린 이슈 \(count)건", "\(count) open issues waiting on this")
    }
    package static func manageRelation(_ reference: String) -> String { pick("\(reference) 관계 관리", "Manage \(reference)") }
    package static func subIssueDone(_ done: Int, _ total: Int) -> String {
        pick("하위 \(done)/\(total) 완료", "\(done)/\(total) sub-issues done")
    }
    package static func openDetails(_ reference: String) -> String { pick("\(reference) 상세 열기", "Open \(reference)") }
    package static func linkKind(_ kind: String) -> String { pick("\(kind) 연결", "Link \(kind)") }

    package static func filterCount(_ count: Int) -> String { pick("필터 \(count)", "Filter \(count)") }
    package static func loadedIssueCount(_ count: Int) -> String { pick("이슈 \(count)건", "\(count) issues") }
    package static func loadedBasis(_ count: Int) -> String { pick("불러온 \(count)건 기준", "Based on \(count) loaded") }

    package static func openProjects(open: Int, total: Int, cards: Int) -> String {
        pick("열린 프로젝트 \(open)/\(total) · 카드 \(cards)", "Open projects \(open)/\(total) · \(cards) cards")
    }
    package static func hiddenCardsExcluded(_ count: Int) -> String {
        pick("내용을 볼 수 없는 카드 \(count)건은 집계에서 제외했습니다.", "\(count) cards with hidden content were excluded from totals.")
    }
    package static func viewMetricCards(_ metric: String) -> String {
        pick("모든 프로젝트에서 \(metric) 카드 보기", "View \(metric) cards across all projects")
    }
    package static func openCount(_ count: Int) -> String { pick("미완료 \(count)건", "\(count) open") }
    package static func countItems(_ count: Int) -> String { pick("\(count)건", "\(count)") }
    package static func ownerTotal(owner: String, total: Int) -> String { pick("\(owner) · \(total)건", "\(owner) · \(total)") }
    package static func metricHelp(project: String, metric: String, value: Int) -> String {
        pick("\(project) · \(metric) \(value)건", "\(project) · \(metric) \(value)")
    }

    package static func completionRate(done: Int, total: Int) -> String {
        pick("완료율 (\(done)/\(total))", "Completion (\(done)/\(total))")
    }
    package static func trendDays(_ days: Int) -> String { pick("진척 추이 (최근 \(days)일)", "Progress (last \(days) days)") }

    package static func projectSubtitle(owner: String, items: Int, donePercent: Int) -> String {
        pick("\(owner) · 항목 \(items) · 완료 \(donePercent)%", "\(owner) · \(items) items · \(donePercent)% done")
    }
    package static func allRepos(_ count: Int) -> String { pick("모든 저장소 (\(count))", "All repositories (\(count))") }
    package static func groupedBy(_ name: String) -> String { pick("\(name)별", "By \(name)") }
    package static func iterationField(_ name: String) -> String { pick("\(name) (반복 주기)", "\(name) (iteration)") }
    package static func startField(_ name: String) -> String { pick("시작: \(name)", "Start: \(name)") }
    package static func endField(_ name: String) -> String { pick("종료: \(name)", "End: \(name)") }
    package static func showMore(_ count: Int) -> String { pick("\(count)개 더 보기", "Show \(count) more") }
    package static func undatedSummary(total: Int, shown: Int, remaining: Int) -> String {
        pick("날짜가 없는 항목 \(total)개 · \(shown)개 표시 · \(remaining)개 남음",
             "\(total) undated items · showing \(shown) · \(remaining) remaining")
    }
    package static func undatedCount(_ total: Int) -> String { pick("날짜가 없는 항목 \(total)개", "\(total) undated items") }
    package static func ganttDragHelp(resize: Bool) -> String {
        resize
            ? pick("\n막대를 끌어 날짜를 옮기고, 양 끝을 끌어 기간을 바꿉니다.", "\nDrag a bar to move dates, or drag either end to change the span.")
            : pick("\n막대를 끌어 날짜를 옮깁니다.", "\nDrag a bar to move dates.")
    }
    package static func barsAndUndated(bars: Int, undated: Int) -> String {
        pick("막대 \(bars) · 날짜 없음 \(undated)", "\(bars) bars · \(undated) undated")
    }

    package static func blockedByOpen(_ count: Int) -> String { pick("미완료 \(count)건 보기", "View \(count) open") }
    package static func projectChanged(title: String, relative: String) -> String {
        pick("\(title) · \(relative) 변경", "\(title) · updated \(relative)")
    }

    package static func approvePrompt(_ title: String) -> String { pick("\(title)을 진행할까요?", "Continue with \(title)?") }
    package static func pullConfirm(reference: String, head: String, base: String, commit: String) -> String {
        pick(
            "\(reference)\n\(head) → \(base)\n커밋 \(commit)\n\nGitHub에 바로 반영됩니다.",
            "\(reference)\n\(head) → \(base)\nCommit \(commit)\n\nThis is applied on GitHub immediately."
        )
    }
    package static func conversation(_ count: Int) -> String { pick("대화 \(count)", "Conversation \(count)") }
    package static func changedFiles(_ count: Int) -> String { pick("변경 파일 \(count)", "Files changed \(count)") }

    package static func jobProgress(done: Int, total: Int) -> String {
        pick("완료된 단계 \(done)/\(total)", "\(done)/\(total) steps complete")
    }

    package static func deploymentReviewBody(repo: String, branch: String, sha: String, environment: String) -> String {
        pick(
            "저장소 \(repo)\n브랜치 \(branch)\n커밋 \(sha)\n환경 \(environment)\n\n승인 또는 거절은 GitHub에 바로 반영됩니다.",
            "Repository \(repo)\nBranch \(branch)\nCommit \(sha)\nEnvironment \(environment)\n\nApproving or rejecting is applied on GitHub immediately."
        )
    }
    package static func canMerge(_ branch: String) -> String {
        pick("\(branch) 브랜치에 병합할 수 있습니다.", "Ready to merge into \(branch).")
    }
    package static func openIssueHelp() -> String { pick("열린 이슈", "Open issue") }
    package static func noticesCount(_ count: Int) -> String { pick("참고용 경고 \(count)건", "\(count) notices") }

    package static func assignFailed(_ login: String) -> String {
        pick("\(login)을(를) 이 저장소에 할당할 수 없습니다.", "Can’t assign \(login) in this repository.")
    }
    package static func orgBlocked(_ organization: String) -> String {
        pick("\(organization) 조직이 ACENT Project 앱 접근을 막아 두었습니다",
             "\(organization) has blocked ACENT Project")
    }
    package static func ownerProjectsUnavailable(_ owner: String) -> String {
        pick("\(owner) 프로젝트를 확인할 수 없습니다.", "Can’t load projects for \(owner).")
    }
    package static func orgDiscoveryFailed(_ error: String) -> String {
        pick("저장소에서 조직을 확인하지 못했습니다. \(error)", "Couldn’t identify organizations from repositories. \(error)")
    }
    package static func orgProjectsFailed(owner: String, error: String) -> String {
        pick("\(owner) 조직 프로젝트 조회 실패 · \(error)", "Couldn’t load \(owner) organization projects · \(error)")
    }
    package static func searchTruncated(total: Int, loaded: Int) -> String {
        pick("GitHub 검색 결과 \(total)건 중 \(loaded)건을 가져왔습니다.", "Loaded \(loaded) of \(total) GitHub search results.")
    }
    package static func pullDetailFailed(_ error: String) -> String {
        pick("PR 상세 조회 실패 (PullDetail) · \(error)", "Couldn’t load PR details (PullDetail) · \(error)")
    }
    package static func pullCommentsFailed(_ error: String) -> String {
        pick("PR 댓글 조회 실패 (PullComments) · \(error)", "Couldn’t load PR comments (PullComments) · \(error)")
    }
    package static func pullFilesFailed(repo: String, number: Int, error: String) -> String {
        pick("변경 파일 조회 실패 (GET /repos/\(repo)/pulls/\(number)/files) · \(error)",
             "Couldn’t load changed files (GET /repos/\(repo)/pulls/\(number)/files) · \(error)")
    }
    package static func approvedCommit(_ sha: String) -> String {
        pick("커밋 \(sha) 승인을 확인했습니다.", "Confirmed approval of commit \(sha).")
    }
    package static func mergedInto(_ branch: String) -> String {
        pick("\(branch) 브랜치에 병합된 것을 확인했습니다.", "Confirmed merge into \(branch).")
    }
    package static func reloadFailed(_ error: String) -> String { pick("재조회 실패 · \(error)", "Reload failed · \(error)") }
    package static func hiddenCards(_ count: Int) -> String {
        pick("카드 \(count)개의 내용을 확인할 수 없습니다.", "Can’t view content for \(count) cards.")
    }
    package static func partialFields(_ fields: String) -> String {
        pick("\(fields) 일부를 읽을 수 없습니다.", "Some \(fields) could not be loaded.")
    }
    package static func tokenPermissions(_ permissions: String) -> String {
        pick("토큰의 저장소 접근 범위와 \(permissions) 읽기 권한을 확인해 주세요.",
             "Check the token’s repository access and \(permissions) read permission.")
    }
    package static func missingKey(_ path: String) -> String { pick("\(path) 없음", "\(path) missing") }
    package static func missingValue(_ path: String) -> String { pick("\(path) 값 없음", "\(path) has no value") }
    package static func typeMismatch(_ path: String) -> String { pick("\(path) 형식 다름", "\(path) has the wrong type") }
    package static func unreadable(_ path: String) -> String { pick("\(path) 읽을 수 없음", "Can’t read \(path)") }
    package static func requestFailed(code: Int, message: String) -> String {
        pick("GitHub 요청 실패 (\(code)): \(message)", "GitHub request failed (\(code)): \(message)")
    }
    package static func decodeFailed(_ message: String) -> String {
        pick("응답을 읽지 못했습니다: \(message)", "Couldn’t read the response: \(message)")
    }
    package static func rateLimited(_ relative: String) -> String {
        pick("GitHub 요청 한도를 다 썼습니다. \(relative) 다시 시도하세요.", "GitHub rate limit reached. Try again \(relative).")
    }
    package static func updateTitle(_ version: String) -> String { pick("업데이트 \(version)", "Update \(version)") }
    package static func installVersion(_ version: String) -> String { pick("새 버전 \(version)을 설치합니다", "Install version \(version)") }
    package static func downloadingVersion(_ version: String) -> String {
        pick("새 버전 \(version)을 내려받는 중입니다", "Downloading version \(version)")
    }
    package static func installingVersion(_ version: String) -> String {
        pick("새 버전 \(version)을 설치하는 중입니다", "Installing version \(version)")
    }
    package static func retryConfirmed(_ attempt: Int) -> String { pick("재실행 확인 · \(attempt)차", "Re-run confirmed · attempt \(attempt)") }
    package static func runStatusFailed(_ error: String) -> String { pick("실행 상태 조회 실패 · \(error)", "Couldn’t load run status · \(error)") }
    package static func hierarchyLink(parent: String, child: String) -> String {
        pick("상위 \(parent) → 하위 \(child)", "Parent \(parent) → child \(child)")
    }
    package static func dependencyLink(blocker: String, blocked: String) -> String {
        pick("선행 \(blocker) → 후속 \(blocked)", "\(blocker) blocks \(blocked)")
    }
    package static func relationRequestFailed(_ text: String) -> String {
        pick("GitHub 관계 요청 실패 · \(text)", "GitHub relationship request failed · \(text)")
    }
    package static func myReposFailed(_ error: String) -> String { pick("내 저장소 목록: \(error)", "Your repositories: \(error)") }
    package static func orgReposFailed(org: String, error: String) -> String {
        pick("\(org) 조직 저장소: \(error)", "\(org) organization repositories: \(error)")
    }
    package static func moreFailures(_ count: Int) -> String { pick(" 외 \(count)건", " and \(count) more") }
    package static func projectsPartial(_ detail: String) -> String {
        pick("일부 프로젝트를 불러오지 못했습니다. \(detail)", "Couldn’t load some projects. \(detail)")
    }
    package static func statusUnknown(_ reason: String) -> String {
        pick("\(reason) GitHub 상태를 확인할 수 없습니다. 새로고침해 주세요.",
             "\(reason) Can’t confirm GitHub status. Refresh.")
    }
    package static func fieldUnchanged(message: String, field: String, value: String) -> String {
        pick("\(message) 현재 \(field) 값은 ‘\(value)’입니다.", "\(message) Current \(field) is “\(value)”.")
    }
    package static func valuesUnchanged(message: String, values: String) -> String {
        pick("\(message) 현재 값은 \(values)입니다.", "\(message) Current values are \(values).")
    }
    package static func excludedFromTotals(title: String, error: String) -> String {
        pick("\(title) · 집계에서 제외했습니다. \(error)", "\(title) · excluded from totals. \(error)")
    }
    package static func partialMissing(_ missing: String) -> String {
        pick("부분 조회 · 읽기 전용 · \(missing) 확인 불가", "Partial load · read only · can’t read \(missing)")
    }
    package static func andJoin() -> String { pick(" 및 ", " and ") }
    package static func saveFailedRetry() -> String {
        pick(" GitHub에서 반영 여부를 확인한 뒤 다시 시도하세요.", " Check GitHub, then try again.")
    }
    package static func projectScopeHint(oauth: Bool) -> String {
        oauth
            ? pick(" 프로젝트 읽기 권한(read:project)이 필요합니다.", " Project read access (read:project) is required.")
            : pick(" 조직 Projects 읽기 권한을 확인해 주세요.", " Check organization Projects read access.")
    }
    package static func relationReadOnly(_ warning: String) -> String {
        pick("\(warning) 이 영역은 읽기 전용입니다.", "\(warning) This section is read only.")
    }
    package static func unlinkMessage(_ description: String) -> String {
        pick("\(description)\n\n두 이슈는 그대로 유지됩니다.", "\(description)\n\nBoth issues stay as they are.")
    }
}
