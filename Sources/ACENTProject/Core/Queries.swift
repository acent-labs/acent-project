import Foundation

package enum Q {
    package static let viewer = """
    query { viewer { id login organizations(first: 100) { nodes { id login } } } }
    """

    private static let repoFragment = """
    fragment R on Repository {
      id name nameWithOwner owner { login __typename } description url homepageUrl
      isPrivate isArchived isFork stargazerCount pushedAt hasIssuesEnabled viewerCanCreateIssues
      primaryLanguage { name color }
      defaultBranchRef { name target { ... on Commit { statusCheckRollup { state } } } }
      issues(states: OPEN) { totalCount }
      pullRequests(states: OPEN) { totalCount }
      repositoryTopics(first: 10) { nodes { topic { name } } }
    }
    """

    package static let viewerRepos = """
    query($after: String) {
      viewer {
        repositories(first: 100, after: $after, ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], orderBy: {field: PUSHED_AT, direction: DESC}) {
          pageInfo { hasNextPage endCursor }
          nodes { ...R }
        }
      }
    }
    """ + repoFragment

    package static let orgRepos = """
    query($o: String!, $after: String) {
      organization(login: $o) {
        repositories(first: 100, after: $after, orderBy: {field: PUSHED_AT, direction: DESC}) {
          pageInfo { hasNextPage endCursor }
          nodes { ...R }
        }
      }
    }
    """ + repoFragment

    private static let searchNodes = """
    nodes {
      ... on Issue { kind: __typename id title number url updatedAt state repository { nameWithOwner } author { login } assignees(first: 4) { nodes { login } } }
      ... on PullRequest { kind: __typename id title number url updatedAt state isDraft reviewDecision mergeable repository { nameWithOwner } author { login } assignees(first: 4) { nodes { login } } commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }
    }
    """

    package static let dashboard = """
    query($a: String!, $b: String!, $c: String!) {
      review: search(query: $a, type: ISSUE, first: 100) { pageInfo { hasNextPage endCursor } issueCount \(searchNodes) }
      mine: search(query: $b, type: ISSUE, first: 100) { pageInfo { hasNextPage endCursor } issueCount \(searchNodes) }
      assigned: search(query: $c, type: ISSUE, first: 100) { pageInfo { hasNextPage endCursor } issueCount \(searchNodes) }
    }
    """

    package static let moreSearch = """
    query($query: String!, $after: String!) {
      search(query: $query, type: ISSUE, first: 100, after: $after) {
        pageInfo { hasNextPage endCursor } issueCount \(searchNodes)
      }
    }
    """

    package static let repoWork = """
    query($o: String!, $n: String!) {
      repository(owner: $o, name: $n) {
        issues(first: 30, states: OPEN, orderBy: {field: UPDATED_AT, direction: DESC}) {
          totalCount
          nodes { kind: __typename id number title url updatedAt state author { login } assignees(first: 3) { nodes { login } } labels(first: 4) { nodes { name color } } comments { totalCount } }
        }
        pullRequests(first: 30, states: OPEN, orderBy: {field: UPDATED_AT, direction: DESC}) {
          totalCount
          nodes { kind: __typename id number title url updatedAt state isDraft reviewDecision mergeable headRefName baseRefName additions deletions author { login } assignees(first: 3) { nodes { login } } commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }
        }
      }
    }
    """

    private static let projectFragment = """
    fragment P on ProjectV2 {
      id number title shortDescription url closed updatedAt
      items { totalCount }
      repositories(first: 20) { nodes { nameWithOwner } }
    }
    """

    package static let projects = """
    query($after: String, $orgAfter: String) {
      viewer {
        projectsV2(first: 50, after: $after, orderBy: {field: UPDATED_AT, direction: DESC}) {
          pageInfo { hasNextPage endCursor } nodes { ...P }
        }
        organizations(first: 50, after: $orgAfter) {
          pageInfo { hasNextPage endCursor }
          nodes {
            id login projectsV2(first: 40, orderBy: {field: UPDATED_AT, direction: DESC}) {
              pageInfo { hasNextPage endCursor } nodes { ...P }
            }
          }
        }
      }
    }
    """ + projectFragment

    package static let orgProjects = """
    query($login: String!) {
      organization(login: $login) {
        id login
        projectsV2(first: 40, orderBy: {field: UPDATED_AT, direction: DESC}) {
          pageInfo { hasNextPage endCursor } nodes { ...P }
        }
      }
    }
    """ + projectFragment

    package static let moreOrgProjects = """
    query($id: ID!, $after: String!) {
      node(id: $id) {
        ... on Organization {
          id login projectsV2(first: 40, after: $after, orderBy: {field: UPDATED_AT, direction: DESC}) {
            pageInfo { hasNextPage endCursor } nodes { ...P }
          }
        }
      }
    }
    """ + projectFragment

    package static let updateStatus = """
    mutation UpdateStatus($input: UpdateProjectV2ItemFieldValueInput!) {
      updateProjectV2ItemFieldValue(input: $input) { projectV2Item { id } }
    }
    """

    package static let clearField = """
    mutation ClearField($input: ClearProjectV2ItemFieldValueInput!) {
      clearProjectV2ItemFieldValue(input: $input) { projectV2Item { id } }
    }
    """

    package static let projectDetail = """
    query($id: ID!, $after: String) {
      node(id: $id) {
        ... on ProjectV2 {
          id number title shortDescription url closed viewerCanUpdate
          owner { ... on User { login } ... on Organization { login } }
          repositories(first: 50) { nodes { nameWithOwner } }
          fields(first: 100) {
            pageInfo { hasNextPage endCursor }
            nodes {
              ... on ProjectV2SingleSelectField { id name dataType options { id name color } }
              ... on ProjectV2Field { id name dataType }
              ... on ProjectV2IterationField {
                id name dataType
                configuration {
                  iterations { id title startDate duration }
                  completedIterations { id title startDate duration }
                }
              }
            }
          }
          items(first: 100, after: $after) {
            pageInfo { hasNextPage endCursor }
            nodes {
              id type isArchived updatedAt
              fieldValues(first: 100) {
                pageInfo { hasNextPage endCursor }
                nodes {
                  ... on ProjectV2ItemFieldSingleSelectValue { optionId field { ... on ProjectV2SingleSelectField { id } } }
                  ... on ProjectV2ItemFieldDateValue { date field { ... on ProjectV2Field { id } } }
                  ... on ProjectV2ItemFieldTextValue { text field { ... on ProjectV2Field { id } } }
                  ... on ProjectV2ItemFieldNumberValue { number field { ... on ProjectV2Field { id } } }
                  ... on ProjectV2ItemFieldIterationValue { iterationId title startDate duration field { ... on ProjectV2IterationField { id } } }
                }
              }
              content {
                ... on DraftIssue { kind: __typename title }
                ... on Issue { kind: __typename id title number url state updatedAt repository { nameWithOwner } assignees(first: 30) { nodes { login } } labels(first: 100) { nodes { name color } } }
                ... on PullRequest { kind: __typename id title number url state isDraft updatedAt repository { nameWithOwner } assignees(first: 30) { nodes { login } } }
              }
              activity: content {
                ... on DraftIssue { id }
                ... on Issue { id issueDependenciesSummary { blockedBy } }
                ... on PullRequest { id reviewDecision commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } }
              }
            }
          }
        }
      }
    }
    """
}
