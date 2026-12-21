---
name: security-advisory-writing
description: Write the public title, description, and metadata of a repository security advisory (GHSA) for publication, as opposed to the private vulnerability report
metadata:
  tags: github, gh-cli, security-advisories, ghsa, cve, disclosure, writing, publication
---

# Writing a security advisory for publication

A private report and a published advisory have different readers and different jobs. Do not publish the report.

| | Private report | Published advisory |
|---|---|---|
| Reader | Maintainers triaging and fixing | Users of the package, security teams, scanners |
| Job | Prove the bug and make it reproducible | Let a user decide: am I affected, how bad is it, what do I do |
| Content | Everything: PoC, payloads, code walkthrough, root-cause analysis, suggested fix, environment | Preconditions, mechanism in a sentence or two, consequence, fixed versions, workaround |
| Length | As long as it needs | About 700 to 2,000 characters |

The report stays in the advisory's history and discussion for maintainers. The public text is rewritten from it, usually from scratch.

These principles come from the published advisories of `fastify/fastify` and `nodejs/undici` (97 read in December 2026, plus the titles of 144 across the `fastify` organization). Since mid-2026 every one of them follows the shape below. Other projects may have their own house style; follow it where it exists.

## Title

Use `<package> vulnerable to <impact> via <trigger>`:

- `fastify vulnerable to authentication bypass via an early client disconnect during an async hook`
- `undici vulnerable to TLS certificate validation bypass via servername reused on cross-origin redirects`
- `@fastify/middie vulnerable to path-scoped middleware bypass via Unicode case folding`

Rules:

- Start with the package name as published on the registry (`@fastify/express`, not the repository name `fastify-express`). Narrow it when only one component is affected: `undici WebSocket client vulnerable to ...`.
- Name the impact as a class the reader already knows: Denial of Service, authentication bypass, validation bypass, cache poisoning, cross-user information disclosure, request smuggling, path traversal, CRLF injection.
- Name the trigger precisely enough to tell this advisory apart from its siblings. Packages collect many advisories of the same class; `Denial of Service via unhandled exception` is not a title, `Denial of Service via unhandled exception in stream() on request body errors` is.
- Aim for under 100 characters (median 87). No CVE id, no version numbers, no trailing period, no "critical" or other severity words.

## Body

Three sections in this order, with `###` headings, plus an optional fourth. This is GitHub's own advisory template, and readers and tooling expect it.

```markdown
### Impact

<what is affected, under which configuration, what an attacker can do>

### Patches

Upgrade to `<package>` `<version>` or later.

### Workarounds

<a concrete mitigation, or "There are no workarounds.">

### References

- <related advisory, specification, or documentation>
```

### Impact

This section carries the advisory. Write it as prose, one to three short paragraphs, answering in roughly this order:

1. **Which component and which configuration.** Lead with the precondition so unaffected users can stop reading: "When `fastify` is configured with a nonzero `handlerTimeout` and a route returns a streaming response, ...". Use the option and API names users type, in backticks.
2. **What goes wrong.** One or two sentences of mechanism at the level of observable behavior, not source code: "Fastify releases stream payloads only when the response finishes, and Node.js never reports an already closed `Http2ServerResponse` as finished, so the payload is never destroyed."
3. **Who the attacker is and what they control.** "An unauthenticated client", "a malicious or compromised origin", "the operator of one proxy". For a client library the attacker is usually the server, and saying so changes how readers rate the issue.
4. **The concrete consequence.** What the attacker gets, in terms of the application: the process exits, a protected handler runs, one user's cached response is served to another. Quantify when it helps ("a single request", "one response stalls the event loop for 100 to 200 ms at the default `maxHeaderSize`").
5. **What is not affected.** Defaults, sibling APIs, and other protocols that are safe: "The default `handlerTimeout: 0` is not affected.", "`fetch()` is not affected.", "HTTP/1.x responses are not affected." This is the most useful sentence for most readers and the one most often forgotten.
6. **Affected versions, when it is not obvious from the metadata.** Name the release that introduced the bug, whether it is a regression or an incomplete fix of an earlier advisory (link it), and any end-of-life line that is affected but will not be fixed.

State conditions honestly. If exploitation needs a non-default option, a specific composition order, or attacker access to the origin behind the proxy, say so plainly rather than implying every user is exposed. The CVSS vector must agree with the text.

### Patches

Lead with the action: `Upgrade to undici 6.29.2, 7.30.4, or 8.14.1.` Give one fixed version per supported release line, lowest first.

Optionally add one sentence on what changed in behavior, when users will notice it or need to act:

- A behavior change: "The numeric form of `trustProxy` is now disabled at runtime and removed from the TypeScript type union."
- A post-upgrade step: "Persistent stores such as `SqliteCacheStore` populated before upgrading may still hold cross-host entries and should be cleared."

Do not describe the diff, and never leave this section out. If no fix is available for a release line, say that.

### Workarounds

Give something a user can do today without upgrading: an option to set, a composition order, a hook to add, a proxy to put in front. Be specific (`Set allowH2: false`, `write the header names in lowercase`). If more than one exists, use a short list.

If there is none, write `There are no workarounds.` Do not invent a weak one, and do not restate "upgrade".

### References (optional)

Include only what helps a reader understand or verify:

- The earlier advisory and CVE when this is an incomplete fix, a regression, or the same defect class
- The relevant specification section (RFC, JSON Schema, WHATWG)
- The project documentation for the affected option
- The bug bounty report link when the project discloses those

Credit reporters through the advisory's `credits` field, not in prose.

## What to leave out

Everything below belongs in the report and its discussion, not in the published text:

