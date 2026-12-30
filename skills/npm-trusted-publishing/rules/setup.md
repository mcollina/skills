---
name: setup
description: One-time npm setup for trusted publishing, with the reusable script or by hand
metadata:
  tags: npm, trusted-publishing, oidc, npm-trust, setup, 2fa, bash
---

## Goal

Make npm trust a GitHub Actions workflow to publish one or more packages. This is done once per package.

## Requirements

| What | Requirement |
|------|-------------|
| npm CLI on your machine | 11.15.0 or later, for `npm trust` |
| npm account | 2FA enabled, and allowed to publish the packages |
| npm login | An interactive `npm login`. Granular tokens that bypass 2FA are refused by `npm trust` |
| Repository | On GitHub, with the workflow file in `.github/workflows/` |
| `package.json` | `repository.url` matching the GitHub repository exactly |
| CI | GitHub-hosted runners. Self-hosted runners are not supported |
| GitHub CLI | Only for the script's `--run` option |

Check the `repository` field before anything else:

```json
{
  "repository": {
    "type": "git",
    "url": "git+https://github.com/OWNER/REPO.git"
  }
}
```

## With the script

[`scripts/setup-trusted-publishing.sh`](../scripts/setup-trusted-publishing.sh) does the whole npm side. Run it from the root of the repository:

```bash
./scripts/setup-trusted-publishing.sh
```

For each package it:

1. Logs in with `npm login` if there is no session.
2. Publishes a placeholder `0.0.0-bootstrap.0`, with the dist-tag `bootstrap`, when the package is not on npm yet.
3. Registers the workflow as the trusted publisher with `npm trust github`.

Steps that are already done are skipped, so run it again after a failure.

### Options

| Option | Default | Meaning |
|--------|---------|---------|
| `package...` | Name in `./package.json`, plus names in `./npm/*/package.json` | Packages to set up |
| `--repo <owner/repo>` | Repository of the current directory | Repository that publishes |
| `--workflow <file>` | `publish.yml` | Workflow file name, without a path |
| `--environment <name>` | none | Also require this GitHub environment |
| `--stage-only` | off | Allow `npm stage publish` only, not `npm publish` |
| `--run` | off | Start the workflow afterwards and wait for it |
| `-f <key=value>` | none | Workflow input for `--run`. Repeatable |
| `--ref <ref>` | default branch | Branch or tag for `--run` |
| `--dry-run` | off | Pass `--dry-run` to npm and do not start the workflow |

### Examples

A single package released by `release.yml`:

```bash
./scripts/setup-trusted-publishing.sh --workflow release.yml
```

Several packages from one repository, such as a monorepo:

```bash
./scripts/setup-trusted-publishing.sh @scope/core @scope/cli @scope/plugin
```

Set up and release in one go:

```bash
./scripts/setup-trusted-publishing.sh --run -f version=0.1.0
```

See what it would do:

```bash
./scripts/setup-trusted-publishing.sh --dry-run
```

### Adopting the script in a repository

Copy it to `scripts/setup-trusted-publishing.sh`, keep it executable, and reference it from the release documentation. It has no project-specific values, so it needs no editing. If the project always uses the same options, wrap them in an npm script or document the exact command.

## By hand

The same steps, for one package.

### 1) Create the package if it is new

```bash
mkdir /tmp/placeholder && cd /tmp/placeholder
cat > package.json <<'JSON'
{
  "name": "PACKAGE",
  "version": "0.0.0-bootstrap.0",
  "description": "Placeholder; see https://github.com/OWNER/REPO",
  "repository": { "type": "git", "url": "git+https://github.com/OWNER/REPO.git" }
}
JSON
npm publish --access public --tag bootstrap
```

npm points `latest` at the first version of a new package whatever tag is given. The first real release moves it.

### 2) Register the trusted publisher

```bash
npm trust github PACKAGE --file publish.yml --repo OWNER/REPO --allow-publish -y
```

- `--file` is the file name only. Not `.github/workflows/publish.yml`.
- All values are case-sensitive.
- One of `--allow-publish` or `--allow-stage-publish` is required.
- Add `--environment NAME` to require a GitHub environment, for example one with required reviewers.
- Wait 2 seconds between calls when doing several packages.

The npm website has the same form under the package's **Settings**, in **Trusted Publisher**.

### 3) Inspect or replace

```bash
npm trust list PACKAGE
npm trust revoke PACKAGE --id=TRUST_ID
```

A trust cannot be edited. To change the repository, the workflow file, or the environment, revoke it and create a new one.

## After the first tokenless release

1. Check that provenance is there: `npm view PACKAGE --json | grep -A3 attestations`, or look for the provenance badge on the package page.
2. On npmjs.com, open the package's **Settings**, then **Publishing access**, select **Require two-factor authentication and disallow tokens**, and save. Trusted publishing keeps working; tokens stop working.
3. Delete the `NPM_TOKEN` secret from the repository and revoke the token on npm.
4. Optionally deprecate the placeholder: `npm deprecate PACKAGE@0.0.0-bootstrap.0 "placeholder"`.

## Rules to keep in mind

- **2 day limit**: a new trust must complete its first successful publish within 2 days. After that it expires and cannot be used or edited. Revoke it and create it again.
- **Rename means redo**: renaming the workflow file or moving the repository breaks the trust.
- **Caller, not callee**: when the publish job lives in a reusable workflow called with `workflow_call`, npm checks the name of the calling workflow. Register that one, and grant `id-token: write` in both.
- **Private repositories**: publishing works, but no provenance is generated.
