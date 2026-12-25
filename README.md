<img src="assets/icon.png" width="128" height="128" alt="">

# Petit Cal

A small calendar for your Mac's menu bar, with a macOS look.

Click the date in the menu bar to see the month, your next events and your reminders, and join a meeting without opening Calendar.

I'm [Hans Quiroz](https://hansquiroz.com), and I made Petit Cal because I wanted [Itsycal](https://www.mowglii.com/itsycal/), Sanjay Madan's menu bar calendar, to look like a part of macOS. I kept the engine that reads your events and rewrote the interface in SwiftUI.

[**Download for your Mac**](https://github.com/NoviZXC/PetitCal/releases/latest) (macOS 27, Apple silicon)

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark.png"><img src="assets/panel.png" alt="The panel with the month, the next events and the details of a meeting" width="720"></picture>
  <br>
  <sub>All screenshots use made-up events.</sub>
</p>

## Features

- The menu bar icon shows today's date in a calendar. It can also show the month, the day of the week, or the date and time in your own format.
- A glass panel with the month and your next events. To save space, it can open with only the month and show the rest when you click a day.
- Leaves out the calendars you hide in Calendar, so you only choose them once.
- Create and delete events. (To edit them, open your calendar app.)
- See your reminders, including overdue ones, and check them off.
- Join video meetings with one click.
- A timer, week numbers, highlighted days, colored dots and three sizes.
- Light and dark appearance, in English, Czech, French, German, Italian, Korean, Simplified Chinese and Spanish.
- Updates itself from GitHub, if you want it to.
- Private: your events stay on your Mac. Petit Cal only connects to GitHub, to look for new versions, and only if you allow it. See the [privacy policy](PRIVACY.md).

| New event | Settings |
|---|---|
| <picture><source media="(prefers-color-scheme: dark)" srcset="assets/new-event-dark.png"><img src="assets/new-event.png" alt="The form for a new event" width="420"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="assets/settings-dark.png"><img src="assets/settings.png" alt="The Menu Bar settings" width="420"></picture> |

## What I changed from Itsycal

| | Itsycal | Petit Cal |
|---|---|---|
| **Panel** | Its own window style, with light and dark themes | A glass panel like Control Center's |
| **Settings** | Four tabs in a small window | A window laid out like System Settings |
| **Your calendars** | Choose them in its settings | Also leaves out the ones you hide in Calendar |
| **Menu bar icon** | A filled or outlined date, a calendar grid or Itsycal's face | The date inside a calendar symbol that matches the icons around it |
| **Interface code** | Objective-C and AppKit | Swift: SwiftUI, with AppKit for the menu bar and the panel's window |

I also reworded the Spanish translation, and added made-up events for trying the app without access to your calendars.

In all, about 4,100 lines of Swift replaced about 10,000 lines of Objective-C.

**What comes from Itsycal:** reading and saving events and reminders, finding meeting links, and the timer, as well as most of the features and keyboard shortcuts. The event engine is almost untouched, so improvements to Itsycal can still be brought here.

Petit Cal is a separate app, with its own name, icon and settings. You can keep both installed. If you want the original, [get Itsycal](https://www.mowglii.com/itsycal/): it's free and its author still updates it.

## Installing

1. Download the ZIP from the [latest release](https://github.com/NoviZXC/PetitCal/releases/latest) and extract it.
2. Drag **Petit Cal.app** into **Applications** and open it.
3. Allow access to your calendars when it asks. For reminders, choose **Show Reminders…** in **Settings → Events**.

The first time you open it, Petit Cal asks whether to look for new versions once a day. When there's one, it shows what's new and you choose whether to install it. You can change this, install updates without being asked, or look for one right away in **Settings → General**. Updates are signed, and the app rejects any that aren't.

### If you had ItsycalPlus

Petit Cal is the new name of ItsycalPlus, since 1.3. ItsycalPlus 1.2 or later offers it as an update, and it keeps your settings. After updating:

- macOS asks for access to your calendars and reminders again, because to macOS it's a new app.
- Turn on **Launch at login** again in **Settings → General**, if you used it.
- The file in Applications is still called ItsycalPlus.app. To change that, quit the app and rename it to Petit Cal.app.

Versions 1.0 and 1.1 can't update themselves. Quit ItsycalPlus, delete it and download Petit Cal: it keeps your settings too. Links that start with `itsycalplus://` still work.

## Keyboard shortcuts

You can set a shortcut that shows the panel in Settings. When it's showing:

| Keys | Action |
|---|---|
| ← → | Previous or next month |
| ↑ ↓ | Previous or next year |
| ⇧ and an arrow, or H J K L | Move the selected day |
| Space | Today |
| Return | Show or hide the events, when the panel opens with only the month |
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

Other apps can open a date with `petitcal://date/2026-12-31` or `petitcal://date/now`.

## Building

See [BUILD.md](BUILD.md) and [CONTRIBUTING.md](CONTRIBUTING.md). Debug builds can show made-up events, without access to your calendars, when run with `-SampleData YES`.

The interface is in [`Itsycal/Interface`](Itsycal/Interface), and the event engine is in [`EventCenter.m`](Itsycal/EventCenter.m).

## More from me

[Pulse](https://github.com/NoviZXC/pulse) shows your Mac's battery, power use, temperature and app activity in the menu bar. My other apps are at [hansquiroz.com/apps](https://hansquiroz.com/apps/).

## License

[MIT](LICENSE.txt). Petit Cal is based on Itsycal, by Sanjay Madan. The app includes [MASShortcut](https://github.com/cocoabits/MASShortcut) and [Sparkle](https://sparkle-project.org); see [Licenses.txt](Itsycal/Licenses.txt).