- Proof-of-concept code, exploit payloads, raw requests, and reproduction output
- Line-by-line code walkthroughs, internal file paths, and line numbers. One short snippet is acceptable only when the vulnerable pattern is something users write themselves
- The suggested fix or the diff. The fix is public in the release; the advisory links versions, not code
- Triage history, the reporter's narrative, environment details, timelines
- Tables of previous CVEs, emoji, bold for emphasis, and words like "completely", "trivially", "zero complexity", "critical flaw"
- Contact boilerplate ("For more information, open an issue ...")

A published advisory that still has `### Summary`, `### Details`, and `### PoC` headings is a pasted report. Rewrite it before publishing.

## Style

- Plain present tense for the vulnerable behavior, and "now" for the fixed behavior: "`ProxyAgent` now copies the `headers` option before adding credentials."
- Backticks for package names in commands, options, functions, headers, error codes, and literal values.
- Full sentences, no headings below `###`, no nested lists. Use a list only for parallel conditions or alternative workarounds.
- Write each advisory to stand alone. A reader arrives from a Dependabot alert with no knowledge of the other advisories in the batch.
- One vulnerability per advisory. Split unrelated issues even when one patch fixes both, so each gets accurate versions, CWE, and severity.

## Metadata

The structured fields drive Dependabot alerts and the GitHub Advisory Database; the prose does not. Check them as carefully as the text.

| Field | Guidance |
|---|---|
| `vulnerabilities[]` | One entry per release line, each with `package.ecosystem`, `package.name`, `vulnerable_version_range` (for example `>= 7.0.0, < 7.30.4`), and `patched_versions`. Prefer separate entries over one range string joined with `;` |
| `vulnerable_version_range` | Start at the release that introduced the bug when known, not at `0`. It must match what the Impact section says |
| `cvss_vector_string` | Always set a vector, not only a severity label. Derive it from the conditions in the text: a non-default option or a race usually means `AC:H`; a client crash caused by a server is still `AV:N` |
| `cwe_ids` | One or two specific CWEs, such as CWE-248 for a crash on an uncaught exception, CWE-770 for unbounded allocation, CWE-295 for certificate validation, CWE-524 for cache disclosure. Avoid catch-alls like CWE-20 when a narrower one fits |
| `credits[]` | Reporter (`reporter` or `finder`), fix author (`remediation_developer`), and reviewers (`remediation_reviewer`), by GitHub login |

Before publishing, confirm that every version in the prose equals `patched_versions` and that each of those versions is actually released:

```bash
npm view <package> versions --json | jq -r '.[]' | grep -Fx '<version>'
```

## Updating the text with gh

Editing an advisory's public fields needs the same explicit authorization as any other advisory mutation; see the [lifecycle rules](security-advisory-lifecycle.md). Draft the text in a file outside the repository, show it to the user, and apply it only when asked. Keep the original report text: it remains visible to maintainers in the advisory's edit history, so do not paste it elsewhere.

```bash
repo='OWNER/REPO'
ghsa='GHSA-xxxx-xxxx-xxxx'
base="repos/$repo/security-advisories/$ghsa"
headers=(-H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28')

# Read the current text and metadata first.
gh api "$base" "${headers[@]}" \
  --jq '{state, summary, description, severity, cvss: .cvss.vector_string, cwe_ids, vulnerabilities, credits}'

# Replace title and description from a file; --input avoids shell quoting problems.
jq -n --arg summary '<package> vulnerable to <impact> via <trigger>' \
      --rawfile description /path/outside/repo/advisory.md \
      '{summary: $summary, description: $description}' |
  gh api --method PATCH "$base" "${headers[@]}" --input -
```

`vulnerabilities`, `cwe_ids`, `cvss_vector_string`, and `credits` are set the same way and each replaces the whole existing value, so send the complete array. Read the advisory back after the change. The PATCH commands in this section follow the [REST reference](https://docs.github.com/en/rest/security-advisories/repository-advisories#update-a-repository-security-advisory) and were not live-tested.

## Pre-publication checklist

- [ ] Title follows `<package> vulnerable to <impact> via <trigger>` and is distinguishable from sibling advisories
- [ ] Impact states the precondition, the attacker, the consequence, and what is not affected
- [ ] Patches names a released version for every supported line; Workarounds is concrete or says there are none
- [ ] No PoC, payload, code walkthrough, suggested fix, or report headings remain
- [ ] Versions in the prose match `vulnerabilities[]`; CVSS vector and CWE match the described conditions
- [ ] Credits are set
- [ ] Publishing itself is explicitly authorized ([lifecycle](security-advisory-lifecycle.md))

## Examples to imitate

- Precondition, mechanism, attacker, consequence, and exclusions in two paragraphs: [GHSA-7qrp-hgc9-5878](https://github.com/fastify/fastify/security/advisories/GHSA-7qrp-hgc9-5878)
- Short and complete for a simple crash: [GHSA-3qgw-9275-xf8w](https://github.com/fastify/fastify/security/advisories/GHSA-3qgw-9275-xf8w)
- Client-side issue where the attacker is the server, with a post-upgrade step: [GHSA-g489-q6j6-rh55](https://github.com/nodejs/undici/security/advisories/GHSA-g489-q6j6-rh55)
- Incomplete fix that links its parent advisory: [GHSA-389g-gv7q-r4x8](https://github.com/fastify/fastify/security/advisories/GHSA-389g-gv7q-r4x8)

A counter-example, published as the original report with Summary, Details, PoC, and a recommended fix but no Patches or Workarounds section: [GHSA-247c-9743-5963](https://github.com/fastify/fastify/security/advisories/GHSA-247c-9743-5963).
