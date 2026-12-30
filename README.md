# linux-stable mirror (ML-PA)

Mirror of the official Linux stable tree,
<https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git>, used by the
Edge OS kernel build (kernel.org stable plus the NXP/Phytec/MLPA overlays kept
in edge_OS). The repository is a fork of
[torvalds/linux](https://github.com/torvalds/linux), so the mainline history is
already on GitHub and the sync only adds the stable commits.

| Branch / refs | Content |
|---|---|
| `linux-6.18.y`, `linux-7.3.y` | Stable branches, unmodified |
| tags `v6.18*`, `v7.3*` (e.g. `v6.18.67`) | Release tags, unmodified |
| `master` | Mainline at the time of the fork (not synced, not used) |
| `mirror-sync` (default) | This README and the sync workflow only |

Builds must clone a release tag, never a branch:

```bash
git clone --depth 1 --branch v6.18.67 https://github.com/ML-PA-Consulting-GmbH/linux-stable.git
```

## Automatic sync

[`sync-upstream.yml`](.github/workflows/sync-upstream.yml) runs every Monday
(and on demand from the Actions tab). It fetches from git.kernel.org, or from
[gregkh/linux](https://github.com/gregkh/linux) (the stable maintainer's GitHub
mirror) if kernel.org is unreachable, and:

- fast-forwards the mirrored branches, and adds a branch the mirror does not
  have yet;
- adds new tags matching the mirrored patterns;
- never moves or deletes an existing tag and never force-pushes.

If upstream rewrites a mirrored branch or moves a tag that the mirror already
has, the run fails instead of changing the mirror, and GitHub notifies the
workflow owner by email. Such a failure needs a manual review: Edge OS builds
pin the kernel by tag and commit.

To mirror another stable series, add its branch and tag pattern to
`MIRROR_BRANCHES` and `MIRROR_TAG_PATTERNS` in the workflow.
