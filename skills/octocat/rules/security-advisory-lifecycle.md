---
name: security-advisory-lifecycle
description: Move repository security advisories through their lifecycle (triage -> draft -> published/closed) and create the temporary private fork repo, using the GitHub REST API
metadata:
  tags: github, gh-cli, security-advisories, ghsa, private-vulnerability-reporting, triage, accept, private-fork
---

# Repository security advisory lifecycle

Use `gh api` to transition an advisory's state and to create the temporary private fork repository used to collaborate on a fix. These are distinct from advisory comments (see [security-advisory-comments.md](security-advisory-comments.md)).

Only change state or create a fork when the user explicitly requests that action. A request to analyze or triage a report does not by itself authorize accepting, closing, publishing, or creating a fork. Read the advisory and accessible discussion first, following [security-advisory-comments.md](security-advisory-comments.md).

All paths are relative to `https://api.github.com`. The examples use Bash. Use the standard JSON Accept header:

```bash
headers=(-H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28')
base="repos/OWNER/REPO/security-advisories/GHSA-xxxx-xxxx-xxxx"
```

## Advisory states

A private vulnerability report's advisory starts in `triage`. The `state` field you can set via `PATCH` is one of `published`, `closed`, or `draft`; `triage` is assigned automatically and is not settable directly.

| State | Meaning |
|---|---|
| `triage` | Reported, awaiting maintainer triage (read-only). |
| `draft` | **Accepted.** Maintainer is preparing the fix; the advisory stays private with `published_at: null`. |
| `published` | Publicly disclosed. |
| `closed` | Rejected / not a vulnerability, or withdrawn. |

**"Accepting" a private report is `state: draft`.** Moving from `triage` to `draft` flips the advisory's `submission.accepted` to `true` while leaving `published_at` null (not yet disclosed). The Advisory response also exposes `private_fork` (the linked temp fork, or null) and `closed_at`.

## Update / transition the advisory

```bash
# Accept a triage report and start preparing a fix (stays private).
gh api --method PATCH "$base" "${headers[@]}" -f state=draft

# Reject a report (not a vulnerability).
gh api --method PATCH "$base" "${headers[@]}" -f state=closed

# Publish only when disclosure is authorized and the fix is released.
gh api --method PATCH "$base" "${headers[@]}" -f state=published
```

`PATCH` also accepts `summary`, `description`, `severity` (`critical`/`high`/`medium`/`low`/`null`), `cvss_vector_string`, `cve_id`, `vulnerabilities`, `cwe_ids`, `credits`, `collaborating_users`, and `collaborating_teams` (send full arrays to replace). Verify with a follow-up `GET`:

```bash
gh api "$base" "${headers[@]}" --jq '{state, severity, submission, private_fork: (.private_fork.full_name // null), published_at, closed_at}'
```

## Create the temporary private fork

```bash
# Create a temporary private fork to collaborate on the fix (async).
gh api --method POST "$base/forks" "${headers[@]}"
```

- Returns **202 Accepted**; the fork is created asynchronously and may take up to **5 minutes** before it is usable.
- The fork is named `{repo}-ghsa-{ghsa_id}` and owned by the repository's owner (e.g. `fastify/fastify-ghsa-389g-gv7q-r4x8`); the advisory's `private_fork.full_name` links back to it.
- On `POST /repos/{owner}/{repo}/security-advisories` (create) and on `/reports` (privately report), the `start_private_fork` boolean starts the same fork.
- GitHub lists the fork under `fork: true` only once the async fork is fully realized; immediately after creation `fork` may read `false` and `parent` may be `null`. Trust the advisory's `private_fork` field, not an early `GET` of the repo.

## Access and permissions

- The authenticated user must be a security manager or administrator of the repository, or a collaborator on the advisory.
- OAuth app tokens / classic PATs use the `repo` scope. Fine-grained tokens use the **Repository security advisories** permission (read for retrieval, write for mutations), not OAuth scopes. Check the specific endpoint's requirements in the [REST reference](https://docs.github.com/en/rest/security-advisories/repository-advisories); alternative token types and permissions were not live-tested in this review.
- Confirm the advisory is accessible before mutating: `gh api "$base" "${headers[@]}" --jq '.state'`. Stop on access denial and report the limitation; do not broaden token permissions automatically.

## Guardrails

- **Follow the project's triage policy.** If it requires separate reporters and triagers, do not accept your own report; defer to an authorized second reviewer. Do not present this separation as a universal GitHub API requirement.
- **Keep unpublished reports private.** Do not copy advisory text, PoC, or discussion into public issues, PRs, commit messages, or tracked fixtures unless disclosure is authorized.
- **Never request a CVE on a private repo** — `POST /repos/{owner}/{repo}/security-advisories/{ghsa_id}/cve` only works for public repositories, and CVE assignment is handled by the project's Security Team / CNA (e.g. OpenJS). Do not request a CVE as part of triage.
- **Do not create a test advisory or a disposable fork without explicit approval**; advisory and fork cleanup is limited, and comment deletion is unsupported.
- **Do not PATCH `published` speculatively.** Only publish after the fix is released and disclosure is authorized.
- If an unauthorized action is needed, report the verification limit and get explicit approval rather than forcing it.

## Verification boundary

This review checked local documentation structure and command syntax, not live advisory transitions or fork creation. Confirm current endpoint semantics in the linked REST reference before use; do not create persistent test data solely to validate this guidance without explicit approval.
