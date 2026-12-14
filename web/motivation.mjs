export function dateKey(date) {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
}

export function asDate(value) {
  return value?.toDate ? value.toDate() : value instanceof Date ? value : new Date(value);
}

export function isScheduled(task, date) {
  const created = asDate(task.created_at);
  return dateKey(date) >= dateKey(created) &&
    (task.frequency !== "weekly" || date.getDay() === created.getDay());
}

export function streak(task, completionDates, shieldedDates = [], now = new Date()) {
  const today = dateKey(now);
  const created = asDate(task.created_at);
  const day = new Date(created.getFullYear(), created.getMonth(), created.getDate());
  const completed = new Set(completionDates);
  const shields = new Set(shieldedDates);
  let days = 0;
  let isAtRisk = false;
  while (dateKey(day) <= today) {
    if (isScheduled(task, day)) {
      const key = dateKey(day);
      if (completed.has(key) || shields.has(key) || shields.has(`${task.id}_${key}`)) days += 1;
      else if (key === today && days > 0) isAtRisk = true;
      else days = 0;
    }
    day.setDate(day.getDate() + 1);
  }
  return { days, isAtRisk };
}

export function chestReward(checkInId) {
  let hash = 14695981039346656037n;
  for (const byte of new TextEncoder().encode(checkInId)) {
    hash = BigInt.asUintN(64, (hash ^ BigInt(byte)) * 1099511628211n);
  }
  const roll = Number(hash % 100n);
  if (roll < 60) return { type: "coins", amount: 25, title: "25 coins" };
  if (roll < 85) return { type: "cosmetic", value: "pigeon_aura", title: "A new pigeon aura" };
  return { type: "streak_shield", title: "A streak shield" };
}

export function cosmeticActivity(tasks, histories, {
  pigeonId, memberIds = [], shieldedDates = [], shared = false, now = new Date(),
}) {
  const relevant = tasks.filter((task) => shared ? task.task_type === "shared" : task.task_type === "shared" || task.created_by === pigeonId);
  if (!relevant.length) return "active";
  if (relevant.some((task) => !histories[task.id])) return "unknown";
  const members = new Set([...memberIds, pigeonId]);
  const shields = new Set(shieldedDates);
  const today = dateKey(now);
  const earliest = relevant.map((task) => dateKey(asDate(task.created_at))).sort()[0];
  const day = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  let missed = 0;
  while (dateKey(day) >= earliest) {
    const key = dateKey(day);
    const scheduled = relevant.filter((task) => isScheduled(task, day));
    const records = scheduled.flatMap((task) => histories[task.id])
      .filter((item) => item.date === key && (shared ? members.has(item.pigeon_id) : item.pigeon_id === pigeonId));
    if (records.some((item) => item.is_complete)) return "active";
    const protectedDay = records.some((item) => item.shield_protected) ||
      scheduled.some((task) => shields.has(key) || shields.has(`${task.id}_${key}`));
    if (key < today && scheduled.length && !protectedDay && ++missed === 3) return "paused";
    day.setDate(day.getDate() - 1);
  }
  return "active";
}

export function transactionVersion(value) {
  if (!value) return "legacy";
  const date = asDate(value);
  return Number.isNaN(date.getTime()) ? "legacy" : String(date.getTime());
}
