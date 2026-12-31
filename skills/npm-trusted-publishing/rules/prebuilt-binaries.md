---
name: prebuilt-binaries
description: Optional setup for native addons published as a root package plus per-platform packages, with napi-rs or napi-blood
metadata:
  tags: npm, trusted-publishing, native-addons, prebuilt-binaries, napi-rs, napi-blood, optional-dependencies, github-actions
---

## Goal

Publish a native Node.js addon so that `npm install` downloads a ready-made binary for the user's platform, with every package published through OIDC.

This is optional. Skip this file for packages without native code.

## The layout

| Package | Contents |
|---------|----------|
| `my-addon` | JavaScript loader and types. Lists the platform packages as `optionalDependencies` |
| `my-addon-linux-x64-gnu` | `my-addon.linux-x64-gnu.node`, with `os`, `cpu`, and `libc` fields |
| `my-addon-darwin-arm64` | `my-addon.darwin-arm64.node`, with `os` and `cpu` fields |
| one per further target | same pattern |

npm installs only the optional dependency whose `os` and `cpu` match. The loader in the root package requires it.

[napi-rs](https://napi.rs) and [napi-blood](https://github.com/platformatic/napi-blood) both produce this layout and share the same command names. In the commands below, `napi` stands for either CLI: `napi` from `@napi-rs/cli`, or `napi-blood`.

## What changes for trusted publishing

**Every package is a separate npm package**, so every one needs to exist and needs its own trust. With two targets that is three packages, three placeholders, and three `npm trust` calls, all naming the same workflow file.

The setup script handles this. It picks up the platform packages from `npm/*/package.json` when those directories exist:

```bash
npx napi create-npm-dirs        # generates npm/<platform>/package.json
./scripts/setup-trusted-publishing.sh
```

When the `npm/` directories are not committed and you would rather not generate them, name the packages:

```bash
./scripts/setup-trusted-publishing.sh my-addon my-addon-linux-x64-gnu my-addon-darwin-arm64
```

**Adding a target later** means a new package: add it to `napi.targets` in `package.json`, add it to the build matrix, and run the setup script again before the next release. Existing packages are skipped. Forgetting this is the usual reason a release fails halfway, with some packages published.

## The workflow

Two jobs: a build matrix that produces one binary per target, and a publish job that assembles and publishes all packages.

```yaml
permissions:
  contents: read

jobs:
  build:
    name: Build ${{ matrix.target }}
    runs-on: ${{ matrix.os }}
    strategy:
      fail-fast: true
      matrix:
        include:
          - os: ubuntu-latest
            target: x86_64-unknown-linux-gnu
          - os: macos-latest
            target: aarch64-apple-darwin
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 24
      # Install the compiler toolchain for the addon here.
      - run: npm ci
      - name: Build and test
        run: |
          npm run build
          npm test
      - name: Build the release binary
        run: npx napi build --platform --release --target ${{ matrix.target }} --output-dir artifacts
      - uses: actions/upload-artifact@v4
        with:
          name: bindings-${{ matrix.target }}
          path: artifacts/*.node
          if-no-files-found: error

  publish:
    needs: build
    runs-on: ubuntu-latest
    permissions:
      contents: write
      id-token: write
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - uses: actions/setup-node@v4
        with:
          node-version: 24
          registry-url: 'https://registry.npmjs.org'
      - run: npm install -g npm@latest
      - run: npm ci
      - uses: actions/download-artifact@v4
        with:
          path: artifacts
          pattern: bindings-*
          merge-multiple: true

      # Bump the version here, as in the single-package workflow.

      - name: Assemble the packages
        run: |
          set -euo pipefail
          npx napi create-npm-dirs
          npx napi artifacts --output-dir ./artifacts
          npx napi pre-publish --skip-optional-publish

      # Verify, then push the commit and tag, as in the single-package workflow.

      # Platform packages first: the root package depends on them.
      - name: Publish to npm
        if: ${{ !inputs.dry_run }}
        env:
          NPM_TAG: ${{ steps.bump.outputs.npm_tag }}
        run: |
          set -euo pipefail
          for dir in npm/*/ .; do
            (cd "$dir" && npm publish --access public --ignore-scripts --tag "$NPM_TAG")
          done
```

The bump, verify, push, and release steps are the same as in [release-workflow.md](release-workflow.md).

### What the assemble commands do

| Command | Effect |
|---------|--------|
| `create-npm-dirs` | Writes `npm/<platform>/package.json` for each target in `napi.targets` |
| `artifacts` | Moves each downloaded `.node` file into its platform directory |
| `pre-publish --skip-optional-publish` | Sets the version in every platform package and adds them to the root package's `optionalDependencies`, without publishing |

The `optionalDependencies` change to the root `package.json` is published but not committed. Bump the version before these commands, so the platform packages pick it up.

### Differences between the two CLIs

| | napi-rs | napi-blood |
|---|---------|------------|
| CLI | `napi` from `@napi-rs/cli` | `napi-blood` |
| Toolchain to install in CI | Rust, with the target added (`rustup target add`) | The toolchain used by the addon |
| `pre-publish` also creates a GitHub release | Yes by default; pass `--no-gh-release` when the workflow does it | No |
| Upload only the binary from the build job | `--output-dir artifacts` | `--output-dir artifacts --binary-only` |

Check the flags against the installed CLI version with `npx napi pre-publish --help`. They have changed between major versions of `@napi-rs/cli`.

## Why publish in a loop

`pre-publish` can publish the platform packages itself. Publishing them explicitly in the workflow keeps every `npm publish` in the job that holds `id-token: write`, makes the order visible, and lets the dry run skip all of them with one condition.

`--ignore-scripts` stops a `prepublishOnly` script, which projects generated by these CLIs often have, from publishing a second time.

## Verify the binary comes from the platform package

Pack the root package and the platform package for the runner, install both tarballs in an empty project, and call the addon:

```yaml
      - name: Verify the packed packages in a clean project
        run: |
          set -euo pipefail
          mkdir "$RUNNER_TEMP/tarballs"
          npm pack --pack-destination "$RUNNER_TEMP/tarballs"
          (cd npm/linux-x64-gnu && npm pack --pack-destination "$RUNNER_TEMP/tarballs")
          mkdir "$RUNNER_TEMP/consumer" && cd "$RUNNER_TEMP/consumer"
          npm init -y > /dev/null
          npm install "$RUNNER_TEMP"/tarballs/*.tgz
          node -e "
            const assert = require('node:assert')
            const addon = require('my-addon')
            assert.strictEqual(addon.sum(1, 2), 3)
            // The binary must come from the platform package, not the root one.
            const files = require('node:fs').readdirSync('node_modules/my-addon')
            assert.ok(!files.some((f) => f.endsWith('.node')))
          "
```

This catches a root package that ships a stray local binary, and a loader that cannot find the platform package.

## Checklist

- [ ] `files` in the root `package.json` lists the loader and types, and no `.node` file
- [ ] `napi.targets` matches the build matrix
- [ ] Every platform package exists on npm and trusts the workflow
- [ ] `repository.url` is set in the root `package.json`; the platform packages copy it
- [ ] Platform packages are published before the root package
- [ ] A dry run of the workflow passes
