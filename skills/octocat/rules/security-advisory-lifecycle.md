---
name: security-advisory-lifecycle
description: Read and change repository security advisory (GHSA) states and manage advisory collaborators using the GitHub REST API
metadata:
  tags: github, gh-cli, security-advisories, ghsa, private-vulnerability-reporting, lifecycle, triage, accept, collaborators
---

# Repository security advisory lifecycle

Only change an advisory's state when the user explicitly requests that action. A request to analyze or triage a report does not by itself authorize accepting, closing, or publishing it. Read the advisory and its accessible discussion first ([comments workflow](security-advisory-comments.md)). Follow the project's triage policy: if it requires a separate reporter and triager, defer your own reports to an authorized reviewer.

```
private report ──► triage ──accept──► draft ──publish──► published
                     │                  │
                     └──────close───────┴──► closed
```

| State | How it gets there | Visibility |
|---|---|---|
| `triage` | A private vulnerability report (`POST /repos/{owner}/{repo}/security-advisories/reports`) | Private: maintainers, reporter, advisory collaborators |
| `draft` | A maintainer accepts a triage report or creates an advisory directly (`POST /repos/{owner}/{repo}/security-advisories`) | Private; `published_at` stays `null` |
| `published` | A maintainer publishes a draft | Public, and reviewed for the GitHub Advisory Database |
| `closed` | A maintainer closes a triage report or draft that is not a vulnerability or will not be pursued | Private; `closed_at` is set and `published_at` stays `null` |
| `withdrawn` | Set by GitHub, not by the maintainer | Read-only; `withdrawn_at` is set |

## Reading the state

```bash
repo='OWNER/REPO'
ghsa='GHSA-xxxx-xxxx-xxxx'
base="repos/$repo/security-advisories/$ghsa"
headers=(-H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28')

gh api "$base" "${headers[@]}" --jq '{state, submission, private_fork: (.private_fork.full_name // null), created_at, published_at, closed_at, withdrawn_at}'

# The list filter accepts triage, draft, published, and closed (not withdrawn).
gh api "repos/$repo/security-advisories?state=triage&per_page=100" "${headers[@]}" --paginate \
  --jq '.[] | {ghsa_id, summary, created_at}'
```

