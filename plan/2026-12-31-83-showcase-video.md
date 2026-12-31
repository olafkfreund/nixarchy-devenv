---
status: approved
issue: 83
tiers:
  1: "light — one video and its poster, checked by eye and by size"
  2: "light — documentation markup, with an existing flake check"
reviewers:
  - codex (diff)   # agent-team default for the finished diff; no plan review, every step is light with a check
files:
  - plan/2026-12-31-83-showcase-video.md
  - docs/img/showcase.mp4
  - docs/img/showcase-poster.jpg
  - docs/index.md
  - README.md
dependencies: []
---

# Plan: a showcase video

## Why

The site has two short clips, and nothing that shows the whole panel in one go.

## Proposed outcome

- **O1.** The home page opens with a video of about a minute: open, create, start a server, enter the shell.
- **O2.** The announcement links to it.

## Design

Recorded with wf-recorder inside a nixarchy VM, on nixarchy's demo recorder node, with
`demo-*` projects only. Cropped, captioned and cut with ffmpeg. No sound.

MP4 only: H.264 plays in every current browser, and a WebM copy would take `docs/img`
over its 8 MB limit. The video does not autoplay, because the clip below it does.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 the home page has the video | the published page and file answer 200 | post-merge |
| O2 the announcement links to it | discussion 2483's text | post-merge |

## Steps

1. `docs/img/showcase.mp4` and its poster → verify by looking at frames across the whole length, and `du -sk docs/img` under 8192
   Deps: none
   Traps: only `demo-*` projects may appear
2. `docs/index.md` and `README.md` → verify by `nix flake check`
   Deps: 1

## Post-merge

1. Check the published page, then edit the announcement.

## Rollback

Revert the merge commit.

## Deviations

None yet.

## Evidence

- 1: `du -sk docs/img` → 5088; frames looked at across the whole length, only `demo-*` projects in them
- 2: `nix flake check` → exit 0

## Review triage

- codex-diff r1: 0 findings
