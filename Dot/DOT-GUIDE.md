# LifeOS — Dot command reference

Run commands on the **connected Mac** using your user's existing local-computer access in ChatGPT Dot. Do not run them on Dot's cloud computer. Do not edit LifeOS's workspace.json directly. No public URL, API key, HTTP listener, cloud database, or OpenAI API subscription is required for this local interface.

Command path:

```bash
"$HOME/Library/Application Support/LifeOS/bin/lifeos-dot" '{"op":"summary"}'
```

All operations accept a single JSON object. For complex text, pass JSON via standard input using `-`, preferably with a quoted heredoc, to avoid shell quoting issues. Output is JSON with `ok` and `result` or an `error`. A failed or timed-out command must not be reported as successful. Do not repeat a timed-out mutation until you inspect the status and current data. The Mac must be awake/online, Dot's access must be allowed, and LifeOS must have been built with this interface. The command attempts to launch the app in the background if needed.

## Supported operations

| Operation | Parameters | Meaning |
|---|---|---|
| summary | none | Counts by collection and workspace IDs |
| list | type, optional query, optional pending (boolean) | List records, filter title and incomplete items |
| get | type, id | Read a single source record |
| get_plan | optional workspace_id | Active plan or specified workspace, nodes and links |
| add | type, fields | Create a source record |
| update | type, id, fields | Update explicitly listed fields only |
| complete | type, id, optional completed (default true) | Mark complete/incomplete without toggling accidentally |
| create_workspace | title | Create a separate workspace without switching the user's active canvas |
| add_to_plan | type, id, optional workspace_id | Add existing source item to a workspace, returning card ID |
| connect | from, to, optional workspace_id | Link two card IDs; rejects cycles |

Type values: `tasks`, `projects`, `notes`, `reminders`, `dates`.

Fields:

- Tasks: title, daily, completed.
- Projects: title, priority (Low/Medium/High), status (Not started/In progress/Completed/On hold), progress (0–100), total, paid, completed.
- Notes: title, body, completed. Images are intentionally not exposed.
- Reminders: title, date (YYYY-MM-DD), time (HH:MM, 24 hours), completed.
- Dates: title, date (YYYY-MM-DD), completed.

Tasks have no date/time field. If requested to schedule a task at a specific time, create a reminder/date separately and link both to the selected plan if requested. Resolve dates in the user's local timezone. Use summary and list first to select the correct record; if titles are ambiguous, ask the user. Use exact returned source IDs and card IDs. Never guess IDs. Do not reveal unrelated note contents or project finances. Destructive deletion, arbitrary shell commands and bulk raw file edits are not part of this interface.

Examples:

```bash
CLI="$HOME/Library/Application Support/LifeOS/bin/lifeos-dot"
"$CLI" '{"op":"list","type":"tasks","pending":true}'
"$CLI" '{"op":"add","type":"tasks","fields":{"title":"Study deep learning","daily":true}}'
"$CLI" '{"op":"list","type":"projects","query":"app development"}'
"$CLI" '{"op":"get_plan"}'
"$CLI" '{"op":"add","type":"reminders","fields":{"title":"Client follow-up","date":"2026-12-17","time":"15:00"}}'
```

When the user's request requires a layout, first create/list the records, add each to the chosen workspace, then connect the returned card IDs. Do not create duplicates if matching records exist. Report concise results and actual IDs only when helpful.

For timed-out requests:

```bash
"$CLI" --status REQUEST_ID
```

The pending request might have been claimed before the timeout; do not replay automatically. Check current records to determine whether a mutation happened. Replies remain locally under the Dot directory until removed. Do not disclose them outside the user's specifically requested work.

To disable this integration, run on the Mac:

```bash
rm "$HOME/Library/Application Support/LifeOS/Dot/enabled"
```

This stops new requests; revoke Dot's local-computer access in ChatGPT separately if you no longer want it to use your Mac.


## Phone reminders (when the user requests them)

LifeOS v1.2 schedules native Mac notifications from pending reminders. A phone notification requires an independent ChatGPT/Dot scheduled task. When asked to remind the user on both Mac and phone:

1. Resolve and confirm the user's date, local time and timezone; use the same time for both.
2. Create the LifeOS reminder first with the normal local command. Confirm the returned ID; don't create a duplicate if it already exists.
3. Use your supported scheduling capability to create a one-time ChatGPT task that tells the user the reminder title at the requested time. If available, include the LifeOS reminder ID in its name or instructions to help match it later.
4. Confirm LifeOS write and phone scheduling separately. If scheduling is unavailable, say that Mac notification was created but phone scheduling failed; never claim an unverified phone task exists.
5. If the user asks to reschedule, complete or cancel a paired reminder, locate the existing phone task by ID/title and update or cancel it as requested. Avoid duplicates. If ambiguous ask the user. Direct desktop changes do not automatically synchronize with phone tasks.

Phone delivery depends on ChatGPT mobile notification permissions. Never create unsolicited or recurring polling tasks.
