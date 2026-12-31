---
name: npm-trusted-publishing
description: Sets up npm trusted publishing (OIDC) so a GitHub Actions workflow publishes packages without an npm token, with provenance. Use when the user wants to publish to npm from CI, remove `NPM_TOKEN` secrets, add a release or publish workflow, configure `npm trust`, enable provenance, bootstrap a brand-new package for tokenless publishing, or fix OIDC publish errors (404/401/ENEEDAUTH on `npm publish` in Actions). Also covers the optional case of native addons shipped as prebuilt per-platform packages with napi-rs or napi-blood. Includes a reusable bash script that creates placeholder packages and registers the trusted publisher.
metadata:
  tags: npm, publishing, trusted-publishing, oidc, provenance, github-actions, release, napi-rs, napi-blood, prebuilt-binaries
---

## When to use

Use this skill when you need to:
- Publish an npm package from GitHub Actions without a long-lived token
- Replace an existing `NPM_TOKEN` based release workflow
- Set up a new package, which does not exist on npm yet, for tokenless publishing
- Add provenance attestations to published packages
- Debug a failing OIDC publish
- Release a native addon as a root package plus prebuilt per-platform packages (optional, see below)

## How it works

npm trusts one specific workflow file in one specific repository to publish a package. During the workflow run, the npm CLI exchanges a GitHub OIDC token for a short-lived publish credential. There is no secret to store, rotate, or leak.

Three things must line up:

1. **npm side**: the package exists and has a trusted publisher naming the repository and the workflow file.
2. **Workflow side**: the job has `id-token: write`, runs on a GitHub-hosted runner, and uses npm 11.5.1 or later on Node.js 22.14.0 or later.
3. **Package side**: `repository.url` in `package.json` matches the GitHub repository exactly.

npm does not check the configuration when you save it. A mistake shows up only when the workflow publishes.

## Quick start

1. Add the release workflow as `.github/workflows/publish.yml` and merge it to the default branch. See [rules/release-workflow.md](rules/release-workflow.md).
2. From the repository root, run the setup script. It asks for your npm 2FA code:

   ```bash
   ./scripts/setup-trusted-publishing.sh
   ```

   Copy [scripts/setup-trusted-publishing.sh](scripts/setup-trusted-publishing.sh) into the repository first, or run it from where this skill is installed.
3. Run the workflow within 2 days. A trust that is not used in that time expires.

   ```bash
   gh workflow run publish.yml -f version=0.1.0
   ```

Steps 2 and 3 in one command:

```bash
./scripts/setup-trusted-publishing.sh --run -f version=0.1.0
```

## How to use

Read the rule files that apply:

- [rules/setup.md](rules/setup.md) - Requirements, the setup script and its options, the same steps by hand, and locking down tokens afterwards
- [rules/release-workflow.md](rules/release-workflow.md) - A release workflow for GitHub Actions, and what each part is for
- [rules/prebuilt-binaries.md](rules/prebuilt-binaries.md) - Optional: native addons published as per-platform packages with napi-rs or napi-blood
- [rules/troubleshooting.md](rules/troubleshooting.md) - Publish errors and their causes

## Core principles

- **No tokens**: do not add `NPM_TOKEN` or `NODE_AUTH_TOKEN` to a workflow that publishes with OIDC. Delete the old secret once the first tokenless release works.
- **The human does the npm side**: registering a trusted publisher needs an interactive npm login and a 2FA code. Prepare everything else, then hand over one command to run. Do not ask for tokens or one-time codes.
- **Placeholders for new packages**: a package must exist before it can trust a workflow. Publish a `0.0.0-bootstrap.0` placeholder rather than a real first release from a laptop.
- **Verify before publishing**: a published version cannot be replaced. Pack the package and install the tarball in a clean project inside the workflow, before `npm publish`.
- **Offer a dry run**: give the workflow a `dry_run` input that does everything except push, publish, and release.
- **Prebuilt binaries are optional**: a pure JavaScript package needs none of that machinery. Add per-platform packages only for native addons.

## Asking before acting

Publishing is public and cannot be undone. Before running the setup script without `--dry-run`, or starting a release workflow that is not a dry run, confirm with the user. Creating the workflow file, the script, and the documentation needs no confirmation.
