#!/usr/bin/env bash
set -euo pipefail

# One-time npm setup for trusted publishing from GitHub Actions.
#
# npm only accepts a trusted publisher for a package that already exists. For
# each package this script publishes a placeholder version when the package is
# missing, then registers a GitHub Actions workflow as its trusted publisher.
# npm asks for your 2FA code along the way. Steps that are already done are
# skipped, so the script can be run again after a failure.
#
# Works with bash 3.2 (macOS) and later.

PLACEHOLDER_VERSION="0.0.0-bootstrap.0"
PLACEHOLDER_TAG="bootstrap"

usage() {
  cat <<'USAGE'
Usage: setup-trusted-publishing.sh [options] [package...]

Run it from the root of the repository that will publish the packages.

Arguments:
  package            npm package names to set up. Default: the name in
                     ./package.json, plus the name in every
                     ./npm/*/package.json (per-platform packages for
                     prebuilt binaries, when those directories exist).

Options:
  --repo <owner/repo>   GitHub repository that publishes. Default: the
                        repository of the current directory.
  --workflow <file>     Workflow file name inside .github/workflows.
                        Default: publish.yml
  --environment <name>  Restrict the trust to a GitHub environment.
  --stage-only          Allow only `npm stage publish`, not `npm publish`.
  --run                 After the setup, start the workflow and wait for it.
  -f <key=value>        Input for the workflow started by --run. Repeatable.
  --ref <ref>           Branch or tag the workflow runs on. Default: the
                        repository's default branch.
  --dry-run             Change nothing: pass --dry-run to npm, and do not
                        start the workflow.
  -h, --help            Show this help.

Requires npm 11.15.0 or later, an npm account with 2FA enabled that may
publish the packages, and the GitHub CLI (`gh`) for --run.

Examples:
  setup-trusted-publishing.sh
  setup-trusted-publishing.sh --workflow release.yml my-pkg @scope/other-pkg
  setup-trusted-publishing.sh --run -f version=0.1.0
USAGE
}

die() {
  echo "$*" >&2
  exit 1
}

repo=""
workflow="publish.yml"
environment=""
ref=""
stage_only=false
run_workflow=false
dry_run=false
packages=()
inputs=()

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) [ $# -ge 2 ] || die "--repo needs a value"; repo="$2"; shift 2 ;;
    --workflow) [ $# -ge 2 ] || die "--workflow needs a value"; workflow="$2"; shift 2 ;;
    --environment) [ $# -ge 2 ] || die "--environment needs a value"; environment="$2"; shift 2 ;;
    --ref) [ $# -ge 2 ] || die "--ref needs a value"; ref="$2"; shift 2 ;;
    -f) [ $# -ge 2 ] || die "-f needs key=value"; inputs+=("$2"); shift 2 ;;
    --stage-only) stage_only=true; shift ;;
    --run) run_workflow=true; shift ;;
    --dry-run) dry_run=true; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    *) packages+=("$1"); shift ;;
  esac
done

# npm wants the file name only, never a path.
workflow="${workflow##*/}"
case "$workflow" in
  *.yml|*.yaml) ;;
  *) die "The workflow file name must end in .yml or .yaml: ${workflow}" ;;
esac

package_name() {
  node -p "require(require('node:path').resolve(process.argv[1])).name" "$1"
}

if [ ${#packages[@]} -eq 0 ]; then
  [ -f package.json ] || die "No package.json here and no package names given."
  packages+=("$(package_name package.json)")
  for manifest in npm/*/package.json; do
    [ -f "$manifest" ] || continue
    packages+=("$(package_name "$manifest")")
  done
fi

if [ -z "$repo" ]; then
  if command -v gh >/dev/null 2>&1; then
    repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || true)
  fi
  if [ -z "$repo" ]; then
    remote=$(git remote get-url origin 2>/dev/null || true)
    repo=$(printf '%s' "$remote" | sed -E 's#^(git@|ssh://git@|https://)github\.com[:/]##; s#\.git$##')
  fi
  [ -n "$repo" ] || die "Could not work out the GitHub repository. Pass --repo owner/repo."
fi
case "$repo" in
  */*) ;;
  *) die "The repository must look like owner/repo: ${repo}" ;;
esac

npm_flags=()
if [ "$dry_run" = true ]; then npm_flags+=(--dry-run); fi

if ! user=$(npm whoami 2>/dev/null); then
  echo "Not logged in to npm; starting \`npm login\`."
  npm login
  user=$(npm whoami)
fi
if ! npm trust --help >/dev/null 2>&1; then
  die "This npm ($(npm --version)) has no \`npm trust\`. Install npm 11.15.0 or later."
fi
if [ "$run_workflow" = true ] && ! command -v gh >/dev/null 2>&1; then
  die "The GitHub CLI (\`gh\`) is needed for --run."
