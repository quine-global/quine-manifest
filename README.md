# quine-manifest

Declares where every Quine repo lives (this repo: forge.in.quineglobal.com/quine-global/quine-manifest) on GitHub and on Forgejo
(forge.in.quineglobal.com), and a script that makes both match.

| Bucket   | GitHub org              | Forgejo org             | Notes                         |
|----------|-------------------------|-------------------------|-------------------------------|
| main     | `quine-global`          | `quine-global`          |                               |
| boneyard | `quine-global-boneyard` | `quine-global-boneyard` | retired repos (not archived)  |

By default Forgejo is primary and push-mirrors to GitHub (`primary = "forgejo"`).
With `primary = "github"`, Forgejo holds a pull mirror instead.

## Use

Needs Python 3.11+ and a logged-in `gh`.

```sh
python3.14 quine-repos.py                 # plan: show drift, change nothing
python3.14 quine-repos.py --apply         # make it so
python3.14 quine-repos.py --apply ncdu    # only some repos
```

To move a repo, change its `bucket` and apply: it's transferred on both sides,
and its push mirror is repointed.

## Credentials

**From Forgejo Actions** (`.forgejo/workflows/apply.yml`): a push to `main`
that changes the manifest shows the plan; run "Apply manifest" by hand to apply
it. Its secrets, on this repo: `QUINE_REPOS_FORGEJO_TOKEN` (a Forgejo token of
an owner of every bucket org, with write:repository and write:organization),
`QUINE_REPOS_GH_TOKEN` (a classic GitHub token with `repo` and `read:org`, since
it spans orgs; it adds the push mirrors' deploy keys), and `MIRROR_TOKEN_MAIN`
and `MIRROR_TOKEN_BONEYARD` (the buckets' mirror tokens, below).

**Run by hand:**

- Forgejo admin token: `$FORGEJO_TOKEN` or `~/.config/forgejo/token`, or
  else a logged-in `fj` (`fj auth token`, our forgejo-cli fork's branch
  `auth-token`).
- GitHub admin actions (transfer, archive, deploy keys) and imports: your `gh`
  login.
- Push mirrors: SSH, each with its own key, which Forgejo generates; `--apply`
  adds it to the GitHub repo as a write deploy key (titled "Forgejo push mirror
  (…)"), so nothing expires. A token (HTTPS) push mirror is replaced: the SSH one
  is added and synced first, then the old one is removed. Removing a mirror by
  hand leaves its deploy key on GitHub; delete that too.
- Private pull mirrors (`primary = "github"`): each bucket's
  `mirror_token_file`, a GitHub fine-grained token whose resource owner is that
  bucket's GitHub org (Contents read). Fine-grained tokens cover one org, so
  each bucket needs its own. The `main` token expires 2027-10-12.

Every repo in a bucket org (on either host) must be listed in `manifest.toml`;
the script exits with an error before doing anything if it finds one that isn't.

Upstream mirrors (`upstream = …`) have Forgejo Actions off unless they say
`actions = true`: they carry upstream's own CI, which would sit "waiting"
forever for runners we don't have.

A repo on GitHub is private on the forge when it is on GitHub. A forge-only
repo (`github = false`) can state it: `private = true|false`.

## Renovate

[Renovate](https://docs.renovatebot.com/) opens dependency update PRs on the
forge (it runs on the forge VM: petersweb-infra's `nixos/renovate.nix` and
`docs/RENOVATE.md`). For every repo it covers, `--apply` gives the forge's
`renovate` account write access and adds the webhook that wakes it
(`[renovate]` in `manifest.toml`). Renovate then finds the repo itself and
opens a "Configure Renovate" PR adding a `renovate.json` that extends
[`renovate/default.json`](renovate/default.json), the shared defaults: the
schedule (Monday mornings), Forgejo workflows, and leaving our own forge
images to their deploy workflows. Nothing else happens in a repo until that
PR is merged; put anything repo-specific in its own `renovate.json`.

It covers our own repos in the main bucket by default, not forks
(`forked_from`: their dependencies come with upstream merges) or mirrors. A
repo's `renovate = true` or `false` overrides that. Turning it off is only
reported: remove the collaborator and webhook by hand.

## Releasing forks

A fork's branches (`quine-v<version>`, or `quine-staging-<version>` on an
upstream branch not yet released) carry our commits; a **tag** marks a tested
point on one, so what runs can be pinned to it. Tags follow Hyper's:

| Tag | Meaning |
|---|---|
| `<upstream version>-q` | our release on that upstream version, e.g. `v4.0.0-q` (hyper), `1.6.0-q` (guacamole-server) |
| `<upstream version>-q-canary.<N>` | test builds leading up to it |

`<upstream version>` is the newest upstream **release** under ours, in
upstream's own tag style (`v4.0.0`, `1.6.0`), even when we're on a branch
heading for the next one. The tag message says what's in it beyond that
release (an upstream staging branch at a commit, our changes). Where the
project records its version (`package.json`, `configure.ac`), it says the
same. Images built from a fork are tagged the same way, and their consumers
are pinned to the tag rather than `latest`.

## Syncing forks

`.forgejo/workflows/sync-forks.yml` pulls our forks' upstreams into them,
daily and by hand (Actions → Sync forks). It runs here, not in the forks,
so those keep Actions off (`actions = false`): they carry upstream's
workflows, which the upstream tags it pushes would set off. It pushes with
`QUINE_REPOS_FORGEJO_TOKEN`.

- **pocketbase** (`sync/pocketbase.sh`): mirrors its three upstreams onto
  branches `upstream` (ganigeorgiev.com/git/pocketbase/pocketbase, PocketBase
  itself, and its tags), `thommorais` (thommorais/pocketbase `sync`) and
  `felix` (felix-schindler/pocketbase `master`), merges all three into
  `quine`, and rebuilds the committed admin UI (`ui/dist`) when its source
  changed. Conflicts in `ui/dist` alone keep ours and rebuild it; any other
  conflict fails the run with nothing pushed: merge by hand in a clone, push
  `quine`, and the next run carries on.

## What it won't do

- Delete repositories. A repo that's the wrong kind (a regular repo that should
  be a pull mirror) is reported for you to fix by hand.
- Create GitHub orgs (GitHub has no API for that).
- Full imports that outlast nginx's 60 s proxy timeout leave the repo stuck
  "migrating" — use `import = "code"` for repos with big release assets.
  Don't click "Cancel migration" on a stuck repo: it deletes the repo.
