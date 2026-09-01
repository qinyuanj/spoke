# Issue tracker: Gitea

Issues and specs for this repo live as Gitea issues on the self-hosted Gitea at <http://lzxsvn:3000> (repo `qinyuanj/spoke-lua`). Use the [`tea`](https://gitea.com/gitea/tea) CLI for ordinary operations and `tea api` for anything the CLI doesn't cover (native blocking dependencies, body edits).

## Conventions

- **Create an issue**: `tea issues create --title "..." --description "..." --labels "a,b"`. Use a heredoc for multi-line descriptions.
- **Read an issue**: `tea issues <number> --comments`.
- **List issues**: `tea issues list --fields index,title,state,labels,assignees` with `--labels` / `--state` / `--keyword` filters. For machine-readable output use `tea api /repos/qinyuanj/spoke-lua/issues?state=open`.
- **Comment on an issue**: `tea comments <number> "<body>"`.
- **Apply / remove labels**: `tea issues edit <number> --labels "..."`. Label management: `tea labels list` / `tea labels create --name "..." --color "#hex"`.
- **Assign**: `tea issues edit <number> --assignees qinyuanj`.
- **Edit body/title**: `tea api -X PATCH /repos/qinyuanj/spoke-lua/issues/<number> -f body="..."`. For long multi-line bodies (e.g. appending to a wayfinder map), write `{"body": "..."}` JSON to a temp file and send it raw: `tea api -X PATCH ... -d @file.json` (`-d @-` reads stdin). Shell-quoting a giant body into `-f` is fragile.
- **Close**: `tea issues close <number>`. Post the explanation comment first, then close.

Infer the repo from `git remote -v` — `tea` does this automatically when run inside a clone (login `lzxsvn`).

## Pull requests as a triage surface

**PRs as a request surface: no.** _(Set to `yes` if this repo treats external PRs as feature requests; `/triage` reads this flag.)_

## When a skill says "publish to the issue tracker"

Create a Gitea issue.

## When a skill says "fetch the relevant ticket"

Run `tea issues <number> --comments`.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a single issue with **child** issues as tickets.

- **Map**: a single issue labelled `wayfinder:map`, holding the Notes / Decisions-so-far / Fog body. `tea issues create --label wayfinder:map`.
- **Child ticket**: an issue carrying `Part of #<map>` at the top of its description and labels `wayfinder:<type>` (`research`/`prototype`/`grilling`/`task`). Once claimed, the ticket is assigned to the driving dev (`qinyuanj`).
- **Blocking**: Gitea's **native issue dependencies** — the canonical, UI-visible representation. Add it with `tea api -X POST /repos/qinyuanj/spoke-lua/issues/<child>/dependencies -F index=<blocker> -F owner=qinyuanj -F repo=spoke-lua` (child is blocked by blocker; all three `-F` fields are required — the body's IssueMeta needs owner and repo or you get a misleading "repository does not exist"). Remove with `-X DELETE` and the same body. List a ticket's blockers with `tea api /repos/qinyuanj/spoke-lua/issues/<child>/dependencies` (the issue's number is the `number` field). A ticket is unblocked when every blocker is closed.
- **Frontier query**: `tea api /repos/qinyuanj/spoke-lua/issues?state=open&type=issues` scoped to the map's children (issues whose body starts with `Part of #<map>`), drop any with an open blocker (check each child's `dependencies` endpoint) or an assignee; first in map order wins. The API serializes an unassigned issue as `"assignees": null`, not `[]` — coerce null to empty before iterating.
- **Claim**: `tea issues edit <n> --assignees qinyuanj` — the session's first write.
- **Resolve**: `tea comments <n> "<answer>"`, then `tea issues close <n>`, then append a context pointer (gist + link) to the map's Decisions-so-far (`tea api -X PATCH .../issues/<map> -f body=...`).
