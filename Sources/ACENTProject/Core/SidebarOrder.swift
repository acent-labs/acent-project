import Foundation

/// 사이드바 저장한 보기·프로젝트 순서 (#98). 이 Mac의 UserDefaults에만 저장한다.
package enum SidebarOrder {
    /// 저장된 순서를 유지하고, 새로 생긴 항목은 끝에 붙이며, 사라진 항목은 뺀다.
    package static func restore(saved: [String], current: [String]) -> [String] {
        let present = Set(current)
        var seen = Set<String>()
        var result: [String] = []
        for id in saved where present.contains(id) && seen.insert(id).inserted {
            result.append(id)
        }
        for id in current where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    /// `from` 위치 항목을 `to` 위치 항목 자리로 옮긴다. 같은 자리면 그대로 둔다.
    package static func move(_ ids: [String], from: Int, to: Int) -> [String] {
        guard ids.indices.contains(from), ids.indices.contains(to), from != to else { return ids }
        var next = ids
        let item = next.remove(at: from)
        next.insert(item, at: to)
        return next
    }

    /// 조직 필터로 일부만 보이는 목록을 재정렬할 때, 숨은 항목의 자리는 유지한다.
    package static func applyVisibleOrder(global: [String], visible: [String]) -> [String] {
        let visibleSet = Set(visible)
        var nextVisible = visible.makeIterator()
        return global.map { id in
            guard visibleSet.contains(id) else { return id }
            return nextVisible.next() ?? id
        }
    }

    /// 닫힌 프로젝트 ID를 순서에서 뺀다. 다시 열리면 새 항목처럼 목록 끝에 붙는다.
    package static func removingClosed(saved: [String], closedIDs: Set<String>) -> [String] {
        saved.filter { !closedIDs.contains($0) }
    }
}

package enum SidebarOrderStore {
    package static func projectKey(account: String) -> String {
        "sidebarProjectOrder.\(account.lowercased())"
    }

    package static func loadProjects(account: String, defaults: UserDefaults) -> [String] {
        guard !account.isEmpty else { return [] }
        return defaults.stringArray(forKey: projectKey(account: account)) ?? []
    }

    package static func saveProjects(_ ids: [String], account: String, defaults: UserDefaults) {
        guard !account.isEmpty else { return }
        defaults.set(ids, forKey: projectKey(account: account))
    }
}

/// 사이드바에서 숨긴 프로젝트. 계정별 UserDefaults에만 저장한다.
package enum SidebarHiddenStore {
    package static func projectKey(account: String) -> String {
        "sidebarHiddenProjects.\(account.lowercased())"
    }

    package static func loadProjects(account: String, defaults: UserDefaults) -> [String] {
        guard !account.isEmpty else { return [] }
        return defaults.stringArray(forKey: projectKey(account: account)) ?? []
    }

    package static func saveProjects(_ ids: [String], account: String, defaults: UserDefaults) {
        guard !account.isEmpty else { return }
        defaults.set(ids, forKey: projectKey(account: account))
    }
}
