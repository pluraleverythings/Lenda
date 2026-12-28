# Lenda

[![CI](https://github.com/pluraleverythings/lenda/actions/workflows/ci.yml/badge.svg)](https://github.com/pluraleverythings/lenda/actions/workflows/ci.yml)

A paper week planner for iPhone.

## What it does

Lenda writes your calendar out like a paper agenda: one week per page, every event
readable, no space spent on empty hours.

- **One week fills the screen.** Swipe for the next one, or drag the dial under the header
  to tune through the year. Tap the dates to jump anywhere within ten years; the **today**
  key brings you back, and its lamp is lit when you're there.
- **Times you can scan.** Each time is a badge edged in its calendar's colour: hour large,
  minutes small, and no minutes on the hour. Back-to-back events have joined badges with
  a dot where one runs into the next. Overlapping events stack like cards, the earlier
  one showing from behind for as long as it lasts.
- **Height follows content.** An empty day is one thin line. Busy days take what they
  need, and spare room is shared between the days that have something on.
- **Nothing is hidden.** A full week gets smaller type, then two columns on busy days,
  then scrolls. There is never a "+3 more".
- **Today in detail.** Start and end, length, place, a strip showing the day to scale,
  and a line marking now.
- **Always current.** Calendar changes appear by themselves. Cancelled events and
  invitations you declined are left out.
- **Tap an event** for its details, or **a day number** for the day's events and an
  on-device summary (iOS 26 with Apple Intelligence).

Lenda only reads calendars. It can't create or edit events yet.

## Look & feel

After Dieter Rams' work for Braun. The page is the casing: warm off-white, or charcoal in
dark mode. Times sit on it like calculator keys, neutral, with the calendar's colour down
one edge. Today's strip is a radio dial with an orange needle at now. Lettering is
Helvetica Neue with small lowercase labels. Orange is reserved for today and now, and
nothing is there only for decoration. Text follows the system text size.

## Architecture

```
Lenda/
  LendaApp.swift               @main, wires up CalendarStore
  ContentView.swift            Access states, refresh on activation and day change
  WeekPlannerView.swift        Header, date picker, one page per week
  WeekDial.swift               The year as a tuning dial; drag or tap to change week
  WeekPage.swift               Seven days in one screen; picks the largest type that fits
  DaySection.swift             One day: compact lines, or today in detail
  TimeBadge.swift              The time badge and its coloured shape
  DaySummarySheet.swift        A day's events and its on-device summary
  PermissionView.swift         Shown when calendar access was refused

  CalendarSource.swift         Protocol + plain SourceEvent struct (EventKit-free)
  EventKitCalendarSource.swift Production implementation
  SampleCalendarSource.swift   Fixed sample weeks for screenshots (debug builds only)
  CalendarStore.swift          @MainActor ObservableObject; serves and caches weeks
  DayBucket.swift              One day's events in reading order
  DayEvent.swift               A SourceEvent seen from one day, and its time text
  ClockTime.swift              A time split into hour, minutes and AM/PM
  EventRow.swift               Which events join or overlap, and how badges stack
  DayStrip.swift               Scale behind today's strip
  Theme.swift                  Design tokens (DR namespace)
```

`CalendarSource` keeps EventKit out of the rest of the app and lets the tests drive
`CalendarStore` with a fake. The store asks for one week at a time, which also stays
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
