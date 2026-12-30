# Almanac

A calendar, an agenda and a list of to-dos for Windows 11. Everything is plain text in a folder of yours: no account, no server, no network access. Git can carry it to other PCs and to a phone.

- **Day, week, month and agenda**, with calendars in colors, events that repeat, and reminders while it runs.
- **Drag** an event to another time, its lower edge to make it longer, or a to-do onto the week to reserve time for it.
- **Files made for git.** One line for each entry. If you change different entries on two PCs, they merge by themselves. If you change the same one on both, Almanac asks. See [the files](docs/files.md).
- **Small.** One program of about 0.5 MB that needs nothing else and does nothing while you don't use it.

It follows the look and the motion of AppDesign: surfaces tinted with your accent color, popups that grow out of what opened them, and springs that never overshoot. Contrast themes, "Animation effects", "Transparency effects" and "Text size" of Windows count.

## Keys

| | |
| --- | --- |
| Left, Right | Back, forward |
| D, W, M, A | Day, week, month, agenda |
| T, N | Today, new event |
| Tab, Enter | Go to the next part, use it |
| Space | Finish the to-do |
| Delete | Delete the event or to-do |
| Alt with arrows | Move the event by 15 minutes or a day. With Shift, change its length |
| Ctrl+Enter, Esc | In a popup: save, cancel |
| Up, Down | In a field with a day or a time: change it |

A click next to a popup saves it.

## Build

Needs [C3](https://c3-lang.org) 0.8.7 (`scoop install main/c3`) and the Build Tools of Visual Studio with the Windows SDK.

```powershell
./build.ps1 run      # with sample data
./build.ps1 check    # tests, AddressSanitizer and budgets
./build.ps1 install  # for this user
```

`Get-Help ./build.ps1` lists the rest. The [design](docs/superpowers/specs/2026-12-30-almanac-design.md) says why things are as they are.

## Not in this version

Changing one occurrence of a repeating event alone, time zones, weeks that begin on Sunday, and importing `.ics` files.
