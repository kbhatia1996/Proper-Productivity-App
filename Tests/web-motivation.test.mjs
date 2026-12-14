import test from "node:test";
import assert from "node:assert/strict";
import { chestReward, cosmeticActivity, dateKey, isScheduled, streak, transactionVersion } from "../web/motivation.mjs";

const day = (year, month, date) => new Date(year, month - 1, date, 12);

test("chests match the native FNV-1a table and do not reroll", () => {
  const expected = new Map([
    ["task_me_2026-03-08", "coins"],
    ["task_me_2026-11-01", "coins"],
    ["a", "streak_shield"],
  ]);
  for (const [id, type] of expected) {
    assert.equal(chestReward(id).type, type);
    assert.deepEqual(chestReward(id), chestReward(id));
  }
});

test("streak handles DST, at-risk today, and task-specific shields", () => {
  const task = { id: "read", frequency: "daily", created_at: day(2026, 3, 7) };
  assert.deepEqual(streak(task, ["2026-03-07", "2026-03-08"], [], day(2026, 3, 9)), { days: 2, isAtRisk: true });
  assert.deepEqual(streak(task, ["2026-03-07", "2026-03-08"], ["read_2026-03-09"], day(2026, 3, 9)), { days: 3, isAtRisk: false });
  assert.deepEqual(streak(task, ["2026-03-07"], ["other_2026-03-08"], day(2026, 3, 9)), { days: 0, isAtRisk: false });
  const fall = { id: "read", frequency: "daily", created_at: day(2026, 10, 31) };
  assert.equal(streak(fall, ["2026-10-31", "2026-11-01", "2026-11-02"], [], day(2026, 11, 2)).days, 3);
});

test("weekly schedules use creation weekday and never precede creation", () => {
  const task = { id: "weekly", frequency: "weekly", created_at: day(2026, 3, 8) };
  assert.equal(isScheduled(task, day(2026, 3, 1)), false);
  assert.equal(isScheduled(task, day(2026, 3, 15)), true);
  assert.equal(isScheduled(task, day(2026, 3, 16)), false);
  assert.deepEqual(streak(task, ["2026-03-08", "2026-03-15"], [], day(2026, 3, 22)), { days: 2, isAtRisk: true });
  assert.equal(dateKey(day(2026, 3, 8)), "2026-03-08");
});

test("ledger versions match millisecond Firebase timestamps", () => {
  const now = new Date("2026-03-08T12:34:56.789Z");
  assert.equal(transactionVersion(now), "1772973296789");
  assert.equal(transactionVersion({ toDate: () => now }), transactionVersion(now));
  assert.equal(transactionVersion(null), "legacy");
});

const goal = (id = "read", extra = {}) => ({
  id, task_type: "personal", created_by: "me", frequency: "daily", created_at: day(2026, 3, 6), ...extra,
});
const record = (date, extra = {}) => ({ date, pigeon_id: "me", is_complete: true, ...extra });
const activity = (tasks, histories, extra = {}) => cosmeticActivity(tasks, histories, {
  pigeonId: "me", memberIds: ["me", "partner"], now: day(2026, 3, 9), ...extra,
});

test("cosmetics pause at exactly three empty scheduled days, ignoring today, and recover immediately", () => {
  const task = goal();
  assert.equal(activity([task], { read: [] }, { now: day(2026, 3, 8) }), "active");
  assert.equal(activity([task], { read: [] }), "paused");
  assert.equal(activity([task], { read: [record("2026-03-09")] }), "active");
  assert.equal(activity([task], { read: [record("2026-03-09", { is_complete: false })] }), "paused");
  assert.equal(activity([task], { read: [record("2026-03-07")] }), "active");
});

test("inactivity honors weekly scheduling, creation, and both DST transitions", () => {
  const weekly = goal("weekly", { frequency: "weekly", created_at: day(2026, 3, 1) });
  assert.equal(activity([weekly], { weekly: [] }, { now: day(2026, 3, 15) }), "active");
  assert.equal(activity([weekly], { weekly: [] }, { now: day(2026, 3, 16) }), "paused");
  assert.equal(activity([goal("future", { created_at: day(2027, 1, 1) })], { future: [] }), "active");
  const fall = goal("fall", { created_at: day(2026, 10, 30) });
  assert.equal(activity([fall], { fall: [] }, { now: day(2026, 11, 1) }), "active");
  assert.equal(activity([fall], { fall: [] }, { now: day(2026, 11, 2) }), "paused");
  for (const [month, createdDay, secondDay, thirdDay] of [[4, 3, 5, 6], [9, 25, 27, 28]]) {
    const auckland = goal("nz", { created_at: day(2026, month, createdDay) });
    assert.equal(activity([auckland], { nz: [] }, { now: day(2026, month, secondDay) }), "active");
    assert.equal(activity([auckland], { nz: [] }, { now: day(2026, month, thirdDay) }), "paused");
  }
});

test("personal cosmetics ignore partner activity while either partner can restore the shared banner", () => {
  const shared = goal("shared", { task_type: "shared" });
  const mine = goal();
  const theirs = goal("theirs", { created_by: "partner" });
  const histories = { shared: [record("2026-03-09", { pigeon_id: "partner" })], read: [] };
  assert.equal(activity([shared, mine, theirs], histories), "paused");
  assert.equal(activity([shared, mine, theirs], histories, { shared: true }), "active");
  assert.equal(activity([shared, mine], { shared: [], read: [record("2026-03-09")] }, { shared: true }), "paused");
  assert.equal(activity([mine], { read: [] }, { shared: true }), "active");
  assert.equal(activity([mine, goal("other")], { read: [], other: [record("2026-03-08")] }), "active");
});

test("missing histories never penalize and shields skip days without counting as recovery or completions", () => {
  const task = goal();
  assert.equal(activity([task], {}), "unknown");
  assert.equal(activity([], {}), "active");
  assert.equal(activity([task], { read: [] }, { shieldedDates: ["read_2026-03-07"] }), "active");
  assert.equal(activity([task], { read: [] }, { shieldedDates: ["other_2026-03-07"] }), "paused");
  assert.equal(activity([task], { read: [] }, { shieldedDates: ["read_2026-03-09"] }), "paused");
  const shared = goal("shared", { task_type: "shared" });
  const protection = record("2026-03-07", { pigeon_id: "partner", is_complete: false, shield_protected: true });
  assert.equal(activity([shared], { shared: [protection] }, { shared: true }), "active");
  assert.equal(activity([shared], { shared: [protection] }, { shared: true, now: day(2026, 3, 10) }), "paused");
});
