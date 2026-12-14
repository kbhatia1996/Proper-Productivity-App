import test from "node:test";
import assert from "node:assert/strict";
import { chestReward, dateKey, isScheduled, streak, transactionVersion } from "../web/motivation.mjs";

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
