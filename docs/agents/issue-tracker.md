# Issue tracker: GitHub

Issues and specs for this repo live as GitHub issues on [qinyuanj/spoke](https://github.com/qinyuanj/spoke). Use the `gh` CLI.

The Gitea repo at <http://lzxsvn:3000/qinyuanj/spoke> is a mirror. Do not create, edit, label, comment on, or close issues there, and do not use `tea` against it.

## Conventions

- **Create an issue**: `gh issue create --title "..." --body-file <file>`. Write a multi-line body to a file first.
- **Read an issue**: `gh issue view <number> --comments`.
- **List issues**: `gh issue list --state open --limit 30`. Add `--label`, `--assignee`, or `--search` to filter. For machine-readable output add `--json number,title,state,labels,assignees`.
- **Comment on an issue**: `gh issue comment <number> --body "..."`. Use `--body-file` for a long comment.
- **Apply / remove labels**: `gh issue edit <number> --add-label "..." --remove-label "..."`. Label management: `gh label list` / `gh label create "..." --color "hex" --description "..."`.
- **Assign**: `gh issue edit <number> --add-assignee '@me'`.
- **Quote `'@me'`**: PowerShell parses a bare `@me` as splatting, so the quotes are required, not decoration.
- **Edit body/title**: `gh issue edit <number> --title "..." --body-file <file>`.
- **Close**: post the explanation comment first, then `gh issue close <number>`.

## Pull requests as a triage surface

**PRs as a request surface: no.** _(Set to `yes` if this repo treats external PRs as feature requests; `/triage` reads this flag.)_

## When a skill says "publish to the issue tracker"

Create a GitHub issue. Never a Gitea issue.

## When a skill says "fetch the relevant ticket"

Run `gh issue view <number> --comments`.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a single GitHub issue with **child** issues as tickets. There is no Gitea dependency API; blockers are other GitHub issues named in the body.

- **Map**: a single issue labelled `wayfinder:map`, holding the Notes / Decisions-so-far / Fog body.
- **Child ticket**: an issue carrying `Part of #<map>` at the top of its body and a label `wayfinder:<type>` (`research`/`prototype`/`grilling`/`task`). Once claimed, the ticket is assigned to the driving dev.
- **Blocking**: a child names each blocker as `Blocked by #<n>` in its body. A ticket is unblocked when every named blocker is closed. Remove a blocker by editing that line out.
- **Frontier query**: `gh issue list --state open --limit 100 --json number,title,body,assignees,labels`, keep issues whose body starts with `Part of #<map>`, drop any with an open blocker or an assignee, and take the first in map order.
- **Claim**: `gh issue edit <n> --add-assignee '@me'` — the session's first write.
- **Resolve**: `gh issue comment <n> --body "<answer>"`, then `gh issue close <n>`, then append a context pointer (gist + link) to the map's Decisions-so-far.
