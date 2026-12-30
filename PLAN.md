# Pending work

As of 2026-12-30, version 0.1.0, commit `ec45c4f`. Everything in the [design](docs/superpowers/specs/2026-12-30-almanac-design.md) is built. This is what is left, the most useful first. The order is a proposal.

Rules for all of it are in [AGENTS.md](AGENTS.md): no GitHub Actions, no network, no raised budgets, and only a person publishes a release.

## 1. Next

- [x] **Start with Windows.** Reminders only appear while Almanac runs.
  - A switch in the settings, off at first (writes `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` with `--tray`).
  - Decided: closing the window hides Almanac to the notification area (tray icon with Open / Quit) so reminders keep working.
  - Note: real sign-in auto-start still needs to be tried on a real Windows sign-in.
- [x] **Only one Almanac at a time.** Enforced per folder via a named mutex; starting Almanac again brings the open (or hidden) window to the front.
- [x] **Change one occurrence of a repeating event.**
  - Asks "Only this one" or "All" when a repeating event is moved, resized, changed or deleted.
  - Decided: separate exception lines in `events.jsonl` with `"of":"<id>","on":"YYYY-MM-DD"` (and `"deleted"` for skipped dates) and deterministic exception IDs so edits to different occurrences merge cleanly in git.
  - Covered by tests for occurrences, git merging, and documented in `docs/files.md`.
- [x] **Import `.ics` files**, for example from Outlook.
  - Available in Settings ("Import .ics"); deterministic UID-based IDs make importing the same file twice idempotent.
  - Reports what could not be taken over (such as unsupported recurrence rules and stripped time zones).
  - Supports `RECURRENCE-ID`, `EXDATE`, `VALARM`, and `VTODO`.

## 2. Later

- [ ] Search for an entry by its text.
- [ ] Undo after moving or deleting an entry. Undo now works only inside text fields.
- [ ] More ways to repeat: every two weeks, or on Monday and Wednesday.
- [ ] Export to `.ics`.
- [ ] Weeks that begin on Sunday.
- [ ] Time zones. Times have none now, on purpose: 12:30 stays 12:30.

## 3. Not tested yet

- [ ] A real screen reader, such as Narrator. Only UI Automation was tried, by script.
- [ ] A real contrast theme of Windows. Only the simulated one of `--look contrast` was tried.
- [ ] Real settings of Windows for scaling, text size, "Animation effects" and "Transparency effects". These were simulated, too.
- [ ] Typing with an input method, such as Japanese.
- [ ] Moving the window between monitors with different scaling.
- [ ] Syncing with git on a phone, and with a second PC. Merges were tested with real git, but on one PC.
- [ ] Tooltips with a real mouse. They were tried in a test build that ignores the pointer leaving the window.

## 4. Known flaws

- [ ] Sliding between two weeks takes about 21 ms for its slowest frame, so it can stutter at 60 Hz. There is no budget for this one.
- [ ] Once, the preview of a new event did not appear while dragging. Ten more tries did not repeat it. A drag that something else cancels, such as a click in another window, would look the same.
- [ ] Hovering over controls costs processor time, so using the mouse over the test window can still make `./build.ps1 check` fail on idle use.

## 5. Before the first release

- [ ] Confirm the name "Almanac". Changing it is easiest before a release.
- [ ] Decide whether the repository becomes public. While it is private, only people with access can download a release.
- [ ] Run `./build.ps1 check` on the commit to be released. It has to be committed and pushed.
- [ ] A person runs `./build.ps1 publish` and types the version.
