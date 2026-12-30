---
name: troubleshooting
description: Causes of failed OIDC publishes and failed npm trust commands
metadata:
  tags: npm, trusted-publishing, oidc, troubleshooting, errors, provenance
---

## Goal

Find why a tokenless publish or an `npm trust` command failed.

npm does not validate a trusted publisher when it is saved, so most mistakes surface as an authentication error at publish time. Check the list in order.

## `npm publish` fails in the workflow

Typical messages: `404 Not Found - PUT https://registry.npmjs.org/<pkg>`, `ENEEDAUTH`, `401 Unauthorized`, or "Unable to authenticate".

| Check | How |
|-------|-----|
| The job has `id-token: write` | Read the workflow. A top-level `permissions` block is overridden by a job-level one |
| npm is 11.5.1 or later | Add `npm --version` to the job. Node.js 22 ships an older npm; upgrade it in the job |
| Node.js is 22.14.0 or later | `node --version` |
| The runner is GitHub-hosted | `runs-on` is not a self-hosted label |
| The trust names this workflow file | `npm trust list <pkg>`. File name only, exact case, `.yml` versus `.yaml` |
| The trust names this repository | Exact owner and name. A renamed or transferred repository needs a new trust |
| The trust names the environment, if any | The job must declare the same `environment:` |
| The trust has not expired | A trust unused for 2 days after creation is dead. Revoke it and create it again |
| The trust allows `npm publish` | One created with `--allow-stage-publish` only does not |
| `repository.url` matches | Compare `package.json` with the GitHub URL |
| The caller is the trusted workflow | With `workflow_call`, npm checks the calling workflow's file name |
| No stale token is in the way | Remove `NODE_AUTH_TOKEN` and `NPM_TOKEN` from the publish step |
| The package name is the trusted one | In a multi-package release, every package needs its own trust |

## Some packages published, then one failed

Usual with per-platform packages when a new target was added without setting up its package.

1. Run the setup script again. It creates and trusts only what is missing.
2. Publish the missing packages at the same version. Published versions cannot be republished, so make the publish loop skip them:

   ```bash
   name=$(node -p "require('./package.json').name")
   version=$(node -p "require('./package.json').version")
   if npm view "${name}@${version}" version >/dev/null 2>&1; then
     echo "${name}@${version} is already published"
   else
     npm publish --access public --tag "$NPM_TAG"
   fi
   ```

3. If the root package went out without a working platform package, release a new patch version rather than trying to repair the old one.

## `npm trust` fails on your machine

| Symptom | Cause |
|---------|-------|
| `Unknown command: "trust"` | npm older than 11.15.0. Run `npm install -g npm@latest` |
| `401` | The session is a token that cannot manage packages, or it expired. Run `npm login` |
| `404` for the package | The package does not exist yet. Publish the placeholder first |
| `403` | The account is not a maintainer of the package, or 2FA is not enabled on the account |
| Refused because a trust exists | `npm trust list <pkg>`, then `npm trust revoke <pkg> --id=<id>`, then create the new one |

## Provenance is missing

Provenance is generated only when all three hold: the publish used OIDC, the repository is public, and the package is public. A private repository publishes without it. Check that provenance is not turned off by `NPM_CONFIG_PROVENANCE=false`, `provenance=false` in `.npmrc`, or `publishConfig.provenance` in `package.json`.

## The placeholder shows up as `latest`

Expected until the first real release: npm sets `latest` on the first version of any package. After the release, confirm with `npm view <pkg> dist-tags`. The leftover `bootstrap` tag can be removed with `npm dist-tag rm <pkg> bootstrap`.

## The release commit cannot be pushed

The default `GITHUB_TOKEN` cannot push to a branch protected by required pull requests. This fails before anything is published, so nothing needs cleaning up. See "Protected default branch" in [release-workflow.md](release-workflow.md).
