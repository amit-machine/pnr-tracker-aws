export function canTrackPnr(status) {
  if (!status) {
    return false;
  }

  if (isChartPrepared(status.chart?.status)) {
    return false;
  }

  const journeyDate = parseRailkitDate(status.journey?.dateOfJourney);

  if (!journeyDate) {
    return false;
  }

  return journeyDate > new Date();
}

// --------------------------------------------------
// Check whether the railway chart has been prepared
// --------------------------------------------------

export function isChartPrepared(chartStatus) {
  const chart = String(chartStatus || "").toLowerCase();

  if (!chart) {
    return false;
  }

  return chart.includes("prepared") && !chart.includes("not prepared");
}

// --------------------------------------------------
// Human-readable reason tracking stopped
// --------------------------------------------------

export function stopReasonLabel(stopReason) {
  switch (stopReason) {
    case "CHART_PREPARED":
      return "Chart prepared";
    case "ALL_CONFIRMED":
      return "All passengers confirmed";
    case "ALL_CANCELLED":
      return "All passengers cancelled";
    case "JOURNEY_OVER":
      return "Journey completed";
    case "INVALID_PNR":
      return "PNR no longer available";
    case "UNCONFIRMED":
      return "Email subscription was not confirmed in time";
    default:
      return null;
  }
}

// --------------------------------------------------
// Human-readable passenger status label
// --------------------------------------------------

export function statusLabel(status) {
  const value = String(status || "Not available").toUpperCase();

  if (value.startsWith("CNF") || value === "CONFIRMED") {
    return "Confirmed";
  }

  if (value.includes("WL")) {
    return "Waiting List";
  }

  if (value.startsWith("RAC")) {
    return "RAC";
  }

  if (value.startsWith("CAN") || value === "CANCELLED") {
    return "Cancelled";
  }

  return status || "Not available";
}

export function parseRailkitDate(value) {
  if (!value) {
    return null;
  }

  // Expected:
  // "Sep 2, 2026 3:30:00 PM"

  const match = value.match(
    /^([A-Za-z]{3})\s+(\d{1,2}),\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(AM|PM)$/i,
  );

  if (!match) {
    return null;
  }

  const [, monthName, day, year, hourString, minute, secondString, amPm] =
    match;

  const months = {
    Jan: 0,
    Feb: 1,
    Mar: 2,
    Apr: 3,
    May: 4,
    Jun: 5,
    Jul: 6,
    Aug: 7,
    Sep: 8,
    Oct: 9,
    Nov: 10,
    Dec: 11,
  };

  const month = months[monthName];

  if (month === undefined) {
    return null;
  }

  let hour = Number(hourString);

  if (amPm.toUpperCase() === "PM" && hour !== 12) {
    hour += 12;
  }

  if (amPm.toUpperCase() === "AM" && hour === 12) {
    hour = 0;
  }

  // Railkit date/time is IST.
  const utcMilliseconds =
    Date.UTC(
      Number(year),
      month,
      Number(day),
      hour,
      Number(minute),
      Number(secondString || 0),
    ) -
    5.5 * 60 * 60 * 1000;

  return new Date(utcMilliseconds);
}

// --------------------------------------------------
// Date / time helpers (all shown in Indian time)
// --------------------------------------------------

const IST = "Asia/Kolkata";

function validDate(value) {
  if (!value) {
    return null;
  }

  const date = value instanceof Date ? value : new Date(value);

  return Number.isNaN(date.getTime()) ? null : date;
}

function format(value, options) {
  const date = validDate(value);

  return date
    ? new Intl.DateTimeFormat("en-IN", { timeZone: IST, ...options }).format(date)
    : null;
}

export function formatTime(value) {
  return format(value, { hour: "numeric", minute: "2-digit", hour12: true });
}

export function formatDay(value) {
  return format(value, { weekday: "short", day: "numeric", month: "short" });
}

export function formatDuration(from, to) {
  const start = validDate(from);
  const end = validDate(to);

  if (!start || !end || end <= start) {
    return null;
  }

  const minutes = Math.round((end - start) / 60000);
  const days = Math.floor(minutes / 1440);
  const hours = Math.floor((minutes % 1440) / 60);
  const mins = minutes % 60;

  return [days && `${days}d`, hours && `${hours}h`, mins && `${mins}m`]
    .filter(Boolean)
    .join(" ");
}

// --------------------------------------------------
// Human-readable travel class (SL -> "Sleeper (SL)")
// --------------------------------------------------

const CLASS_NAMES = {
  SL: "Sleeper",
  "1A": "AC First Class",
  "2A": "AC 2 Tier",
  "3A": "AC 3 Tier",
  "3E": "AC 3 Economy",
  CC: "AC Chair Car",
  EC: "Executive Chair Car",
  EV: "Vistadome Executive",
  VC: "Vistadome Chair Car",
  VS: "Vistadome Sleeper",
  "2S": "Second Sitting",
  FC: "First Class",
  EA: "Anubhuti Class",
};

export function classLabel(code) {
  const key = String(code || "").trim().toUpperCase();

  if (!key) {
    return null;
  }

  return CLASS_NAMES[key] ? `${CLASS_NAMES[key]} (${key})` : key;
}

// --------------------------------------------------
// Colour tone for a passenger status
// --------------------------------------------------

export function statusTone(status) {
  const value = String(status || "").toUpperCase();

  if (value.startsWith("CNF") || value === "CONFIRMED") {
    return "success";
  }

  if (value.startsWith("RAC")) {
    return "warning";
  }

  if (value.includes("WL")) {
    return "danger";
  }

  return "neutral";
}
