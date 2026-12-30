---
name: release-workflow
description: GitHub Actions workflow that bumps the version, verifies the package, and publishes to npm with OIDC
metadata:
  tags: npm, trusted-publishing, github-actions, workflow, release, provenance, dry-run
---

## Goal

One manually started workflow that bumps the version, tags, publishes to npm without a token, and creates the GitHub release.

## The workflow

Save as `.github/workflows/publish.yml`. The file name is what npm trusts, so pick it once.

```yaml
name: Publish release

on:
  workflow_dispatch:
    inputs:
      version:
        description: 'Version number or patch, minor, major'
        required: true
        type: string
      prerelease:
        description: 'Release as pre-release'
        required: false
        type: boolean
        default: false
      dry_run:
        description: 'Verify the package without pushing or publishing'
        required: false
        type: boolean
        default: false

permissions:
  contents: read

jobs:
  publish:
    runs-on: ubuntu-latest
    permissions:
      contents: write   # push the release commit and tag, create the release
      id-token: write   # OIDC token for npm
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - uses: actions/setup-node@v4
        with:
          node-version: 24
          registry-url: 'https://registry.npmjs.org'

      # Trusted publishing needs npm 11.5.1 or later.
      - run: npm install -g npm@latest

      - run: npm ci

      - run: npm test

      - name: Bump version and create the release commit and tag
        id: bump
        env:
          RELEASE_VERSION: ${{ inputs.version }}
          PRERELEASE: ${{ inputs.prerelease }}
          ACTOR: ${{ github.actor }}
        run: |
          set -euo pipefail
          npm version "${RELEASE_VERSION#v}" --no-git-tag-version >/dev/null
          version=$(node -p "require('./package.json').version")
          tag="v${version}"

          if git ls-remote --tags origin "refs/tags/${tag}" | grep -q .; then
            echo "Tag ${tag} already exists." >&2
            exit 1
          fi

          # Committed here, pushed only once the package is verified.
          git config user.name "$ACTOR"
          git config user.email "${ACTOR}@users.noreply.github.com"
          git add package.json package-lock.json
          git commit -m "Release ${tag}"
          git tag -a "$tag" -m "Release ${tag}"

          npm_tag=latest
          if [ "$PRERELEASE" = 'true' ] || [[ "$version" == *-* ]]; then
            npm_tag=next
          fi
          {
            echo "tag=${tag}"
            echo "npm_tag=${npm_tag}"
          } >> "$GITHUB_OUTPUT"

      - name: Verify the packed package in a clean project
        run: |
          set -euo pipefail
          name=$(node -p "require('./package.json').name")
          mkdir "$RUNNER_TEMP/tarballs"
          npm pack --pack-destination "$RUNNER_TEMP/tarballs"
          mkdir "$RUNNER_TEMP/consumer" && cd "$RUNNER_TEMP/consumer"
          npm init -y > /dev/null
          npm install "$RUNNER_TEMP"/tarballs/*.tgz
          node -e "require('${name}')"

      - name: Push the release commit and tag
        if: ${{ !inputs.dry_run }}
        env:
          TAG: ${{ steps.bump.outputs.tag }}
        run: |
          git push origin "HEAD:${GITHUB_REF}"
          git push origin "$TAG"

      - name: Publish to npm
        if: ${{ !inputs.dry_run }}
        env:
          NPM_TAG: ${{ steps.bump.outputs.npm_tag }}
        run: npm publish --access public --tag "$NPM_TAG"

      - name: Create GitHub release
        if: ${{ !inputs.dry_run }}
        env:
          GH_TOKEN: ${{ github.token }}
          TAG: ${{ steps.bump.outputs.tag }}
          NPM_TAG: ${{ steps.bump.outputs.npm_tag }}
        run: |
          set -euo pipefail
          flags=(--verify-tag --generate-notes)
          if [ "$NPM_TAG" = 'next' ]; then flags+=(--prerelease); else flags+=(--latest); fi
          gh release create "$TAG" "${flags[@]}"
```

Start it with:

```bash
gh workflow run publish.yml -f version=1.2.3
gh workflow run publish.yml -f version=patch -f dry_run=true
```

## What matters for OIDC

| Part | Why |
|------|-----|
| `id-token: write` on the publishing job | Lets the job request the OIDC token. Without it npm falls back to token auth and fails |
| GitHub-hosted runner | Self-hosted runners are not accepted |
| Node.js 22.14.0+ and npm 11.5.1+ | Older npm versions do not attempt OIDC |
| `registry-url` in `setup-node` | Writes the `.npmrc` that points at the npm registry |
| No `NODE_AUTH_TOKEN` on the publish step | A token is not needed. Leaving an old or empty secret in place is a common cause of confusing auth errors |
| `--access public` | Required for the first publish of a scoped package; harmless otherwise |

Provenance is generated automatically when a public package is published from a public repository this way. `--provenance` is not needed, and adding it does no harm.

## Adapting it

- **Build step**: add `npm run build` before the tests when the package publishes compiled output. If the build runs from a `prepare` or `prepublishOnly` script, either rely on it or build explicitly and pass `--ignore-scripts` to `npm publish`, not both.
- **Verification**: replace `require('<name>')` with a real assertion on the package's main export. For an ESM-only package use `import()`.
- **Protected default branch**: the default `GITHUB_TOKEN` cannot push to a branch that requires pull requests. Either allow the release actor to bypass the rule, or drop the version commit: bump the version in a pull request, and have the workflow publish and tag what is on the branch.
- **Trigger**: a workflow triggered by a pushed tag or a published GitHub release works the same way. Keep the three OIDC requirements and remove the bump step.
- **Private dependencies**: if `npm ci` needs a token for private packages, set `NODE_AUTH_TOKEN` on that step only, with a read-only token. The publish step still uses OIDC.
- **Environment**: to require approval before publishing, add `environment: npm` to the job and register the trust with `--environment npm`.
- **Monorepo**: one workflow can publish several packages. Each package needs its own trust naming the same workflow file. Publish dependencies before dependents.

## Order of steps

Do the irreversible things last, and in this order: verify, push the commit and tag, publish to npm, create the GitHub release. If the publish fails after the push, fix the cause and re-run only the failed steps with a new workflow run; do not move the tag.