Confirm the advisory is accessible before any mutation. Stop on access denial and report the limitation; do not broaden token permissions automatically. Repository roles and token permissions both matter. The recorded live tests used an OAuth token with `repo`; check the specific endpoint in the [REST reference](https://docs.github.com/en/rest/security-advisories/repository-advisories) for eligible roles and permissions, including **Repository security advisories** read/write permissions for supported fine-grained tokens. Alternative token types and permissions were not live-tested.

## Changing the state

`PATCH /repos/{owner}/{repo}/security-advisories/{ghsa_id}` accepts only `draft`, `closed`, and `published` as `state` values. Accept a private report by setting `state=draft`, not `state=triage`. Accepting sets `submission.accepted` on the report and keeps it unpublished.

```bash
# triage -> draft, only when authorized to accept the report.
gh api --method PATCH "$base" "${headers[@]}" -f state=draft

# triage or draft -> closed, only when authorized to close it.
gh api --method PATCH "$base" "${headers[@]}" -f state=closed
```

- Before closing a report, explain the decision in an [advisory comment](security-advisory-comments.md) if authorized to post one.
- A closed draft can be reopened with `state=draft`; reopening a closed triage report was not live-tested.
- Read the advisory back after each change and report its new `state`.
- Creating a [temporary private fork](security-advisory-private-fork-prs.md) requires separate authorization and does not change the advisory's state.

### Closing a duplicate report

Use the API to close triage reports, including duplicates, invalid reports, or reports that will not be pursued. Before calling a report a duplicate, check accessible repository advisories across the supported state filters and compare the underlying issue, affected code, and impact. Matching titles are not enough.

1. If authorized to post a comment, thank the reporter, explain that an earlier report covers the same issue, and ask them to keep the details private while it remains unpublished. Mention fix progress only if confirmed.
2. If the earlier advisory is unpublished, do not reveal its GHSA ID, its reporter, or its private fork to the duplicate's reporter.
3. When authorized to close the duplicate, set `state=closed` and read it back. Closing the duplicate does not change the earlier advisory or its credits.

## Adding and removing collaborators

Only grant or revoke access when explicitly authorized for the specified users or teams. Advisory collaborators get write access to the advisory and its temporary private fork. Check the caller's repository role and token permissions against the linked REST reference; an eligible repository or organization owner, administrator, or security manager still needs a token permitted to update the advisory.

Use the advisory's existing `PATCH` endpoint with `collaborating_users` (GitHub usernames) or `collaborating_teams` (team slugs). The REST reference and OpenAPI description do not document a separate `/collaborators` endpoint.

Each supplied array replaces that list. First read the current lists, then send all entries you want to keep plus any authorized additions. Omit the field for a list you are not changing; `[]` clears it. Stop if the current list is unavailable rather than assuming it is empty.

```bash
# Read the current user logins and team slugs from the advisory.
gh api "$base" "${headers[@]}" --jq '{collaborating_users, collaborating_teams}'

# Example: add one user while retaining the existing user and leaving teams unchanged.
# Replace these placeholders with the verified complete list of user logins.
gh api --method PATCH "$base" "${headers[@]}" --input - <<'EOF'
{"collaborating_users":["existing-user","new-user"]}
EOF

# Confirm both lists after the change.
gh api "$base" "${headers[@]}" --jq '{collaborating_users, collaborating_teams}'
```

To remove a collaborator, send the complete replacement list without that user or team. Removing a user from the repository or organization can also remove their advisory access.

## Publishing is public and one-way

Never publish unless the user explicitly authorizes disclosure of that advisory. Verify that the public text is ready ([writing an advisory for publication](security-advisory-writing.md)), the fix is released, `vulnerabilities[].patched_versions` is accurate, and any private-fork fix PRs have been merged upstream before running:

```bash
gh api --method PATCH "$base" "${headers[@]}" -f state=published
```

Publishing discloses the advisory, submits it for the GitHub Advisory Database (which can trigger Dependabot alerts), and deletes the temporary private fork. Maintainers cannot unpublish; contact GitHub Support if an advisory was published in error.

## Guardrails

- Keep unpublished report details and discussion out of public issues, PRs, logs, commit messages, and tracked fixtures.
- Do not request a CVE as part of triage. The CVE request endpoint works only for public repositories; follow the project's Security Team or CNA process and require explicit authorization.
- Do not create test advisories, forks, or comments without explicit approval; cleanup is limited. Never publish a test advisory.

## Verification boundary

The state model and endpoint limits were checked against the [REST reference](https://docs.github.com/en/rest/security-advisories/repository-advisories), [OpenAPI description](https://github.com/github/rest-api-description), and GitHub's docs on [managing private reports](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/managing-privately-reported-security-vulnerabilities) and [publishing](https://docs.github.com/en/code-security/security-advisories/working-with-repository-security-advisories/publishing-a-repository-security-advisory).

The October 2 and 17, 2026 live tests on synthetic advisories in `mcollina/skills` used `gh` with an OAuth token carrying `repo`. Direct creation produced a draft; closing set `closed_at` and left `published_at` null; reopening cleared `closed_at`. Attempting to set `triage` or `withdrawn` returned `422`, and an admin's attempt to submit a private report to their own repository returned `403`.

On November 16, 2026, a live run with the same token and headers added a triage comment to a duplicate private report and transitioned it from `triage` to `closed`. Reading it back confirmed `closed_at` was set and the comment was retained. Accepting a triage report as a draft, reopening a closed triage report, and publishing were not live-tested.

On December 9, 2026, a live run with an OAuth token carrying `repo` verified that PATCHing `collaborating_users` on a draft advisory added users while retaining existing collaborators. The test did not verify team changes, removal, or alternate token permissions.
