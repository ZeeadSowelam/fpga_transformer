# Branch and RC1 release map

The delivered release candidate is the `weighted-v-four-lanes` branch at
commit `63f28da` (the latest commit may advance if documentation-only fixes are
made). It contains the combined interleaved-QK/four-lane weighted-V firmware,
the runnable `chat.sh` launcher, the verified Vivado project handoff, release
archive evidence, and the completion audit.

`main` is an older ancestor of this branch. At the RC1 handoff, local `main`
was `c2b6c9b`, 53 commits behind `weighted-v-four-lanes`; `origin/main` was
older still. The experimental branches and worktrees are development history,
not the selected RC1 product:

| Branch/worktree | Role |
| --- | --- |
| `weighted-v-four-lanes` | Delivered RC1 source, evidence and documentation |
| `main` | Older integration line; unchanged for this release |
| `qk-interleaved` | Earlier QK experiment, including a detached frozen build |
| `weighted-v-reduction-fix` | Earlier weighted-V investigation |
| `pl-generation` | Earlier autonomous-generation worktree |
| `parallel-lm-head` | Earlier LM-head parallelization worktree |
| `lm-head-arithmetic` | Earlier LM-head arithmetic worktree |
| `softmax-normalization-fix` | Earlier softmax investigation |

The RC1 publication uses the branch and tag below; it does not merge the
experimental branches or rewrite `main`:

```bash
git switch weighted-v-four-lanes
git checkout rc1
git show --stat rc1
```

The active board firmware and tested archive are identified by the receipts in
`docs/results/release-candidate-2026-09-12/`; the board runs the package whose
manifest SHA-256 is `ac64c2b39897231ef876f29f8064b7491f8a026736096d65855f04c55fde7cbc`.

This repository is paused at RC1. Resume additional R&D only after explicitly
creating a new branch or requesting that this release branch be continued.
