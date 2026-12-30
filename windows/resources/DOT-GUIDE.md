# LifeOS — Windows Dot guide

Use the connected Windows PC (not the cloud computer). First enable the local queue in LifeOS → Dot. Node.js must be installed. In PowerShell:

```powershell
$cli = Join-Path $env:APPDATA "LifeOS\Dot\dot-cli.js"
'{"op":"summary"}' | node $cli -
```

Use stdin to avoid shell JSON quoting issues. No network endpoint or API key. Never edit workspace.json directly. The PC must be online, and ChatGPT Desktop must be running with your own Dot local access enabled. LifeOS remains in the Windows tray after closing its window.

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

Examples (PowerShell):

```powershell
'{"op":"list","type":"tasks","pending":true}' | node $cli -
'{"op":"add","type":"tasks","fields":{"title":"Review project","daily":true}}' | node $cli -
'{"op":"get_plan"}' | node $cli -
node $cli --status REQUEST_ID
```

Do not automatically repeat uncertain mutations. Use the LifeOS Dot menu to disable the queue at any time. Dot access is subject to account and workspace availability. Phone notifications need a separate ChatGPT scheduled reminder.
