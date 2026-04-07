# Task Management

Tasks are files. Filename = priority + status. No database needed.

## Format
`tasks/[priority]-[slug]-[status].md`

## Priorities
- `p0` — Critical (do now)
- `p1` — High (do today)
- `p2` — Medium (do this week)
- `p3` — Low (backlog)

## Statuses
`pending` → `active` → `done` → `archived`

## Examples
```
tasks/p0-fix-webhook-active.md
tasks/p1-build-report-pending.md
tasks/p2-update-docs-done.md
```

## Usage
- When user says "add task" / "tasks" / "board" — scan all `tasks/` folders
- Each workspace can have its own `tasks/` folder
- Cross-cutting tasks go in root `tasks/`
