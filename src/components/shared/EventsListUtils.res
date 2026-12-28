let dayMs = 86400000.

let getDayName = (i: int): string =>
  switch i {
  | 0 => "Sun"
  | 1 => "Mon"
  | 2 => "Tue"
  | 3 => "Wed"
  | 4 => "Thu"
  | 5 => "Fri"
  | 6 => "Sat"
  | _ => "?"
  }

let getMonthName = (i: int): string =>
  switch i {
  | 0 => "Jan"
  | 1 => "Feb"
  | 2 => "Mar"
  | 3 => "Apr"
  | 4 => "May"
  | 5 => "Jun"
  | 6 => "Jul"
  | 7 => "Aug"
  | 8 => "Sep"
  | 9 => "Oct"
  | 10 => "Nov"
  | 11 => "Dec"
  | _ => "?"
  }



let getFullDayName = (i: int): string =>
  switch i {
  | 0 => "Sunday"
  | 1 => "Monday"
  | 2 => "Tuesday"
  | 3 => "Wednesday"
  | 4 => "Thursday"
  | 5 => "Friday"
  | 6 => "Saturday"
  | _ => "?"
  }

// The calendar day an instant falls on in a time zone, read off Intl: the
// zone's date, its weekday (0 = Sunday) and the UTC instant of its midnight.
// The lists bucket by the region's zone (LocaleContext.timezone, the one the
// IntlProvider prints dates in), never the browser's: a viewer abroad must
// see "Saturday · Oct 10" over the same events a viewer in Tokyo does.
type zonedDay = {
  year: int,
  month: int, // 0-based, as Js.Date
  day: int,
  weekday: int,
  dayStartMs: float,
}

let zonedDayOf: (float, string) => zonedDay = %raw(`
  (() => {
    const formats = new Map();
    const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
    return function (ms, timeZone) {
      let format = formats.get(timeZone);
      if (!format) {
        format = new Intl.DateTimeFormat("en-US", {
          timeZone,
          year: "numeric", month: "numeric", day: "numeric",
          hour: "numeric", minute: "numeric", second: "numeric", hourCycle: "h23",
          weekday: "short",
        });
        formats.set(timeZone, format);
      }
      const parts = {};
      for (const p of format.formatToParts(new Date(ms))) parts[p.type] = p.value;
      const year = +parts.year, month = +parts.month - 1, day = +parts.day;
      // The zone's offset at this instant: its wall clock read as UTC, minus
      // the instant (whole seconds; Intl drops the milliseconds).
      const wallAsUtc = Date.UTC(year, month, day, +parts.hour % 24, +parts.minute, +parts.second);
      const offsetMs = wallAsUtc - Math.floor(ms / 1000) * 1000;
      return {
        year, month, day,
        weekday: WEEKDAYS.indexOf(parts.weekday),
        dayStartMs: Date.UTC(year, month, day) - offsetMs,
      };
    };
  })()
`)

// The zone's calendar date of an instant as "YYYY-MM-DD", the key court and
// player availability rows carry. Never the runtime's own date getters: the
// server renders in UTC, so a Tokyo midnight read there is the day before and
// the server's HTML would not match the browser's.
let isoDateIn = (date: Js.Date.t, timeZone: string): string => {
  let z = zonedDayOf(date->Js.Date.getTime, timeZone)
  let pad = n => n->Int.toString->String.padStart(2, "0")
  z.year->Int.toString ++ "-" ++ pad(z.month + 1) ++ "-" ++ pad(z.day)
}

type bucketSetup = {
  timeZone: string,
  todayStartMs: float,
  // Midnight, in the zone, of the day `days` after today.
  dateFromOffset: float => Js.Date.t,
  // The zone's weekday (0 = Sunday) of an instant.
  dayIndexOf: Js.Date.t => int,
  // The zone's midnight of the day an instant falls on, for "same day" tests.
  dayStartOf: Js.Date.t => float,
  weekendBucketKey: string,
  nextWeekStartOffset: int,
  nextWeekEndOffset: int,
}

// `now` is for tests; the pages leave it to the clock.
let makeBucketSetup = (~timeZone: string, ~now: option<float>=?): bucketSetup => {
  let nowMs = now->Option.getOr(Js.Date.now())
  let today = zonedDayOf(nowMs, timeZone)
  let todayStartMs = today.dayStartMs
  // Step to noon of the target day, then back to its midnight, so a zone
  // that changes its clocks lands on the real midnight rather than 24h on.
  let dateFromOffset = (days: float): Js.Date.t =>
    Js.Date.fromFloat(zonedDayOf(todayStartMs +. days *. dayMs +. dayMs /. 2., timeZone).dayStartMs)
  let dayIndexOf = (date: Js.Date.t): int => zonedDayOf(date->Js.Date.getTime, timeZone).weekday
  let dayStartOf = (date: Js.Date.t): float => zonedDayOf(date->Js.Date.getTime, timeZone).dayStartMs
  let dayOfWeekI = today.weekday
  let nextWeekStartOffset = if dayOfWeekI == 0 {
    1
  } else {
    8 - dayOfWeekI
  }
  let nextWeekEndOffset = nextWeekStartOffset + 6
  let daysToSat = 6 - dayOfWeekI
  let weekendBucketKey = if dayOfWeekI == 0 || dayOfWeekI == 6 {
    "today"
  } else if daysToSat == 1 {
    "tomorrow"
  } else {
    Int.toString(daysToSat)
  }
  {
    timeZone,
    todayStartMs,
    dateFromOffset,
    dayIndexOf,
    dayStartOf,
    weekendBucketKey,
    nextWeekStartOffset,
    nextWeekEndOffset,
  }
}

