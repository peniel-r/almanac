# Almanac

A calendar for Windows 11 in C3. Entries are lines of text that git merges. Read [the design](docs/superpowers/specs/2026-12-30-almanac-design.md) before you change how something works, and `D:\repo\AppDesign\AGENTS.md` before you change what the user sees. Name the rule if you deviate from it.

## Commands

- `./build.ps1 test` after each change, `-Filter name` for some of them.
- `./build.ps1 check` before a commit. It takes two to three minutes.
- `./build.ps1 run` starts it with `examples/data` and changes these files. Restore them with git.
- `--look light,accent=FFE600,scale=1.5` tries other settings of Windows: `light`, `dark`, `contrast`, `still`, `opaque`, `accent`, `scale`. `--folder` takes another folder, `--hidden` does not take the focus.

## Never

- Commit, push, make a repository on GitHub or publish a release without being asked. Only a person runs `publish`.
- Add GitHub Actions or another hosted build.
- Raise a budget, disable a warning or skip a check to make something pass.
- Lose an entry. What cannot be read stays in the file, and a real conflict is asked about.
- Use the network.

## Where things are

| | |
| --- | --- |
| `src/data` | Dates, entries, the folder, occurrences. Knows nothing of windows. Every change needs a test |
| `src/look` | Colors and springs of AppDesign |
| `src/render` | The only place that knows Direct2D. Interfaces are called by their slot; compare with the headers of the SDK |
| `src/ui` | `app.c3` what the user does, `draw.c3` the views, `popup.c3`, `widgets.c3`. `edit.c3`, `form.c3`, `parts.c3` and `settings.c3` need no window and have tests |
| `src/win` | Windows: messages, folders, notifications, UI Automation |

## Rules

- Everything that is drawn and can be used goes through `add_part`. So mouse, keyboard and screen readers get it at the same time.
- Draw only when something changed (`is_dirty`, `is_moving`, `wake_at`). No timers.
- A spring for what moves, `fade` for color. Set only `target` and `rate` midway.
- Memory of a frame or a message comes from `tmem`. Entries own their texts: `set_text`, `copy`, `free`.
- Say after a change what you did not try, with the list in AppDesign.
