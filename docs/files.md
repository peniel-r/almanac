# The files

Almanac keeps everything in one folder, by default `Documents\Almanac`. You can read and change it with any editor, also on a phone. Almanac notices and shows the change.

| File | A line is |
| --- | --- |
| `events.jsonl` | an event |
| `todos.jsonl` | a to-do |
| `calendars.jsonl` | a calendar |
| `.gitattributes` | how git merges them. Almanac writes it once |

## Writing a line by hand

One entry per line, as JSON. Only the title is needed, and for an event its start:

```json
{"title":"Buy milk"}
{"title":"Taxes","due":"2027-01-15"}
```

```json
{"title":"Lunch with Ana","start":"2026-12-30T12:30","end":"2026-12-30T13:30","place":"Café Sol"}
{"title":"Holiday","start":"2026-12-28","end":"2027-01-01"}
{"title":"Run","start":"2026-12-01T18:00","end":"2026-12-01T19:00","repeat":"weekly","until":"2027-03-30"}
```

| Field | For | Value |
| --- | --- | --- |
| `title` | all | Text. The name of a calendar |
| `start`, `end` | events | `2026-12-30T12:30`, or `2026-12-30` for whole days. Then `end` is the last day. Times have no zone: 12:30 stays 12:30 |
| `calendar` | events | The `id` of a calendar |
| `place` | events | Text |
| `repeat` | events | `daily`, `weekly`, `monthly` or `yearly`. A month without a 31st is left out |
| `until` | events | The last day on which it may begin |
| `of`, `on` | events | For one changed or skipped occurrence of a repeating event: `of` is its `id`, `on` is the original day. With `deleted`, that occurrence is skipped |
| `remind` | events | Minutes before the start |
| `due`, `done` | to-dos | A day |
| `notes` | events, to-dos | Text; `\n` starts a new line |
| `color` | calendars | `blue`, `green`, `orange`, `red`, `purple`, `teal`, `pink` or `gray` |

Leave `id`, `v` and `sum` as they are, and leave them out in a new line: Almanac adds them. To delete an entry by hand, don't remove its line, or the next merge may bring it back. Replace everything but `id` and `v` with `"deleted":"2026-12-30"`.

## With git

Almanac never runs git. It works with whatever does: a terminal, a scheduled task, or an app on the phone.

```powershell
cd ~\Documents\Almanac
git init; git add -A; git commit -m "Start"
```

- `v` counts how often each PC has changed the entry, for example `{"desk":2,"laptop":1}`. Each PC needs a name of its own; Almanac takes that of Windows.
- `sum` shows whether a line was changed by hand. That counts as a change by `hand`.
- With `merge=union` in `.gitattributes`, git keeps both versions of a line that was changed on two PCs. It never stops with a conflict.
- Almanac then drops the version that the other one already knows of. If neither knows of the other, it says "1 entry has two versions" and lets you choose. Until then both stay in the file.
- Some apps on phones don't know `merge=union` and write `<<<<<<<` into the file. Almanac skips these lines and keeps what is between them. It shows entries as usual and removes the marks the next time it saves.
- What was deleted leaves a trace for 180 days. A PC that was not merged for longer can bring an entry back.

A line that cannot be read stays in the file as it is, and Almanac says so.
