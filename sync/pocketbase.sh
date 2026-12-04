#!/usr/bin/env bash
# Pulls quine-global/pocketbase's three upstreams into it (README, "Syncing
# forks"): each mirrored onto its own branch, then all merged into `quine`, our
# branch, with the admin UI rebuilt into ui/dist when its source changed
# (ui/embed.go embeds it into everything that imports PocketBase).
#
#   upstream   ganigeorgiev.com/git/pocketbase/pocketbase master: PocketBase
#              itself (github.com/pocketbase/pocketbase is archived), and its tags
#   thommorais github.com/thommorais/pocketbase sync: a mirror of it, plus CI
#   felix      github.com/felix-schindler/pocketbase master: OAuth sign-in
#              for superusers
#
# A merge that conflicts stops here, with nothing pushed: resolve it by hand
# in a clone, push `quine`, and the next run carries on. Conflicts in ui/dist
# alone don't stop it: that's rebuilt anyway.
#
# FORK_URL: where to push (default: the forge over HTTPS with
# $FORGEJO_TOKEN). DRY_RUN=1: do everything but push.
set -euo pipefail

fork=${FORK_URL:-https://token:${FORGEJO_TOKEN:?FORGEJO_TOKEN or FORK_URL}@forge.in.quineglobal.com/quine-global/pocketbase.git}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

git init -q pocketbase && cd pocketbase
git config user.name "Quine fork sync"
git config user.email "fork-sync@quineglobal.invalid"
git remote add fork "$fork"
git remote add upstream https://ganigeorgiev.com/git/pocketbase/pocketbase
git remote add thommorais https://github.com/thommorais/pocketbase.git
git remote add felix https://github.com/felix-schindler/pocketbase.git

git fetch -q --no-tags fork quine
# Upstream's tags are upstream's: forced, over any copy that differs (the
# fork's first tags came from thommorais's mirror, and its v0.42.3 wasn't
# upstream's).
git fetch -q --no-tags upstream master '+refs/tags/*:refs/tags/*'
git fetch -q --no-tags thommorais sync
git fetch -q --no-tags felix master
git checkout -q -B quine fork/quine
before=$(git rev-parse HEAD)

rebuild_ui=
for ref in upstream/master thommorais/sync felix/master; do
  if ! git merge -q --no-edit -m "Merge $ref" "$ref"; then
    # ui/dist is build output, with hashed file names, so every branch that
    # rebuilds it conflicts with ours. Conflicts there alone: keep ours and
    # rebuild it from the merged source below.
    conflicts=$(git diff --name-only --diff-filter=U)
    if [ -n "$conflicts" ] && ! grep -qv '^ui/dist/' <<<"$conflicts"; then
      echo "$ref: conflicts in ui/dist only; keeping ours, rebuilt below"
      rm -rf ui/dist
      git checkout HEAD -- ui/dist
      git add -A ui/dist
      git commit -q --no-edit
      rebuild_ui=1
    else
      git merge --abort || true
      echo "::error::$ref conflicts with quine: merge it by hand, push quine, and the next run carries on" >&2
      printf '%s\n' "$conflicts" >&2
      exit 1
    fi
  fi
done

# The committed admin UI, rebuilt when its source changed in these merges.
if [ -n "$rebuild_ui" ] || ! git diff --quiet "$before" HEAD -- ui/src ui/package.json ui/package-lock.json ui/index.html ui/vite.config.js 2>/dev/null; then
  echo "ui/ changed: rebuilding ui/dist"
  (cd ui && npm ci --no-audit --no-fund --loglevel=error && npm run build)
  rm -rf ui/node_modules
  git add -A ui/dist
  git diff --cached --quiet || git commit -q -m "ui/dist: rebuilt after merging the upstreams"
fi

git log --oneline "$before"..HEAD | head -20
if [ "${DRY_RUN:-}" = 1 ]; then
  echo "DRY_RUN: not pushing ($(git rev-list --count "$before"..HEAD) new commits on quine)"
  exit 0
fi
git push -q --force fork upstream/master:refs/heads/upstream thommorais/sync:refs/heads/thommorais felix/master:refs/heads/felix
git push -q --force fork 'refs/tags/*:refs/tags/*'
git push -q fork quine
echo "pushed: upstream, thommorais, felix, the tags, and quine at $(git rev-parse --short HEAD)"