fi

echo "npm user:   ${user}"
echo "repository: ${repo}"
echo "workflow:   .github/workflows/${workflow}"
echo "packages:   ${packages[*]}"

# These do not stop the setup, but each one makes the first publish fail.
if [ -d .github/workflows ]; then
  if [ ! -f ".github/workflows/${workflow}" ]; then
    echo "warning: .github/workflows/${workflow} does not exist here." >&2
  elif ! grep -Eq 'id-token:[[:space:]]*write' ".github/workflows/${workflow}"; then
    echo "warning: ${workflow} does not grant \`id-token: write\`." >&2
  fi
fi
if [ -f package.json ]; then
  repo_url=$(node -p "const r = require('./package.json').repository; (r && (r.url || r)) || ''")
  repo_lower=$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')
  case "$(printf '%s' "$repo_url" | tr '[:upper:]' '[:lower:]')" in
    *"$repo_lower"*) ;;
    *) echo "warning: package.json \`repository\` (${repo_url:-unset}) does not point at ${repo}." >&2 ;;
  esac
fi

workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT

trust_flags=(--file "$workflow" --repo "$repo" -y)
if [ "$stage_only" = true ]; then
  trust_flags+=(--allow-stage-publish)
else
  trust_flags+=(--allow-publish)
fi
if [ -n "$environment" ]; then trust_flags+=(--environment "$environment"); fi

index=0
for name in "${packages[@]}"; do
  index=$((index + 1))
  echo
  echo "== ${name}"

  if npm view "$name" name >/dev/null 2>&1; then
    echo "exists on npm, no placeholder needed"
  else
    echo "publishing placeholder ${name}@${PLACEHOLDER_VERSION}"
    dir="${workdir}/${index}"
    mkdir "$dir"
    cat > "${dir}/package.json" <<JSON
{
  "name": "${name}",
  "version": "${PLACEHOLDER_VERSION}",
  "description": "Placeholder for ${name}; see https://github.com/${repo}",
  "repository": { "type": "git", "url": "git+https://github.com/${repo}.git" }
}
JSON
    echo "Placeholder for ${name}. See https://github.com/${repo}." > "${dir}/README.md"
    # npm also points \`latest\` at the first version of a new package; the
    # first real release moves it.
    (cd "$dir" && npm publish --access public --tag "$PLACEHOLDER_TAG" ${npm_flags[@]+"${npm_flags[@]}"})
  fi

  existing=$(npm trust list "$name" 2>/dev/null || true)
  if printf '%s' "$existing" | grep -q "$workflow" && printf '%s' "$existing" | grep -qi "$repo"; then
    echo "trusted publisher already configured"
  else
    echo "registering ${repo} ${workflow} as trusted publisher"
    if ! npm trust github "$name" "${trust_flags[@]}" ${npm_flags[@]+"${npm_flags[@]}"}; then
      echo >&2
      echo "Could not register the trusted publisher for ${name}." >&2
      echo "- A 401 means the saved npm login cannot manage packages: run \`npm login\` and run this script again." >&2
      echo "- If the package already trusts something else, see \`npm trust list ${name}\` and remove it with \`npm trust revoke ${name} --id=<id>\`." >&2
      exit 1
    fi
    # npm asks for a pause between trust calls.
    sleep 2
  fi
done

echo
echo "npm setup done. The first publish from the workflow must succeed within"
echo "2 days, or the trust expires and has to be revoked and created again."

if [ "$run_workflow" != true ]; then
  exit 0
fi

echo
gh_flags=(--repo "$repo")
if [ -n "$ref" ]; then gh_flags+=(--ref "$ref"); fi
for input in ${inputs[@]+"${inputs[@]}"}; do
  gh_flags+=(-f "$input")
done

if [ "$dry_run" = true ]; then
  echo "dry run, would start: gh workflow run ${workflow} ${gh_flags[*]}"
  exit 0
fi

echo "== running ${workflow}"
latest_run() {
  gh run list --repo "$repo" --workflow "$workflow" --limit 1 --json databaseId --jq '.[0].databaseId // 0'
}
before=$(latest_run)
gh workflow run "$workflow" "${gh_flags[@]}"

run_id=""
attempt=0
while [ $attempt -lt 30 ]; do
  attempt=$((attempt + 1))
  sleep 2
  run_id=$(latest_run)
  if [ "$run_id" != "$before" ] && [ "$run_id" != 0 ]; then break; fi
  run_id=""
done
[ -n "$run_id" ] || die "The workflow run did not appear. Check https://github.com/${repo}/actions"

gh run watch "$run_id" --repo "$repo" --exit-status

echo
echo "Published. Check with: npm view ${packages[0]} version dist-tags"
