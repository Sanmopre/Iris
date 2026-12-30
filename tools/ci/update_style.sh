#!/usr/bin/env bash
# Takes over new releases of the style (submodules/talos-style) with the same first number: those remove no names. Run every hour by .github/workflows/style.yml.
# A new version never goes straight to main: it goes to the branch style-update with the PDFs made again in it, and
# build.yml (build, tests and smoke test on Windows and Linux) runs there. The next run merges the branch when that build
# passed, and fails with a message when it did not. Needs: git with push rights, gh, typst and reportlab.
set -euo pipefail
BRANCH=style-update
STYLE=submodules/talos-style
cd "$(dirname "$0")/../.."
git fetch --quiet origin main
git checkout --quiet -B main origin/main

git submodule update --quiet --init "$STYLE"
python3 "$STYLE/tools/update.py"
newest="$(git -C "$STYLE" rev-parse HEAD)"

if git ls-remote --exit-code --quiet --heads origin "$BRANCH" >/dev/null; then
  git fetch --quiet origin "$BRANCH"
  head="$(git rev-parse FETCH_HEAD)"
  if [ "$(git rev-parse "$head:$STYLE")" = "$newest" ]; then
    state="$(gh api "repos/{owner}/{repo}/actions/workflows/build.yml/runs?head_sha=$head&per_page=1" \
      --jq '.workflow_runs[0] | "\(.status) \(.conclusion)"')"
    case "$state" in
      "completed success")
        git submodule update --quiet "$STYLE"
        if git merge --quiet --no-edit "$head"; then
          git push --quiet origin HEAD:main
          git push --quiet origin --delete "$BRANCH"
          gh workflow run build.yml --ref main
          gh workflow run docs.yml --ref main
          echo "merged the style $newest into main"
          exit 0
        fi
        git merge --abort
        echo "main changed the same files: the update is made again on it"
        git submodule update --quiet "$STYLE"
        python3 "$STYLE/tools/update.py" ;;
      "completed cancelled" | "null null")
        gh workflow run build.yml --ref "$BRANCH"
        echo "started the build of $BRANCH again"
        exit 0 ;;
      completed*)
        echo "::error::Iris does not build or pass its tests with the style $newest: see the build of the branch $BRANCH"
        exit 1 ;;
      *)
        echo "the build of $BRANCH is not finished ($state)"
        exit 0 ;;
    esac
  fi
fi

if git diff --quiet -- "$STYLE"; then
  echo "already the newest"
  exit 0
fi
python3 tools/ci/check_style.py
tools/gen_pdfs.sh
git checkout --quiet -B "$BRANCH"
git commit --quiet -m "Style: talos-style $(git -C "$STYLE" log -1 --format='%h %s')" -- "$STYLE" docs/*.pdf
git push --quiet --force origin "$BRANCH"
gh workflow run build.yml --ref "$BRANCH"
echo "the style $newest is on $BRANCH, its build started"
