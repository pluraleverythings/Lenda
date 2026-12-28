# Lenda

[![CI](https://github.com/pluraleverythings/lenda/actions/workflows/ci.yml/badge.svg)](https://github.com/pluraleverythings/lenda/actions/workflows/ci.yml)

A paper agenda for iPhone.

## What it does

Lenda writes your calendar out like a paper agenda in three columns: the year, the day, and
what's on.

- **The year** is an upright dial with a tick per day, longer the fuller the day. The needle
  marks the day in focus. Drag it to travel, tap it to jump; it runs ten years either way.
- **The day in focus is drawn large.** Its dial shows the hours to scale against the colour
  of the sky, night to dusk, with a line from each event to its place in the list. Around
  today, tomorrow is large too. Today also has a needle at now, and says what's next.
- **The other days are plain text:** date, hours and titles, beside a thin line of when. An
  empty day is one line.
- **Scroll to change focus.** Days grow as they reach the top. Tap the month to pick a date.
  The **today** key brings you back, and its lamp is lit when you're there.
- **Times you can scan.** Hour large, minutes small, and no minutes on the hour. In a
  large day, each time is a badge edged in its calendar's colour. Back-to-back events have
  joined badges with a dot where one runs into the next. Overlapping events stack like
  cards, the earlier one showing from behind for as long as it lasts.
- **Nothing is hidden.** There is never a "+3 more"; a day too long for the screen scrolls.
- **Always current.** Calendar changes appear by themselves. Cancelled events and
  invitations you declined are left out.
- **Tap an event** for its details, or **a day number** for the day's events and an
  on-device summary (iOS 26 with Apple Intelligence).

Lenda only reads calendars. It can't create or edit events yet.

## Look & feel

After Dieter Rams' work for Braun. The page is the casing: warm off-white, or charcoal in
dark mode. Times sit on it like calculator keys, and the year and the day are radio dials.
Lettering is Helvetica Neue. Orange marks where you are in time and the one thing to press.
The sky behind a day goes by the clock, not by where you are.

Events and titles follow the system text size all the way up. The header, large dates and
times stop growing earlier so the titles keep their room, and lettering on the dials is
fixed; VoiceOver reads the full date and every event instead.

## Architecture

```
Lenda/
  LendaApp.swift               @main, wires up CalendarStore
  ContentView.swift            Access states, refresh on activation and day change
  AgendaView.swift             Header and date picker, over the year dial and the days
  DayScroller.swift            Native scrolling, turned into a position in days
  DayTrack.swift               The arithmetic of that: distances, resting places, steps
  DayReel.swift                Lays out the days from that position, plain or large
  DayDial.swift                A day as an upright scale, and the colours of the sky
  DayStrip.swift               Which hours a day's dial covers
  EventLine.swift              One event in a large day, and the now line
  YearDial.swift               The year as an upright tuning dial
  TimeBadge.swift              The time badge and its coloured shape
  DaySummarySheet.swift        A day's events and its on-device summary
  SummaryService.swift         Protocol for the summary
  AppleFoundationSummaryService.swift  On-device implementation
  PermissionView.swift         Shown when calendar access was refused

  CalendarSource.swift         Protocol + plain SourceEvent struct (EventKit-free)
  EventKitCalendarSource.swift Production implementation
  SampleCalendarSource.swift   Fixed sample weeks for screenshots (debug builds only)
  CalendarStore.swift          @MainActor ObservableObject; serves days, cached by week
  DayBucket.swift              One day's events in reading order
  DayEvent.swift               A SourceEvent seen from one day, and its time text
  ClockTime.swift              A time split into hour, minutes and AM/PM
  EventRow.swift               Which events join or overlap, and how badges stack
  Theme.swift                  Design tokens (DR namespace)
```

`CalendarSource` keeps EventKit out of the rest of the app and lets the tests drive
`CalendarStore` with a fake. The store asks for eight weeks at a time, which also stays
clear of EventKit's four-year limit on a single query.

## Build, run, test

Requires Xcode 16+. Deployment target: iOS 17.

Open `Lenda.xcodeproj`, pick an iPhone simulator and press ⌘R, or ⌘U for the tests. To
see it with sample data, add the launch arguments

```
-sampleCalendar YES -now 2026-12-30T10:20
```

The week of `-now` is typical, the next one very busy, and the one after empty. Add
`-sampleOffset 1` or `2` to start on the busy or empty one.
