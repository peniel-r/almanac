# Almanac: design

Approved in conversation on 2026-12-30: "sounds right, run with it", with local files instead of accounts, in C3, and with whatever build chain fits C3 best. Points marked **(call)** were decided while writing this down.

## Why

One Windows app for appointments, the agenda and to-dos, used every day, that shows what [AppDesign](../../../../AppDesign/README.md) looks like in a whole app. The data belongs to the user: plain text in a folder that git carries to other PCs and to a phone.

**Not wanted:** accounts, servers, network access, a database, sync inside the app, hosted builds, other systems than Windows 11.

**It has failed if** a merge in git loses an entry, if a file can only be read by this app, or if it costs anything while nobody uses it.

## What the user sees

```text
┌ frost ─────────────────────────────────────────────┐
│ ‹ Today ›  December 2026   Day [Week] Month Agenda │
├ pastel ──┬──────────────────────────────┬──────────┤
│ mini     │ Mon 28  Tue 29  Wed 30       │ To do    │
│ month    │ ┌─────┐                      │ ☐ Taxes  │
│ ☑ Work   │ │Call │  ┌──────┐            │ ☑ Call   │
│ ☑ Home   │ └─────┘  │Lunch │            │ + Add    │
└──────────┴──────────┴──────┴────────────┴──────────┘
```

| Part | Behaves | Rule |
| --- | --- | --- |
| Views | Change by 72 px in the direction of navigation | V7 |
| Current view | A tab cut out of the pastel | M5 |
| An event | Opens a popup that grows out of it; another click turns it around at its speed | V3, V5, V6 |
| Dragging | Moves or resizes an event, and its neighbors make room. A to-do dropped on the week reserves time | V8 |
| A finished to-do | Fades and shrinks, then the gap closes | V9 |
| Deleting | Asks first, over a veil | M6 |
| Keyboard, contrast theme, "Animation effects" off | Everything works | W1 to W4 |
| Reminders | A notification while Almanac runs | |

**(call)** The popup is drawn inside the window, so it can grow. Windows' acrylic is only behind the header. A popup is an opaque frost, as M4 says for a surface without a backdrop.

## Data

A folder that the user chooses, by default `Documents\Almanac`:

| File | A line is |
| --- | --- |
| `events.jsonl` | an appointment |
| `todos.jsonl` | a to-do |
| `calendars.jsonl` | a calendar with its name and color |
| `.gitattributes` | `*.jsonl merge=union text eol=lf` |

```json
{"id":"k3v9x2m7qa","title":"Lunch with Ana","start":"2026-12-30T12:30","end":"2026-12-30T13:30","calendar":"home","v":{"desk":2}}
{"id":"p81mzc4t0e","title":"Taxes","due":"2027-01-15","done":"2027-01-03","v":{"desk":1,"laptop":1}}
```

- **JSONL and not SQLite or CSV.** SQLite is one binary file: git can neither show nor merge its changes. CSV has no room for optional fields or several lines of notes.
- **Times are local, without a zone.** An appointment at 12:30 stays at 12:30.
- **Sorted by time, then id**, so a change is one line in `git diff`.
- **`v` counts the changes of each PC.** With `merge=union`, git keeps both versions of a line that changed on two PCs, and never stops with a conflict. The counters tell which version is older; that one is dropped. If neither is, both sides changed the entry, and Almanac asks. It never decides that silently.
- **`sum` is a checksum of the rest of the line.** If it does not match, the line was changed by hand, for example on a phone, and counts as a change by `hand`. So such a change is not lost either. A new line needs neither `id`, `v` nor `sum`: `{"title":"Buy milk"}` in `todos.jsonl` is enough. Its id comes from its text, so two PCs give it the same one.
- **Deleted entries stay as `{"id":…,"deleted":"2026-12-30","v":…}`** for 180 days, or a merge could bring them back.
- **Markers of a conflict** (`<<<<<<<`) are skipped, for git programs that do not know `union`.
- **A line that cannot be read is kept as it is** and reported. Fields that this version does not know are kept, too.
- **A file is replaced as a whole**, after the new one is on the disk. Before that it is read again, so nothing that git has just written is lost.
- **Almanac never runs git.** It watches the folder and shows what a `git pull` brought.

Settings of the PC (folder, name of the PC, place of the window) are in `%APPDATA%\Almanac\settings.json`, not in the folder of the data.

**Repeating (call):** `"repeat":"daily|weekly|monthly|yearly"`, with an optional `"until"`. Changing one occurrence alone is not in the first version.

## Approaches

| | For | Against |
| --- | --- | --- |
| **C3 alone: `c3c` builds, tests and links; Direct2D is called from C3** | One language, one tool. Tests report leaks, AddressSanitizer is a setting | Direct2D's interfaces have to be declared by hand |
| C3 with the C++ renderer of Brim, built by Zig, Ninja and `mate.c` | The renderer exists | Four tools and three languages, and C3 would be linked by a toolchain it does not expect |
| An app for Lunette | Least code | A week drawn on its canvas has no keyboard and no screen reader. Not C3 |

Chosen: the first. A test on 2026-12-30 built, tested and linked with `c3c` alone. Its tests found a leak, and AddressSanitizer a write behind an array.

## Build and release

- `project.json` describes the build, `build.ps1` is the one command for people: `build`, `test`, `asan`, `bench`, `check`, `release`, `install`, `publish`. No Zig, Ninja or `mate.c`.
- `check` runs the tests and the sanitizer at the same time, in folders of their own, and then measures the budgets with the PC to itself.
- The version is only in `project.json`.
- `release` makes the zip and its SHA-256 in `dist` and changes nothing else.
- `publish` needs a clean commit that passed `check`, shows what it will do, and asks a person to type the version. It cannot run without a person at the keyboard. No GitHub Actions.
- **(call)** The release is optimized but keeps C3's safety checks: stopping is better than damaging someone's calendar.

## Budgets

| | Limit |
| --- | --- |
| Private memory | 30 MB |
| Idle | 0.2% of a core, and it wakes up only for the next reminder and, while the window can be seen, once a minute for the line of the current time |
| Start to the first frame | 300 ms |
| A frame of the week, 1200 × 800 | 12 ms |
| Reading 10,000 entries | 200 ms |
| Program | 1.5 MB |

## Left to the builder

The layout in detail, the shortcuts, how the modules are divided, and the icons. **(call)** The few icons are drawn by the app as 1 px lines: those of Oxygen are under the LGPL, and this app needs about ten.