// Whole days between today's midnight and the midnight of the event's day,
// both in the zone, so an event late in the evening stays on its own day.
let getBucketKey = (~setup: bucketSetup, eventMs: float): string => {
  let dayDiff = Math.round((zonedDayOf(eventMs, setup.timeZone).dayStartMs -. setup.todayStartMs) /. dayMs)
  if dayDiff == 0. {
    "today"
  } else if dayDiff == 1. {
    "tomorrow"
  } else {
    Int.toString(dayDiff->Float.toInt)
  }
}

// Pure version — labels must be provided by caller (from render context) via getBucketLabel below.
// Returns (isNextWeek, dayIndex, date) for use when building bucket metadata.
// dayIndex is the zone's weekday, 0=Sun..6=Sat. Callers must translate the day
// name and "Next" prefix. date is the raw Js.Date.t so callers can format it
// with ReactIntl, which prints it in the same zone.
let getBucketDateDetails = (~setup: bucketSetup, key: string): (bool, int, Js.Date.t) => {
  let n = key->Int.fromString->Option.getOr(0)
  let date = setup.dateFromOffset(n->Int.toFloat)
  let dayIndex = setup.dayIndexOf(date)
  let isNextWeek = n >= setup.nextWeekStartOffset && n <= setup.nextWeekEndOffset
  (isNextWeek, dayIndex, date)
}

// Returns all bucket keys in chronological order (past → today → tomorrow → future).
// Always includes "today" and "tomorrow" in the output; callers should filterMap
// against their event dict to skip missing buckets.
let sortBucketKeys = (keys: array<string>): array<string> => {
  let otherKeys =
    keys
    ->Array.filter(k => k != "today" && k != "tomorrow")
    ->Array.toSorted((a, b) =>
      Float.fromInt(a->Int.fromString->Option.getOr(0) - b->Int.fromString->Option.getOr(0))
    )
  let pastKeys = otherKeys->Array.filter(k => k->Int.fromString->Option.getOr(0) < 0)
  let futureKeys = otherKeys->Array.filter(k => k->Int.fromString->Option.getOr(0) >= 2)
  [...pastKeys, "today", "tomorrow", ...futureKeys]
}

module Filter = {
  type t = ByDate(Js.Date.t) | ByAfter(string) | ByBefore(string) | ByAfterDate(Js.Date.t)
  // The server ignores afterDate whenever a cursor is present, so the two
  // cursors and afterDate exclude each other: setting one clears the rest.
  // Otherwise a leftover cursor swallows a picked date, and a leftover
  // afterDate keeps the calendar on a day the page no longer starts from.
  let updateParams = (filter, params) =>
    switch filter {
    | ByAfter(cursor) =>
      params
      ->Router.ImmSearchParams.set("after", cursor)
      ->Router.ImmSearchParams.delete("before")
      ->Router.ImmSearchParams.delete("afterDate")
    | ByBefore(cursor) =>
      params
      ->Router.ImmSearchParams.set("before", cursor)
      ->Router.ImmSearchParams.delete("after")
      ->Router.ImmSearchParams.delete("afterDate")
    | ByDate(date) => params->Router.ImmSearchParams.set("selectedDate", date->Js.Date.toDateString)
    | ByAfterDate(date) =>
      params
      ->Router.ImmSearchParams.set("afterDate", date->Js.Date.toISOString)
      ->Router.ImmSearchParams.delete("after")
      ->Router.ImmSearchParams.delete("before")
    }

  // The day the calendar highlights. None under a cursor, since the list then
  // follows the cursor rather than afterDate (older links can carry both).
  let selectedDate = params =>
    switch (params->Router.ImmSearchParams.get("after"), params->Router.ImmSearchParams.get("before")) {
    | (None, None) =>
      params->Router.ImmSearchParams.get("afterDate")->Option.map(d => Js.Date.fromString(d))
    | _ => None
    }
}

let bucketEvents = (
  ~setup: bucketSetup,
  ~getStartDate: 'a => option<Util.Datetime.t>,
  ~filterByDate: option<Js.Date.t>,
  events: array<'a>,
): Js.Dict.t<array<'a>> => {
  let dict: Js.Dict.t<array<'a>> = Js.Dict.empty()
  events->Array.forEach(event => {
    getStartDate(event)->Option.forEach(startDate => {
      let eventMs = startDate->Util.Datetime.toDate->Js.Date.getTime
      let shouldInclude = switch filterByDate {
      | None => true
      | Some(f) => eventMs > f->Js.Date.getTime
      }
      if shouldInclude {
        let key = getBucketKey(~setup, eventMs)
        switch dict->Js.Dict.get(key) {
        | None => dict->Js.Dict.set(key, [event])
        | Some(existing) => dict->Js.Dict.set(key, [...existing, event])
        }
      }
    })
  })
  dict
}

let scrollToGroup: string => unit = %raw(`function(key) {
  var el = document.getElementById("bucket-" + key);
  if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' });
}`)

/** How far ahead the events pages ask for availability. The availability
 feature only accepts availability up to this many days out, so anything
 further is rows the server looks up for days nobody can see: at 28 days the
 events page fetched about twice the court and player rows it could show. */
let availabilityWindowDays = 14.

let dateOnly = (d: Js.Date.t) => d->Js.Date.toISOString->String.slice(~start=0, ~end=10)

let availabilityFromDate = () => Js.Date.make()->dateOnly

let availabilityToDate = () =>
  Js.Date.fromFloat(Js.Date.now() +. availabilityWindowDays *. 86400000.)->dateOnly
