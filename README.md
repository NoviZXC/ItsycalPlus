# ItsycalPlus

A small calendar for your Mac's menu bar, with a macOS look.

ItsycalPlus is based on [Itsycal](https://www.mowglii.com/itsycal/) by Sanjay Madan. It keeps Itsycal's event engine and has a new interface written in SwiftUI. It's a separate app: it doesn't replace Itsycal, share its settings or get its updates.

## Features

- The menu bar icon shows today's date in a calendar. It can also show the month, the day of the week, or the date and time in your own format.
- A glass panel with the month and your next events.
- Create and delete events. (To edit them, open your calendar app.)
- See your reminders, including overdue ones, and check them off.
- Join video meetings with one click.
- A timer, week numbers, highlighted days, colored dots and three sizes.
- Light and dark appearance, in English, Czech, French, German, Italian, Korean, Simplified Chinese and Spanish.

ItsycalPlus needs macOS 27.

## Keyboard shortcuts

You can set a shortcut that shows the panel in Settings. When it's showing:

| Keys | Action |
|---|---|
| ← → | Previous or next month |
| ↑ ↓ | Previous or next year |
| ⇧ and an arrow, or H J K L | Move the selected day |
| Space | Today |
| ⌘N | New event |
| ⌘J | Join the current meeting |
| ⌘O | Open the calendar app |
| ⇧⌘T | Go to a date |
| ⌃J ⌃K | Show more or fewer weeks |
| P | Pin the panel |
| W | Show week numbers |
| . | Show event locations |
| # | Show the day and week of the year |
| ⌥⌘R | Refresh |
| ⌘, | Settings |

Type a number before moving to repeat it: `3 →` goes three months forward.

Other apps can open a date with `itsycalplus://date/2026-12-31` or `itsycalplus://date/now`.

## Building

See [BUILD.md](BUILD.md) and [CONTRIBUTING.md](CONTRIBUTING.md). Debug builds can show made-up events, without access to your calendars, when run with `-SampleData YES`.

## License

[MIT](LICENSE.txt). Itsycal is © Sanjay Madan.
