// Server regression tests for the AI day finder prompt (PR #119 review).
// Run with: npm test  (builds with tsc, then uses Node's built-in test runner)
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  buildDayFinderPrompt,
  blockedDaysFrom,
  slotKeysFor,
} = require("../lib/availability");

// A 10 AM to noon booking on 2 Jan 2030, saved the way the app saves it.
const twoHourBooking = {
  packageName: "Family Portrait",
  session: { when: "2030-01-02T10:00:00.000", location: "Bintulu" },
  slotKeys: ["2030-01-02T02", "2030-01-02T03"],
  deposit: { status: "paid" },
  balance: { status: "pending" },
};
// The app saves blocked days as `blockedDays` on studioConfig/schedule.
const schedule = { days: [1, 2, 3, 4, 5, 6, 7], blockedDays: ["2030-01-03"] };

const candidates = [
  { date: "2030-01-02", time: "09:00" }, // 1 h ends at 10:00, fits
  { date: "2030-01-02", time: "10:00" }, // booked
  { date: "2030-01-02", time: "11:00" }, // inside the 10 to 12 booking
  { date: "2030-01-02", time: "12:00" }, // starts as the booking ends
  { date: "2030-01-03", time: "09:00" }, // blocked day
  { date: "2030-01-04", time: "09:00" }, // free
];

function build(durationHours) {
  return buildDayFinderPrompt({
    candidates,
    sessionType: "Portrait",
    timeOfDay: "Morning",
    durationHours,
    bookings: [twoHourBooking],
    packages: [{ id: "p1", name: "Family Portrait", category: "Family", price: 300 }],
    configs: [schedule],
  });
}

const listed = (result) => result.candidates.map((c) => `${c.date} ${c.time}`);

test("11 AM during a 10 AM to noon booking is not offered", () => {
  const result = build(1);
  assert.ok(!listed(result).includes("2030-01-02 11:00"));
  assert.ok(!listed(result).includes("2030-01-02 10:00"));
  assert.ok(!result.prompt.includes('"time":"11:00"'));
  assert.ok(listed(result).includes("2030-01-02 12:00"));
});

test("a day saved in blockedDays is not offered", () => {
  const result = build(1);
  assert.ok(!listed(result).some((c) => c.startsWith("2030-01-03")));
  assert.ok(!result.prompt.includes('"date":"2030-01-03"'));
  assert.deepEqual([...blockedDaysFrom([schedule])], ["2030-01-03"]);
});

test("the whole session length must be free", () => {
  // A 2-hour session at 9 AM would run into the 10 AM booking.
  const result = build(2);
  assert.ok(!listed(result).includes("2030-01-02 09:00"));
  assert.deepEqual(listed(result), ["2030-01-02 12:00", "2030-01-04 09:00"]);
  assert.ok(result.prompt.includes("(2 hours)"));
});

test("older bookings without slotKeys use their session time and length", () => {
  const legacy = { ...twoHourBooking, slotKeys: undefined, durationHours: 2 };
  const result = buildDayFinderPrompt({
    candidates,
    sessionType: "Portrait",
    timeOfDay: "Morning",
    bookings: [legacy],
    packages: [],
    configs: [],
  });
  assert.ok(!listed(result).includes("2030-01-02 11:00"));
});

test("cancelled bookings free their slot", () => {
  const cancelled = { ...twoHourBooking, deposit: { status: "cancelled" } };
  const result = buildDayFinderPrompt({
    candidates,
    sessionType: "Portrait",
    timeOfDay: "Morning",
    bookings: [cancelled],
    packages: [],
    configs: [],
  });
  assert.ok(listed(result).includes("2030-01-02 11:00"));
});

test("slot keys match the app's UTC hour format", () => {
  assert.deepEqual(slotKeysFor("2030-01-02", 10 * 60, 120), ["2030-01-02T02", "2030-01-02T03"]);
});
