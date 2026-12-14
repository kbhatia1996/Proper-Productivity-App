import { initializeApp } from "https://www.gstatic.com/firebasejs/10.14.1/firebase-app.js";
import {
  createUserWithEmailAndPassword,
  getAuth,
  GoogleAuthProvider,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signInWithPopup,
  signOut,
  updateProfile,
} from "https://www.gstatic.com/firebasejs/10.14.1/firebase-auth.js";
import {
  arrayUnion,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  increment,
  limit,
  onSnapshot,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
} from "https://www.gstatic.com/firebasejs/10.14.1/firebase-firestore.js";
import { streak, chestReward, transactionVersion, cosmeticActivity } from "./motivation.mjs";
import { coverImageSource, prepareCoverPhoto, coverLayout, coverImageStyle, coverFrame, panCover } from "./nest-cover.mjs";

const root = document.querySelector("#app");
const avatars = ["🐦", "🕊️", "🐤", "🦜", "🦉", "🦅", "🦆", "🦢", "🐧", "🐥", "🦩"];

function readTheme() {
  try {
    return localStorage.getItem("ppp-theme") || "dark";
  } catch {
    return "dark";
  }
}

function readReminderPreference() {
  try {
    return localStorage.getItem("ppp-reward-reminders") === "enabled";
  } catch {
    return false;
  }
}

const state = {
  user: null,
  profile: null,
  nest: null,
  tasks: [],
  tasksLoaded: false,
  completions: {},
  claims: null,
  completionErrors: {},
  unverifiedHistories: {},
  screen: "home",
  filter: "both",
  calendarDate: new Date(),
  selectedDate: localDateKey(new Date()),
  authMode: "signin",
  avatar: avatars[0],
  busy: false,
  error: "",
  success: "",
  modalError: "",
  goalDraft: {},
  shopHelp: false,
  coverSource: "",
  coverData: null,
  coverDraft: null,
  coverError: "",
  coverLoading: false,
  coverBusy: false,
  theme: readTheme(),
  remindersEnabled: readReminderPreference(),
};
let auth;
let db;
let profileUnsubscribe;
let nestUnsubscribe;
let tasksUnsubscribe;
let claimsUnsubscribe;
let coverUnsubscribe;
let completionListeners = new Map();
let toastTimer;
let lastReminderDate = "";
let coverDrag = null;
const signOutIcon = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M10 17l5-5-5-5M15 12H3"/><path d="M12 3h6a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-6"/></svg>';

function localDateKey(date) {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
}

function fromDateKey(key) {
  const [year, month, day] = key.split("-").map(Number);
  return new Date(year, month - 1, day);
}

function escapeHtml(value = "") {
  return String(value).replace(/[&<>"']/g, (character) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  })[character]);
}

function asDate(value) {
  if (value?.toDate) return value.toDate();
  if (value instanceof Date) return value;
  return value ? new Date(value) : new Date();
}

function showMessage(message, kind = "error") {
  state[kind] = message;
  render();
  if (kind === "success") {
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      state.success = "";
      render();
    }, 3200);
  }
}

function clearListeners() {
  profileUnsubscribe?.();
  nestUnsubscribe?.();
  tasksUnsubscribe?.();
  claimsUnsubscribe?.();
  clearCover();
  completionListeners.forEach((unsubscribe) => unsubscribe());
  profileUnsubscribe = nestUnsubscribe = tasksUnsubscribe = claimsUnsubscribe = null;
  completionListeners = new Map();
  state.profile = state.nest = null;
  state.tasks = [];
  state.tasksLoaded = false;
  state.completions = {};
  state.completionErrors = {};
  state.unverifiedHistories = {};
  state.claims = null;
  state.pendingChest = null;
}

function clearCover() {
  coverUnsubscribe?.();
  coverUnsubscribe = null;
  if (["remove-cover", "cover-editor"].includes(state.modal)) state.modal = null;
  state.coverSource = "";
  state.coverData = state.coverDraft = null;
  coverDrag = null;
  state.coverError = "";
  state.coverLoading = false;
  state.coverBusy = false;
}

function subscribeCover(nestId) {
  coverUnsubscribe?.();
  state.coverSource = "";
  state.coverData = null;
  state.coverError = "";
  state.coverLoading = true;
  const uid = state.user.uid;
  coverUnsubscribe = onSnapshot(doc(db, "nests", nestId, "private", "cover"), (snapshot) => {
    if (state.user?.uid !== uid || state.profile?.nest_id !== nestId) return;
    state.coverLoading = false;
    try {
      const cover = snapshot.exists() ? snapshot.data() : null;
      if (cover) coverLayout(cover);
      state.coverSource = cover ? coverImageSource(cover) : "";
      state.coverData = cover;
      state.coverError = "";
    } catch (error) {
      state.coverSource = "";
      state.coverData = null;
      state.coverError = friendlyError(error);
    }
    render();
  }, (error) => {
    if (state.user?.uid !== uid || state.profile?.nest_id !== nestId) return;
    state.coverLoading = false;
    state.coverSource = "";
    state.coverData = null;
    state.coverError = `Could not load nest cover. ${friendlyError(error)}`;
    render();
  });
}

async function prepareCoverDraft(file) {
  if (state.coverBusy || !state.nest || !state.user) return;
  const nestId = state.nest.id;
  const uid = state.user.uid;
  state.coverBusy = true;
  state.coverError = "";
  render();
  try {
    const cover = await prepareCoverPhoto(file);
    if (state.nest?.id !== nestId || state.user?.uid !== uid) return;
    openCoverEditor(cover);
  } catch (error) {
    if (state.nest?.id === nestId && state.user?.uid === uid) state.coverError = friendlyError(error);
  } finally {
    if (state.nest?.id === nestId && state.user?.uid === uid) {
      state.coverBusy = false;
      render();
      if (state.modal === "cover-editor") root.querySelector("#cover-editor-viewport")?.focus();
    }
  }
}

function openCoverEditor(cover) {
  state.coverDraft = { cover, source: coverImageSource(cover), layout: coverLayout(cover) };
  state.modal = "cover-editor";
  state.modalError = "";
  clearTimeout(toastTimer);
  state.success = "";
  render();
  root.querySelector("#cover-editor-viewport")?.focus();
}

function updateCoverEditor() {
  if (!state.coverDraft) return;
  const layout = state.coverDraft.layout;
  const viewport = root.querySelector("#cover-editor-viewport");
  const image = viewport?.querySelector("img");
  if (image?.naturalWidth && image.naturalHeight) {
    const bounds = viewport.getBoundingClientRect();
    const crop = viewport.querySelector(".cover-crop-frame").getBoundingClientRect();
    const frame = coverFrame(layout, image.naturalWidth, image.naturalHeight, crop.width, crop.height);
    image.style.cssText = `visibility:visible;width:${frame.width}px;height:${frame.height}px;left:${crop.left - bounds.left + frame.x}px;top:${crop.top - bounds.top + frame.y}px`;
  }
  const zoom = root.querySelector("#cover-zoom");
  if (zoom) zoom.value = layout.zoom;
  const label = root.querySelector("#cover-zoom-value");
  if (label) label.textContent = `${layout.zoom.toFixed(2)}×`;
}

async function saveCover(cover) {
  if (state.coverBusy || !state.nest || !state.user) return;
  const nestId = state.nest.id;
  const uid = state.user.uid;
  state.coverBusy = true;
  state.coverError = "";
  state.modalError = "";
  render();
  try {
    if (cover) {
      coverImageSource(cover);
      coverLayout(cover);
    }
    if (state.nest?.id !== nestId || state.user?.uid !== uid) throw new Error("Your nest changed. Please select the photo again.");
    const ref = doc(db, "nests", nestId, "private", "cover");
    if (cover) await setDoc(ref, { ...cover, updated_by: uid, updated_at: serverTimestamp() });
    else await deleteDoc(ref);
    if (state.nest?.id === nestId && state.user?.uid === uid) {
      if (cover) {
        state.modal = null;
        state.coverDraft = null;
      }
      showMessage(cover ? "Your shared nest cover has been updated." : "Your shared nest cover has been removed.", "success");
    }
  } catch (error) {
    if (state.nest?.id === nestId && state.user?.uid === uid) {
      state[cover ? "modalError" : "coverError"] = `Could not ${cover ? "save" : "remove"} nest cover. ${friendlyError(error)}`;
    }
  } finally {
    if (state.nest?.id === nestId && state.user?.uid === uid) {
      state.coverBusy = false;
      render();
    }
  }
}

function savePendingChest(pending) {
  const key = `ppp-pending-chest-${state.user.uid}`;
  if (pending) localStorage.setItem(key, JSON.stringify(pending));
  else localStorage.removeItem(key);
  state.pendingChest = pending;
}

function avatarEmoji(avatar) {
  return ({ pigeon_1: "🐦", pigeon_2: "🕊️", pigeon_3: "🐤", pigeon_4: "🦜" })[avatar] || avatar || "🐦";
}

const googleIcon = `<svg viewBox="0 0 48 48" width="18" height="18" aria-hidden="true"><path fill="#EA4335" d="M24 9.5c3.5 0 6.6 1.2 9.1 3.6l6.8-6.8C35.8 2.4 30.3 0 24 0 14.6 0 6.5 5.4 2.6 13.2l7.9 6.1C12.4 13.6 17.7 9.5 24 9.5z"/><path fill="#4285F4" d="M46.5 24.5c0-1.6-.1-3.1-.4-4.5H24v9h12.7c-.6 3-2.3 5.5-4.8 7.2l7.7 6c4.5-4.2 6.9-10.3 6.9-17.7z"/><path fill="#FBBC05" d="M10.5 28.7A14.5 14.5 0 0 1 9.5 24c0-1.6.3-3.2.9-4.7l-7.9-6.1A24 24 0 0 0 0 24c0 3.9.9 7.5 2.6 10.8l7.9-6.1z"/><path fill="#34A853" d="M24 48c6.5 0 11.9-2.1 15.9-5.8l-7.7-6c-2.1 1.4-4.9 2.3-8.2 2.3-6.3 0-11.6-4.1-13.5-9.8l-7.9 6.1C6.5 42.6 14.6 48 24 48z"/></svg>`;

function renderAuth() {
  const signup = state.authMode === "signup";
  return `
    <main class="auth-layout">
      <section class="auth-story">
        <a class="brand" href="/" aria-label="Proper Productive Pigeons home"><span class="brand-mark">P</span><span>PROPER<br />PRODUCTIVE PIGEONS</span></a>
        <div class="story-copy">
          <p class="eyebrow"><span class="eyebrow-dot"></span> YOUR NEXT LEVEL STARTS TODAY</p>
          <h1>Small habits.<br /><span>Shared victories.</span></h1>
          <p class="story-description">Build consistency one check-in at a time. Create your own goals, invite your person, and celebrate every milestone together.</p>
          <div class="story-stats"><div><b>01</b><span>Set your goals</span></div><div><b>02</b><span>Show up daily</span></div><div><b>03</b><span>Earn your rewards</span></div></div>
        </div>
        <div class="story-footer"><span class="tiny-orbit">✦</span> A little progress, every day.</div>
      </section>
      <section class="auth-side">
        <div class="auth-card">
          <div class="mobile-brand"><span class="brand-mark">P</span><span>PROPER PRODUCTIVE PIGEONS</span></div>
          <p class="eyebrow">${signup ? "START YOUR JOURNEY" : "WELCOME BACK"}</p>
          <h2>${signup ? "Create your account" : "Good to see you."}</h2>
          <p class="muted">${signup ? "Your next chapter starts with one small step." : "Sign in and pick up where you left off."}</p>
          <div class="auth-switch" role="tablist">
            <button type="button" data-action="auth-mode" data-mode="signin" class="${signup ? "" : "selected"}">Sign in</button>
            <button type="button" data-action="auth-mode" data-mode="signup" class="${signup ? "selected" : ""}">Create account</button>
          </div>
          ${state.error ? `<div class="alert error" role="alert">${escapeHtml(state.error)}</div>` : ""}
          <form id="auth-form" class="form-stack">
            ${signup ? `<label>Your name<input name="name" autocomplete="name" placeholder="How should we call you?" required maxlength="40" /></label>
              <div class="field-label">Choose your pigeon</div><div class="avatar-picker">${avatars.map((avatar) => `<button type="button" class="avatar-choice ${state.avatar === avatar ? "selected" : ""}" data-action="avatar" data-avatar="${avatar}" aria-label="Choose ${avatar}" aria-pressed="${state.avatar === avatar}">${avatar}</button>`).join("")}</div>` : ""}
            <label>Email address<input name="email" type="email" autocomplete="email" placeholder="you@example.com" required /></label>
            <label>Password<input name="password" type="password" autocomplete="${signup ? "new-password" : "current-password"}" placeholder="At least 6 characters" minlength="6" required /></label>
            <button class="button primary full" type="submit" ${state.busy ? "disabled" : ""}>${state.busy ? "Please wait…" : signup ? "Create account" : "Sign in"} <span>↗</span></button>
          </form>
          <div class="auth-divider"><span>or</span></div>
          <button type="button" class="button google-button full" data-action="google-signin" ${state.busy ? "disabled" : ""}>${googleIcon}<span>Continue with Google</span></button>
          <p class="auth-note">Your progress is securely synced with your Firebase account.</p>
        </div>
      </section>
    </main>`;
}

function renderNestSetup() {
  const name = escapeHtml(state.profile.name || "friend");
  return `
    <main class="setup-layout">
      <header class="setup-header"><a class="brand" href="/"><span class="brand-mark">P</span><span>PROPER<br />PRODUCTIVE PIGEONS</span></a><button class="button ghost" data-action="signout">Sign out</button></header>
      <section class="setup-content">
        <p class="eyebrow"><span class="eyebrow-dot"></span> YOUR SHARED SPACE</p>
        <h1>Welcome, ${name}.</h1><p class="muted setup-lead">Create a nest for your goals, or join your partner’s with an invite code.</p>
        ${state.error ? `<div class="alert error" role="alert">${escapeHtml(state.error)}</div>` : ""}
        <div class="setup-cards">
          <form id="create-nest-form" class="setup-card">
            <div class="setup-icon gold-icon">✦</div><h2>Create a nest</h2><p>Start your shared space and invite one person to join you.</p>
            <label>Nest name<input name="nestName" maxlength="40" placeholder="The Sunday Club" required /></label>
            <button class="button primary full" type="submit" ${state.busy ? "disabled" : ""}>Create nest <span>↗</span></button>
          </form>
          <form id="join-nest-form" class="setup-card">
            <div class="setup-icon purple-icon">⌁</div><h2>Join a nest</h2><p>Enter the six-character invite code shared with you.</p>
            <label>Invite code<input name="inviteCode" class="code-input" maxlength="6" autocomplete="off" placeholder="ABC123" required /></label>
            <button class="button secondary full" type="submit" ${state.busy ? "disabled" : ""}>Join nest <span>↗</span></button>
          </form>
        </div>
        <p class="setup-footnote">Nests are private and can have up to two members.</p>
      </section>
    </main>`;
}

function renderApp() {
  const name = escapeHtml(state.profile.name || "Pigeon");
  const page = state.screen === "activity" ? renderActivity() : state.screen === "shop" ? renderShop() : renderHome();
  const pageTitle = state.screen === "activity" ? "Activity" : state.screen === "shop" ? "Shop" : "Today";
  return `
    <div class="app-shell">
      <aside class="sidebar">
        <a class="brand" href="/" aria-label="Proper Productive Pigeons home"><span class="brand-mark">P</span><span>PROPER<br />PRODUCTIVE PIGEONS</span></a>
        <div class="sidebar-label">WORKSPACE</div>
        <nav class="side-nav" aria-label="Main navigation">
          <button data-action="navigate" data-screen="home" class="${state.screen === "home" ? "active" : ""}"><span class="nav-symbol">⌂</span> Today</button>
          <button data-action="navigate" data-screen="activity" class="${state.screen === "activity" ? "active" : ""}"><span class="nav-symbol">▦</span> Activity</button>
          <button data-action="navigate" data-screen="shop" class="${state.screen === "shop" ? "active" : ""}"><span class="nav-symbol">♧</span> Shop</button>
        </nav>
        <div class="sidebar-spacer"></div>
        <div class="nest-mini"><span class="nest-mini-icon">✦</span><div><b>${escapeHtml(state.nest.name)}</b><small>${state.nest.pigeons?.length || 1} / 2 members</small></div></div>
        <div class="sidebar-profile"><div class="user-avatar">${escapeHtml(avatarEmoji(state.profile.avatar))}</div><div class="user-meta"><b>${name}</b><small>${escapeHtml(consistencyLabel(state.profile.total_tasks_completed || 0))}</small></div><button class="signout-control" data-action="signout">${signOutIcon}<span>Sign out</span></button></div>
      </aside>
      <div class="app-main">
        <header class="topbar">
          <div class="topbar-row"><div class="breadcrumb"><span>Workspace</span><b>/</b><strong>${pageTitle}</strong></div>
          <div class="topbar-actions"><span class="date-pill"><span class="live-dot"></span>${new Intl.DateTimeFormat(undefined, { weekday: "short", month: "short", day: "numeric" }).format(new Date())}</span><button class="theme-button" data-action="theme" aria-label="Toggle color theme">${state.theme === "dark" ? "☼" : "☾"}</button><div class="user-avatar top-avatar">${escapeHtml(avatarEmoji(state.profile.avatar))}</div><button class="signout-mobile" data-action="signout" aria-label="Sign out" title="Sign out">${signOutIcon}</button></div></div>
          <div class="wallet-bar" aria-label="Your balances">
            <span><i aria-hidden="true">◉</i> ${Number(state.profile.coin_balance || 0)} <small>Coins</small></span>
            <span><i aria-hidden="true">⌂</i> ${Number(state.nest.coin_balance || 0)} <small>Nest coins</small></span>
            <span><i aria-hidden="true">🛡</i> ${Number(state.profile.streak_shields || 0)} <small>Shields</small></span>
          </div>
        </header>
        <main class="page-content">
          ${state.error ? `<div class="alert error" role="alert">${escapeHtml(state.error)}<button data-action="dismiss-error" aria-label="Dismiss">×</button></div>` : ""}
          ${state.success ? `<div class="alert success" role="status">${escapeHtml(state.success)}</div>` : ""}
          ${page}
          ${renderModal()}
        </main>
      </div>
    </div>`;
}

function consistencyLabel(total) {
  if (total >= 100) return "Unstoppable";
  if (total >= 50) return "Exceptional";
  if (total >= 25) return "Remarkable";
  if (total >= 10) return "Impressive";
  return "Growing";
}

function isScheduled(task, date) {
  const created = asDate(task.created_at);
  if (localDateKey(date) < localDateKey(created)) return false;
  return task.frequency !== "weekly" || date.getDay() === created.getDay();
}

function participantIds(task) {
  if (task.task_type === "personal") return [task.created_by];
  return state.nest.pigeons || [state.user.uid];
}

function completionFor(task, date, pigeonId) {
  return Boolean(state.completions[task.id]?.[`${pigeonId}_${localDateKey(date)}`]?.is_complete);
}

function ownCompletion(task, date = new Date()) {
  return completionFor(task, date, state.user.uid);
}

function progressFor(task, date = new Date()) {
  const people = participantIds(task);
  const done = people.filter((id) => completionFor(task, date, id)).length;
  return { done, total: people.length, ratio: people.length ? done / people.length : 0 };
}

function taskStreak(task) {
  const dates = Object.values(state.completions[task.id] || {})
    .filter((item) => item.pigeon_id === state.user.uid && item.is_complete)
    .map((item) => item.date);
  return streak(task, dates, state.profile.shielded_dates || []);
}

function taskCard(task, next) {
  const done = ownCompletion(task);
  const shared = task.task_type === "shared";
  const progress = progressFor(task);
  const loaded = Boolean(state.completions[task.id]) && !state.completionErrors[task.id];
  const count = Object.values(state.completions[task.id] || {}).filter((item) => item.pigeon_id === state.user.uid && item.is_complete).length;
  const status = loaded ? taskStreak(task) : null;
  const checkpoints = (task.checkpoints || []).slice().sort((a, b) => a.order - b.order);
  const checkpoint = checkpoints.find((item) => count < item.day_threshold);
  const claimable = state.claims && checkpoints.find((item) => count >= item.day_threshold && !state.claims.some((claim) => claim.task_id === task.id && claim.deserving?.id === item.deserving?.id));
  const checkpointTitle = checkpoint?.deserving?.title || "All milestones reached";
  const target = checkpoint?.day_threshold || count;
  const percentage = target ? Math.min(100, Math.round((count / target) * 100)) : 100;
  return `
    <article class="task-card pathway-node ${done ? "is-done" : ""} ${next ? "next-node" : ""}">
      <div class="task-icon ${shared ? "shared-icon" : ""}">${shared ? "↗" : "✦"}</div>
      <div class="task-main">
        <div class="task-title-row"><h3>${escapeHtml(task.name)}</h3><span class="tag ${shared ? "shared-tag" : ""}">${shared ? "SHARED" : "PERSONAL"}</span></div>
        <p class="task-description">${escapeHtml(task.description || "One small step at a time.")}</p>
        <div class="task-foot"><span class="streak">${status ? `🔥 ${status.days} scheduled-day streak${status.isAtRisk ? " · at risk" : ""}` : "Loading check-in history…"}</span><span class="task-schedule">${task.frequency === "weekly" ? `Weekly · ${new Intl.DateTimeFormat(undefined, { weekday: "long" }).format(asDate(task.created_at))}` : "Daily"}</span></div>
        ${loaded ? `<div class="milestone"><div class="milestone-label"><span>Next reward · ${escapeHtml(checkpointTitle)}</span><span>${Math.min(count, target)} / ${target} check-ins</span></div><div class="progress-track"><span style="width:${percentage}%"></span></div><div class="milestone-badges">${checkpoints.map((item) => `<span title="${escapeHtml(item.deserving?.title || "Checkpoint")}">${count >= item.day_threshold ? "✦" : "◇"} ${item.day_threshold}</span>`).join("")}</div></div>` : ""}
        ${status?.isAtRisk ? `<button class="text-button" data-action="shield" data-task="${escapeHtml(task.id)}" ${state.busy || !state.profile.streak_shields ? "disabled" : ""}>Use shield (${Number(state.profile.streak_shields || 0)})</button>` : ""}
        ${loaded && claimable ? `<button class="text-button" data-action="claim" data-task="${escapeHtml(task.id)}" data-checkpoint="${escapeHtml(claimable.id)}" ${state.busy ? "disabled" : ""}>Claim ${escapeHtml(claimable.deserving.title)}</button>` : ""}
        ${shared ? `<div class="partner-progress"><span>${progress.done ? "♥" : "♡"} ${progress.done}/${progress.total} checked in today</span><div class="partner-dots">${participantIds(task).map((id) => `<i class="${completionFor(task, new Date(), id) ? "filled" : ""}"></i>`).join("")}</div></div>` : ""}
      </div>
      <button class="check-button ${done ? "checked" : ""}" data-action="toggle-task" data-task="${escapeHtml(task.id)}" aria-label="${done ? "Undo" : "Check in"} ${escapeHtml(task.name)}" ${state.busy || !loaded ? "disabled" : ""}>${done ? "✓" : "+"}</button>
    </article>`;
}

function renderHome() {
  const tasks = state.tasks.filter((task) => task.task_type !== "personal" || task.created_by === state.user.uid);
  const scheduled = tasks.filter((task) => isScheduled(task, new Date()));
  const doneCount = scheduled.filter((task) => ownCompletion(task)).length;
  const progress = scheduled.length ? Math.round((doneCount / scheduled.length) * 100) : 0;
  const code = state.nest.invite_code || "------";
  const members = state.nest.pigeons || [];
  const nextId = scheduled.find((task) => state.completions[task.id] && !ownCompletion(task))?.id;
  const atRisk = scheduled.some((task) => state.completions[task.id] && taskStreak(task).isAtRisk);
  const together = scheduled.some((task) => task.task_type === "shared" && progressFor(task).total === 2 && progressFor(task).done === 2);
  const cosmetics = state.profile.unlocked_cosmetics || [];
  const personalActivity = rewardActivity(false);
  const nestActivity = rewardActivity(true);
  const banner = (state.nest.unlocked_cosmetics || []).includes("nest_banner") && nestActivity !== "paused";
  const personalResting = personalActivity === "paused" && cosmetics.some((id) => ["pigeon_aura", "pigeon_crown"].includes(id));
  const unlocked = new Set((state.profile.achievements || []).map((item) => item.type));
  return `
    <section class="welcome-row"><div><p class="eyebrow"><span class="eyebrow-dot"></span> YOUR DAILY QUEST</p><h1>Good things grow<br />with <span>consistency.</span></h1><p class="muted">Every check-in is a promise you keep to yourself.</p></div><div class="level-card"><div class="level-orb">✦</div><div><small>YOUR LEVEL</small><b>${escapeHtml(consistencyLabel(state.profile.total_tasks_completed || 0))}</b><span>${Number(state.profile.total_tasks_completed || 0)} total check-ins</span></div></div></section>
    <section class="nest-cover-card ${banner ? "nest-banner" : ""}" aria-label="Shared nest cover">
      <div class="nest-cover-photo">${state.coverSource ? `<img src="${escapeHtml(state.coverSource)}" style="${coverImageStyle(coverLayout(state.coverData))}" alt="Shared nest cover photo" />` : `<span>${state.coverLoading ? "Loading cover…" : "Your shared space"}</span>`}${banner ? `<span class="cover-star" role="img" aria-label="Nest Banner active">✦</span>` : ""}</div>
      <div class="nest-cover-details"><div><h2>${escapeHtml(state.nest.name)}</h2><p id="cover-hint">Only nest members can see this photo. Drag and zoom to frame it before saving; either member can change it.</p></div>
      <details class="cover-menu"><summary class="icon-button" data-action="cover-options" aria-label="Cover photo options" title="Cover photo options" aria-disabled="${state.coverBusy || state.coverLoading}"><svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="12" cy="5" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="12" cy="19" r="2"/></svg></summary>
      <div class="cover-menu-panel" role="group" aria-label="Cover photo actions"><button data-action="choose-cover" ${state.coverBusy || state.coverLoading ? "disabled" : ""}>${state.coverSource ? "Change cover photo" : "Add cover photo"}</button>${state.coverSource ? `<button data-action="edit-cover" ${state.coverBusy || state.coverLoading ? "disabled" : ""}>Adjust cover</button>` : ""}${state.coverSource || state.coverError ? `<button class="danger" data-action="remove-cover" ${state.coverBusy || state.coverLoading ? "disabled" : ""}>Remove cover photo</button>` : ""}</div></details></div>
      <input id="nest-cover-input" type="file" accept="image/*" aria-label="Choose nest cover photo" aria-describedby="cover-hint" hidden />
      ${state.coverError ? `<div class="alert error" role="alert">${escapeHtml(state.coverError)}</div><button class="text-button" data-action="retry-cover">Retry loading cover</button>` : ""}
    </section>
    <section class="summary-grid">
      <article class="summary-card progress-summary"><div class="summary-top"><span class="summary-icon">◉</span><span class="summary-caption">TODAY'S PROGRESS</span><span class="summary-date">${new Intl.DateTimeFormat(undefined, { month: "short", day: "numeric" }).format(new Date())}</span></div><div class="summary-value">${doneCount}<span> / ${scheduled.length}</span></div><p>${scheduled.length ? `${progress}% of today complete` : "Add a goal to get started"}</p><div class="summary-progress"><span style="width:${progress}%"></span></div></article>
      <article class="summary-card partner-summary ${banner ? "nest-banner" : ""}"><div class="summary-top"><span class="summary-icon">♡</span><span class="summary-caption">YOUR NEST</span><span class="nest-status">${members.length === 2 ? "TOGETHER" : "WAITING"}</span></div><div class="nest-name">${banner ? "✦ " : ""}${escapeHtml(state.nest.name)}</div><p>${members.length === 2 ? "Your partner is in your corner." : "Invite your person to join you."}</p><div class="invite-row"><span>INVITE CODE <b>${escapeHtml(code)}</b></span><button data-action="copy-code" title="Copy invite code">⧉</button></div></article>
    </section>
    <section class="section-heading"><div><p class="eyebrow">MAKE TODAY COUNT</p><h2>Today's goals <span class="count-badge">${scheduled.length}</span></h2></div><button class="button primary" data-action="new-task"><span>＋</span> New goal</button></section>
    <section class="motivation-bar"><div class="companion ${atRisk ? "at-risk" : together ? "together" : ""} ${cosmetics.includes("pigeon_aura") && personalActivity !== "paused" ? "aura" : ""}" aria-label="${atRisk ? "Pigeon resting, streak at risk" : together ? "Pigeons celebrating together" : "Happy pigeon companion"}">${cosmetics.includes("pigeon_crown") && personalActivity !== "paused" ? "👑" : ""}${escapeHtml(avatarEmoji(state.profile.avatar))}${together ? "✨" : ""}</div><div><b>${atRisk ? "A streak needs a little care" : together ? "A shared victory!" : "Your companion is cheering you on"}</b><p>${personalResting ? "Your cosmetics are resting. One check-in wakes them up." : "A little progress, every day."}${nestActivity === "paused" && (state.nest.unlocked_cosmetics || []).includes("nest_banner") ? " Your banner is resting; either partner can restore it with a shared check-in." : ""}</p><button class="text-button" data-action="reminders">${state.remindersEnabled ? "Turn off browser reminders" : "Enable browser reminders"}</button></div><button class="button secondary" data-action="shop">Reward shop</button></section>
    ${state.pendingChest ? `<div class="alert error">Your checkpoint chest could not be awarded. <button class="text-button retry-chest" data-action="retry-chest">Retry chest</button></div>` : ""}
    <section class="task-list pathway">${scheduled.length ? scheduled.map((task) => taskCard(task, task.id === nextId)).join("") : `<div class="empty-state"><span>✦</span><h3>Your first goal starts here</h3><p>Choose one small habit you want to make part of your day.</p><button class="button primary" data-action="new-task">Create your first goal ↗</button></div>`}</section>
    <section class="achievement-shelf"><p class="eyebrow">YOUR MILESTONES</p><h2>Achievements</h2><div>${[["first_check_in", "First Flight"], ["first_shared_completion", "In Sync"], ["seven_day_streak", "Seven-Day Momentum"], ["first_checkpoint", "First Milestone"]].map(([type, title]) => `<span class="${unlocked.has(type) ? "unlocked" : ""}">${unlocked.has(type) ? "✦" : "◇"} ${title}</span>`).join("")}</div></section>
    <section class="daily-quote"><span>“</span><p>Discipline is choosing what you want most over what you want now.</p><small>YOUR DAILY REMINDER</small></section>`;
}

const shopItems = [
  { id: "pigeon_aura", title: "Pigeon Aura", detail: "A glowing companion sigil", icon: "✨", price: 60, nest: false },
  { id: "pigeon_crown", title: "Pigeon Crown", detail: "A crown for your companion", icon: "👑", price: 100, nest: false },
  { id: "streak_shield", title: "Streak Shield", detail: "Protect one scheduled day", icon: "🛡", price: 40, nest: false },
  { id: "nest_banner", title: "Nest Banner", detail: "Gold nest and cover outlines with a star", icon: "🚩", price: 80, nest: true },
];

function rewardActivity(shared) {
  if (!state.tasksLoaded) return "unknown";
  const histories = Object.fromEntries(Object.entries(state.completions)
    .filter(([id]) => !state.completionErrors[id] && !state.unverifiedHistories[id])
    .map(([id, items]) => [id, Object.values(items)]));
  return cosmeticActivity(state.tasks, histories, {
    pigeonId: state.user.uid,
    memberIds: state.nest.pigeons || [],
    shieldedDates: state.profile.shielded_dates || [],
    shared,
  });
}

function renderShop() {
  const help = `<section class="shop-help" id="shop-icon-guide" ${state.shopHelp ? "" : "hidden"}><h2>Icon guide</h2><ul><li><span aria-hidden="true">◉</span> Personal coins: spend on pigeon items and shields.</li><li><span aria-hidden="true">⌂</span> Nest coins: spend on shared nest items.</li>${shopItems.map((item) => `<li><span aria-hidden="true">${item.icon}</span> ${item.title}: ${item.detail}.</li>`).join("")}</ul></section>`;
  return `<section class="shop-heading"><div><p class="eyebrow">YOUR REWARDS</p><h1>Reward shop</h1><p class="muted">Spend your coins on a little something for your journey.</p></div><button class="icon-button shop-help-button" data-action="shop-help" aria-label="Explain shop icons" aria-expanded="${state.shopHelp}" aria-controls="shop-icon-guide">?</button></section>
    <p class="reward-policy">Purchased cosmetics stay yours. Aura and crown rest after 3 scheduled days with no check-ins; one check-in restores them. The banner rests after 3 shared-task days with no check-ins from either partner; one shared check-in restores it. Unscheduled and shield-protected days are skipped. Today is never counted as missed. Coins, achievements, shields, and cover photos are never removed.</p>
    ${help}
    <section class="shop-list" aria-label="Shop items">${shopItems.map((item) => {
    const cosmetics = (item.nest ? state.nest.unlocked_cosmetics : state.profile.unlocked_cosmetics) || [];
    const owned = item.id !== "streak_shield" && cosmetics.includes(item.id);
    const activity = rewardActivity(item.nest);
    const status = owned ? activity === "paused" ? "Owned · Resting" : activity === "unknown" ? "Owned · Checking activity" : "Owned · Active" : "";
    return `<article class="shop-item"><span class="shop-item-icon" aria-hidden="true">${item.icon}</span><div class="shop-item-details"><h2>${item.title}</h2><p>${item.detail}</p><small>${item.nest ? "Nest coins" : "Personal coins"}</small>${status ? `<small class="reward-status">${status}</small>` : ""}</div><button class="button secondary" data-action="purchase" data-item="${item.id}" aria-label="${owned ? `${item.title}, ${status}` : `Buy ${item.title} for ${item.price} ${item.nest ? "nest" : "personal"} coins`}" ${state.busy || owned ? "disabled" : ""}>${owned ? "Owned" : `${item.price} coins`}</button></article>`;
  }).join("")}</section>`;
}

function renderModal() {
  if (!state.modal) return "";
  if (state.modal === "cover-editor" && state.coverDraft) {
    const draft = state.coverDraft;
    return `<div class="modal-backdrop cover-editor-backdrop"><section class="modal-card cover-editor" role="dialog" aria-modal="true" aria-labelledby="cover-editor-title">
      <h2 id="cover-editor-title">Frame your nest cover</h2><p class="muted" id="cover-editor-help">Drag anywhere on the photo, including the dimmed area, or use the arrow keys. Zoom to frame it. Only the bright rectangle appears on your cover.</p>
      <div id="cover-editor-viewport" class="cover-editor-stage" tabindex="0" role="group" aria-label="Cover photo position" aria-describedby="cover-editor-help"><img draggable="false" alt="Cover crop preview" src="${escapeHtml(draft.source)}" /><div class="cover-crop-frame" aria-hidden="true"></div></div>
      <label class="cover-zoom-label" for="cover-zoom">Zoom <output id="cover-zoom-value" for="cover-zoom">${draft.layout.zoom.toFixed(2)}×</output></label>
      <input id="cover-zoom" type="range" min="1" max="4" step="0.05" value="${draft.layout.zoom}" ${state.coverBusy ? "disabled" : ""} />
      ${state.modalError ? `<div class="alert error" role="alert">${escapeHtml(state.modalError)}</div>` : ""}
      <div class="cover-editor-actions"><button class="button ghost" data-action="reset-cover-layout" ${state.coverBusy ? "disabled" : ""}>Reset layout</button><button class="button ghost" data-action="close-modal" ${state.coverBusy ? "disabled" : ""}>Cancel</button><button class="button primary" data-action="save-cover-layout" ${state.coverBusy ? "disabled" : ""}>${state.coverBusy ? "Saving…" : "Save cover"}</button></div>
    </section></div>`;
  }
  if (state.modal === "celebration") {
    const moment = state.celebration;
    return `<div class="celebration-screen" role="dialog" aria-modal="true" aria-labelledby="celebration-title"><div class="celebration-confetti" aria-hidden="true">✦ · ✧ · ✦ · ✧ · ✦</div><button class="celebration-skip" data-action="close-modal">Skip</button><div class="celebration-sigil">✦</div><p class="eyebrow">SYSTEM // MILESTONE</p><h2 id="celebration-title">${escapeHtml(moment.title)}</h2><p>${escapeHtml(moment.message)}</p>${moment.reward && moment.opened ? `<p class="chest-reward">CHEST OPENED · ${escapeHtml(moment.reward)}</p>` : ""}<button class="button primary" data-action="${moment.reward && !moment.opened ? "open-chest" : "close-modal"}">${moment.reward && !moment.opened ? "Open chest" : "Continue"}</button></div>`;
  }
  if (state.modal === "remove-cover") {
    return `<div class="modal-backdrop"><section class="modal-card" role="dialog" aria-modal="true" aria-labelledby="remove-cover-title"><h2 id="remove-cover-title">Remove shared cover?</h2><p class="muted">This removes the photo for both nest members.</p><button class="button ghost" data-action="close-modal">Cancel</button> <button class="button primary" data-action="confirm-remove-cover">Remove for both members</button></section></div>`;
  }
  if (state.modal === "goal") {
    const draft = state.goalDraft;
    return `<div class="modal-backdrop"><section class="modal-card" role="dialog" aria-modal="true" aria-labelledby="goal-title"><button class="modal-close" data-action="close-modal" aria-label="Close">×</button><p class="eyebrow">BUILD YOUR ROUTINE</p><h2 id="goal-title">Create a new goal</h2><p class="muted">Small, repeatable steps lead to the best rewards.</p>
      ${state.modalError ? `<div class="alert error" role="alert">${escapeHtml(state.modalError)}</div>` : ""}
      <form id="goal-form" class="form-stack">
        <label>Goal name<input name="name" maxlength="60" placeholder="Read for 20 minutes" value="${escapeHtml(draft.name || "")}" required /></label>
        <label>Description <span class="optional">OPTIONAL</span><textarea name="description" maxlength="180" rows="2" placeholder="A little context for your future self">${escapeHtml(draft.description || "")}</textarea></label>
        <div class="form-row"><label>Goal type<select name="taskType"><option value="personal" ${draft.taskType !== "shared" ? "selected" : ""}>Personal</option><option value="shared" ${draft.taskType === "shared" ? "selected" : ""}>Shared with my nest</option></select></label><label>Schedule<select name="frequency"><option value="daily" ${draft.frequency !== "weekly" ? "selected" : ""}>Every day</option><option value="weekly" ${draft.frequency === "weekly" ? "selected" : ""}>Once a week</option></select></label></div>
        <div class="form-row"><label>First reward at<input name="threshold" type="number" min="1" max="365" value="${escapeHtml(draft.threshold || "4")}" required /></label><label>Reward title<input name="reward" maxlength="60" placeholder="A guilt-free movie night" value="${escapeHtml(draft.reward || "")}" required /></label></div>
        <button class="button primary full" type="submit" ${state.busy ? "disabled" : ""}>${state.busy ? "Creating…" : "Create goal"} <span>↗</span></button>
      </form></section></div>`;
  }
  return "";
}

function renderActivity() {
  const date = new Date(state.calendarDate.getFullYear(), state.calendarDate.getMonth(), 1);
  const monthLabel = new Intl.DateTimeFormat(undefined, { month: "long", year: "numeric" }).format(date);
  const firstDay = date.getDay();
  const daysInMonth = new Date(date.getFullYear(), date.getMonth() + 1, 0).getDate();
  const todayKey = localDateKey(new Date());
  const filteredTasks = state.tasks.filter((task) => (task.task_type !== "personal" || task.created_by === state.user.uid) && (state.filter === "both" || task.task_type === state.filter));
  if (filteredTasks.some((task) => !state.completions[task.id] || state.completionErrors[task.id])) {
    return `<section class="activity-heading"><h1>Activity</h1><p class="muted">Check-in history is unavailable. Progress will appear when it has loaded.</p></section>`;
  }
  const monthDates = Array.from({ length: daysInMonth }, (_, index) => new Date(date.getFullYear(), date.getMonth(), index + 1));
  let doneTotal = 0;
  let scheduledTotal = 0;
  let perfectDays = 0;
  const cells = Array.from({ length: firstDay }, () => `<span class="calendar-blank"></span>`);
  for (const day of monthDates) {
    const key = localDateKey(day);
    const due = filteredTasks.filter((task) => isScheduled(task, day));
    const done = day > new Date() ? 0 : due.reduce((sum, task) => sum + progressFor(task, day).ratio, 0);
    if (day <= new Date()) {
      scheduledTotal += due.length;
      doneTotal += done;
      if (due.length && done === due.length) perfectDays += 1;
    }
    const value = due.length ? done / due.length : 0;
    const level = value === 0 ? "none" : value < 0.5 ? "low" : value < 1 ? "mid" : "full";
    cells.push(`<button class="calendar-day ${key === todayKey ? "today" : ""} ${key === state.selectedDate ? "selected" : ""} ${day > new Date() ? "future" : ""}" data-action="select-date" data-date="${key}" title="${due.length ? `${Math.round(value * 100)}% complete` : "No goals scheduled"}"><span>${day.getDate()}</span>${due.length ? `<i class="day-dot ${level}"></i>` : ""}</button>`);
  }
  const pct = scheduledTotal ? Math.round((doneTotal / scheduledTotal) * 100) : 0;
  const selected = fromDateKey(state.selectedDate);
  const selectedTasks = state.tasks.filter((task) =>
    (task.task_type !== "personal" || task.created_by === state.user.uid) &&
    (state.filter === "both" || task.task_type === state.filter) && isScheduled(task, selected));
  const isFuture = selected > new Date();
  const claimsForDay = (state.claims || []).filter((claim) => claim.date_claimed === state.selectedDate && (state.filter === "both" || claim.task_type === state.filter));
  const dayRows = selectedTasks.length ? selectedTasks.map((task) => {
    const progress = progressFor(task, selected);
    const mine = ownCompletion(task, selected);
    return `<div class="day-task-row"><div><b>${escapeHtml(task.name)}</b><small>${task.task_type === "shared" ? `Shared · ${progress.done}/${progress.total} check-ins` : "Personal goal"}</small></div><span class="day-task-state ${progress.ratio === 1 ? "done" : progress.ratio ? "partial" : ""}">${isFuture ? "UPCOMING" : progress.ratio === 1 ? "COMPLETE" : progress.ratio ? "IN PROGRESS" : "MISSED"}</span>${selectedDateIsToday(selected) ? `<button class="small-check ${mine ? "checked" : ""}" data-action="toggle-task" data-task="${escapeHtml(task.id)}" aria-label="Toggle ${escapeHtml(task.name)}">${mine ? "✓" : "+"}</button>` : ""}</div>`;
  }).join("") : `<div class="empty-state compact"><span>◌</span><p>No goals scheduled for this day.</p></div>`;
  return `
    <section class="activity-heading"><div><p class="eyebrow"><span class="eyebrow-dot"></span> YOUR CONSISTENCY, IN VIEW</p><h1>Activity</h1><p class="muted">Look back at every small step that brought you here.</p></div><div class="activity-filter" role="group" aria-label="Filter goals">${[["personal", "Personal"], ["shared", "Shared"], ["both", "All goals"]].map(([value, label]) => `<button data-action="filter" data-filter="${value}" class="${state.filter === value ? "active" : ""}">${label}</button>`).join("")}</div></section>
    <section class="activity-layout"><div class="calendar-panel"><div class="calendar-head"><button class="calendar-arrow" data-action="month-shift" data-direction="-1" aria-label="Previous month">‹</button><div><h2>${monthLabel}</h2><button class="text-button" data-action="current-month">Today</button></div><button class="calendar-arrow" data-action="month-shift" data-direction="1" aria-label="Next month">›</button></div>
      <div class="calendar-grid">${["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"].map((day) => `<span class="calendar-weekday">${day}</span>`).join("")}${cells.join("")}</div>
      <div class="calendar-legend"><span><i class="legend-dot low"></i>Started</span><span><i class="legend-dot mid"></i>In progress</span><span><i class="legend-dot full"></i>Complete</span></div>
    </div><aside class="activity-aside"><article class="activity-stat"><p class="eyebrow">THIS MONTH</p><div class="activity-percent">${pct}<span>%</span></div><p>${Math.round(doneTotal * 10) / 10} of ${scheduledTotal} scheduled check-ins</p><div class="summary-progress"><span style="width:${pct}%"></span></div><div class="perfect-days"><span>✦</span><b>${perfectDays}</b><small>perfect day${perfectDays === 1 ? "" : "s"}</small></div></article>
      <article class="day-detail"><p class="eyebrow">${selectedDateIsToday(selected) ? "TODAY" : isFuture ? "UPCOMING" : "DAY DETAILS"}</p><h3>${new Intl.DateTimeFormat(undefined, { weekday: "long", month: "short", day: "numeric" }).format(selected)}</h3><div class="day-task-list">${dayRows}</div>${state.claims === null ? `<p class="muted">Reward history unavailable.</p>` : claimsForDay.length ? `<p class="eyebrow">CLAIMED REWARDS</p>${claimsForDay.map((claim) => `<p class="muted">✦ ${escapeHtml(claim.deserving?.title || "Reward")}</p>`).join("")}` : ""}</article></aside></section>`;
}

function selectedDateIsToday(date) {
  return localDateKey(date) === localDateKey(new Date());
}

async function handleAuthSubmit(form) {
  const data = new FormData(form);
  const email = String(data.get("email") || "").trim();
  const password = String(data.get("password") || "");
  state.busy = true;
  state.error = "";
  render();
  try {
    if (state.authMode === "signup") {
      const name = String(data.get("name") || "").trim();
      if (!name) throw new Error("Please enter your name.");
      const credential = await createUserWithEmailAndPassword(auth, email, password);
      await updateProfile(credential.user, { displayName: name });
      await setDoc(doc(db, "pigeons", credential.user.uid), {
        id: credential.user.uid,
        email,
        name,
        avatar: state.avatar,
        total_tasks_completed: 0,
        nest_id: null,
        created_at: new Date(),
        last_active_at: new Date(),
      });
    } else {
      await signInWithEmailAndPassword(auth, email, password);
    }
  } catch (error) {
    state.busy = false;
    state.error = friendlyError(error);
    render();
  }
}

async function handleGoogleSignIn() {
  state.busy = true;
  state.error = "";
  render();
  try {
    const credential = await signInWithPopup(auth, new GoogleAuthProvider());
    const user = credential.user;
    const profileRef = doc(db, "pigeons", user.uid);
    if (!(await getDoc(profileRef)).exists()) {
      await setDoc(profileRef, {
        id: user.uid,
        email: user.email || "",
        name: (user.displayName || (user.email || "").split("@")[0] || "Pigeon").slice(0, 40),
        avatar: state.avatar,
        total_tasks_completed: 0,
        nest_id: null,
        created_at: new Date(),
        last_active_at: new Date(),
      });
    }
  } catch (error) {
    state.busy = false;
    if (error?.code === "auth/popup-closed-by-user" || error?.code === "auth/cancelled-popup-request") {
      state.error = "";
    } else {
      state.error = friendlyError(error);
    }
    render();
  }
}

function friendlyError(error) {
  const code = error?.code || "";
  const messages = {
    "auth/email-already-in-use": "An account already exists with this email. Sign in instead.",
    "auth/invalid-credential": "That email and password combination wasn't recognized.",
    "auth/invalid-email": "Enter a valid email address.",
    "auth/weak-password": "Choose a password with at least 6 characters.",
    "auth/popup-blocked": "Your browser blocked the Google sign-in window. Allow pop-ups for this site and try again.",
    "auth/unauthorized-domain": "This website's domain isn't authorized. In Firebase Console → Authentication → Settings → Authorized domains, add it.",
    "auth/operation-not-allowed": "Google sign-in isn't enabled. In Firebase Console → Authentication → Sign-in method, enable Google.",
    "auth/account-exists-with-different-credential": "An account already exists with this email using a different sign-in method.",
    "auth/too-many-requests": "Too many attempts. Wait a little and try again.",
    "permission-denied": "Firebase rejected this request. In Firebase Console → Firestore Database → Rules, publish the current repository firestore.rules file, then reload the website.",
    "unavailable": "Firebase is temporarily unavailable. Check your connection and try again.",
  };
  return messages[code] || error?.message || "Something went wrong. Please try again.";
}

function subscribeProfile(user) {
  clearListeners();
  try {
    const stored = localStorage.getItem(`ppp-pending-chest-${user.uid}`);
    if (stored) {
      const pending = JSON.parse(stored);
      if (typeof pending.completionId !== "string" || typeof pending.nestId !== "string") throw new Error("Saved chest retry data is invalid.");
      state.pendingChest = pending;
    }
  } catch (error) {
    state.error = `Could not restore a pending chest. ${friendlyError(error)}`;
  }
  claimsUnsubscribe = onSnapshot(query(collection(db, "claimed_deservings"), where("pigeon_id", "==", user.uid)), (snapshot) => {
    state.claims = snapshot.docs.map((item) => item.data());
    render();
  }, (error) => {
    state.claims = null;
    showMessage(`Could not load reward history. ${friendlyError(error)}`);
  });
  profileUnsubscribe = onSnapshot(doc(db, "pigeons", user.uid), (snapshot) => {
    if (!snapshot.exists()) {
      state.profile = null;
      state.error = "Your account exists, but its profile could not be loaded. Sign out and contact your nest owner.";
      render();
      return;
    }
    state.profile = snapshot.data();
    if (!state.profile.nest_id) {
      clearCover();
      nestUnsubscribe?.();
      tasksUnsubscribe?.();
      nestUnsubscribe = tasksUnsubscribe = null;
      state.nest = null;
      state.tasks = [];
    } else if (!state.nest || state.nest.id !== state.profile.nest_id) {
      subscribeNest(state.profile.nest_id);
    }
    render();
  }, (error) => showMessage(friendlyError(error)));
}

function subscribeNest(nestId) {
  clearCover();
  nestUnsubscribe?.();
  tasksUnsubscribe?.();
  tasksUnsubscribe = null;
  completionListeners.forEach((unsubscribe) => unsubscribe());
  completionListeners = new Map();
  state.tasks = [];
  state.tasksLoaded = false;
  state.completions = {};
  state.completionErrors = {};
  state.unverifiedHistories = {};
  nestUnsubscribe = onSnapshot(doc(db, "nests", nestId), async (snapshot) => {
    if (!snapshot.exists()) {
      state.nest = null;
      state.error = "This nest no longer exists.";
      render();
      return;
    }
    state.nest = { id: snapshot.id, ...snapshot.data() };
    if (!coverUnsubscribe) subscribeCover(nestId);
    if (!tasksUnsubscribe) subscribeTasks(nestId);
    render();
  }, (error) => showMessage(friendlyError(error)));
}

function subscribeTasks(nestId) {
  const taskQuery = query(collection(db, "tasks"), where("nest_id", "==", nestId));
  tasksUnsubscribe = onSnapshot(taskQuery, (snapshot) => {
    const tasks = snapshot.docs.map((item) => ({ id: item.id, ...item.data() }));
    const currentIds = new Set(tasks.map((task) => task.id));
    completionListeners.forEach((unsubscribe, id) => {
      if (!currentIds.has(id)) {
        unsubscribe();
        completionListeners.delete(id);
        delete state.completions[id];
        delete state.completionErrors[id];
        delete state.unverifiedHistories[id];
      }
    });
    for (const task of tasks) {
      if (completionListeners.has(task.id)) continue;
      const completionsQuery = query(collection(db, "task_completions"), where("task_id", "==", task.id));
      completionListeners.set(task.id, onSnapshot(completionsQuery, { includeMetadataChanges: true }, (completionSnapshot) => {
        state.unverifiedHistories[task.id] = completionSnapshot.metadata?.fromCache === true;
        delete state.completionErrors[task.id];
        state.completions[task.id] = Object.fromEntries(completionSnapshot.docs.map((item) => {
          const completion = item.data();
          return [`${completion.pigeon_id}_${completion.date}`, completion];
        }));
        render();
      }, (error) => {
        delete state.completions[task.id];
        state.completionErrors[task.id] = true;
        showMessage(`Could not load check-ins for ${task.name}. ${friendlyError(error)}`);
      }));
    }
    state.tasks = tasks;
    state.tasksLoaded = true;
    render();
  }, (error) => {
    state.tasksLoaded = false;
    showMessage(`Could not load goals. ${friendlyError(error)}`);
  });
}

async function createNest(form) {
  const name = String(new FormData(form).get("nestName") || "").trim();
  if (!name) return;
  state.busy = true;
  state.error = "";
  render();
  const nestId = crypto.randomUUID();
  const inviteCode = Array.from(crypto.getRandomValues(new Uint8Array(6)), (byte) => "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"[byte % 36]).join("");
  const createdAt = new Date();
  try {
    await setDoc(doc(db, "nests", nestId), {
      id: nestId,
      name,
      theme: "dark_purple",
      created_by: state.user.uid,
      pigeons: [state.user.uid],
      invite_code: inviteCode,
      invite_expires_at: new Date(createdAt.getTime() + 7 * 24 * 60 * 60 * 1000),
      created_at: createdAt,
      updated_at: createdAt,
    });
    await updateDoc(doc(db, "pigeons", state.user.uid), { nest_id: nestId });
    state.busy = false;
  } catch (error) {
    state.busy = false;
    state.error = friendlyError(error);
    render();
  }
}

async function joinNest(form) {
  const code = String(new FormData(form).get("inviteCode") || "").trim().toUpperCase();
  if (!code) return;
  state.busy = true;
  state.error = "";
  render();
  try {
    const result = await getDocs(query(collection(db, "nests"), where("invite_code", "==", code), limit(1)));
    const snapshot = result.docs[0];
    if (!snapshot) throw new Error("No nest was found for that invite code.");
    const nestRef = doc(db, "nests", snapshot.id);
    const currentNest = snapshot.data();
    if (asDate(currentNest.invite_expires_at) <= new Date()) throw new Error("This invite code has expired. Ask for a new one.");
    if (currentNest.pigeons?.includes(state.user.uid)) {
      await updateDoc(doc(db, "pigeons", state.user.uid), { nest_id: snapshot.id });
      state.busy = false;
      return;
    }
    if ((currentNest.pigeons || []).length >= 2) throw new Error("This nest is already full.");
    await runTransaction(db, async (transaction) => {
      const latest = await transaction.get(nestRef);
      if (!latest.exists()) throw new Error("This nest no longer exists.");
      const pigeons = latest.data().pigeons || [];
      if (pigeons.length >= 2) throw new Error("This nest is already full.");
      transaction.update(nestRef, { pigeons: arrayUnion(state.user.uid), updated_at: serverTimestamp() });
    });
    await updateDoc(doc(db, "pigeons", state.user.uid), { nest_id: snapshot.id });
    state.busy = false;
  } catch (error) {
    state.busy = false;
    state.error = friendlyError(error);
    render();
  }
}

async function createTask(form) {
  const values = new FormData(form);
  state.goalDraft = Object.fromEntries(values.entries());
  const name = String(values.get("name") || "").trim();
  const reward = String(values.get("reward") || "").trim();
  const threshold = Number(values.get("threshold"));
  if (!name || !reward || !Number.isInteger(threshold) || threshold < 1) {
    state.modalError = "Add a goal name, a reward, and a positive check-in target.";
    render();
    return;
  }
  state.busy = true;
  state.modalError = "";
  render();
  const id = crypto.randomUUID();
  const now = new Date();
  const checkpointId = crypto.randomUUID();
  const deservingId = crypto.randomUUID();
  const checkpoint = {
    id: checkpointId,
    task_id: id,
    order: 1,
    day_threshold: threshold,
    deserving: {
      id: deservingId,
      task_id: id,
      checkpoint_order: 1,
      title: reward,
      description: "",
      created_by: state.user.uid,
      claimed_by: [],
      created_at: now,
    },
  };
  try {
    await setDoc(doc(db, "tasks", id), {
      id,
      nest_id: state.nest.id,
      name,
      description: String(values.get("description") || "").trim(),
      task_type: values.get("taskType") === "shared" ? "shared" : "personal",
      frequency: values.get("frequency") === "weekly" ? "weekly" : "daily",
      created_by: state.user.uid,
      created_at: now,
      updated_at: now,
      checkpoints: [checkpoint],
      consecutive_days_completed: 0,
    });
    state.busy = false;
    state.modal = null;
    state.modalError = "";
    state.goalDraft = {};
    state.error = "";
    showMessage("Your new goal is ready. Let's begin.", "success");
  } catch (error) {
    state.busy = false;
    state.modalError = friendlyError(error);
    render();
  }
}

async function toggleTask(taskId) {
  const task = state.tasks.find((item) => item.id === taskId);
  if (!task || !isScheduled(task, new Date()) || !state.completions[taskId]) return;
  if (state.pendingChest) {
    showMessage("Retry your pending checkpoint chest before another check-in.");
    return;
  }
  const complete = !ownCompletion(task);
  const historyReady = state.tasks.filter((item) => item.task_type === "shared" || item.created_by === state.user.uid)
    .every((item) => state.completions[item.id] && !state.completionErrors[item.id]);
  const previousCount = Object.values(state.completions[task.id]).filter((item) => item.pigeon_id === state.user.uid && item.is_complete).length;
  const checkpoint = complete
    ? (task.checkpoints || []).find((item) => previousCount < item.day_threshold && previousCount + 1 >= item.day_threshold)
    : null;
  const previousStreak = taskStreak(task).days;
  const previousToday = Object.values(state.completions).some((items) => Object.values(items).some((item) => item.pigeon_id === state.user.uid && item.date === localDateKey(new Date()) && item.is_complete));
  const priorCompletions = Object.values(state.completions).flatMap((items) => Object.values(items)).filter((item) => item.pigeon_id === state.user.uid && item.is_complete);
  const previousTaskDates = Object.values(state.completions[task.id]).filter((item) => item.pigeon_id === state.user.uid && item.is_complete).map((item) => item.date);
  state.busy = true;
  state.error = "";
  render();
  const now = new Date();
  const date = localDateKey(now);
  const completionId = `${task.id}_${state.user.uid}_${date}`;
  const completionRef = doc(db, "task_completions", completionId);
  const profileRef = doc(db, "pigeons", state.user.uid);
  const nestRef = doc(db, "nests", task.nest_id);
  const partner = task.task_type === "shared" ? (state.nest.pigeons || []).find((id) => id !== state.user.uid) : null;
  const partnerRef = partner ? doc(db, "task_completions", `${task.id}_${partner}_${date}`) : null;
  try {
    if (checkpoint) savePendingChest({ completionId, nestId: task.nest_id, checkpointId: checkpoint.id });
    const changed = await runTransaction(db, async (transaction) => {
      const previous = await transaction.get(completionRef);
      const wasComplete = previous.exists() && previous.data().is_complete === true;
      if (complete === wasComplete) return false;
      const partnerDoc = partnerRef ? await transaction.get(partnerRef) : null;
      const partnerComplete = partnerDoc?.exists() && partnerDoc.data().is_complete === true;
      const version = complete ? transactionVersion(now) : transactionVersion(previous.data()?.updated_at || previous.data()?.created_at);
      const ids = {
        personal: `checkin_${completionId}_${version}`,
        nest: `nest_checkin_${completionId}_${version}`,
        personalReversal: `reversal_checkin_${completionId}_${version}`,
        nestReversal: `reversal_nest_checkin_${completionId}_${version}`,
      };
      if (partnerComplete) {
        const pairVersion = [version, transactionVersion(partnerDoc.data().updated_at)].sort().join("_");
        ids.together = `together_${task.id}_${date}_${pairVersion}`;
        ids.togetherReversal = `reversal_together_${task.id}_${date}_${pairVersion}`;
      }
      const refs = Object.fromEntries(Object.entries(ids).map(([key, id]) => [key, doc(db, "coin_transactions", id)]));
      const snapshots = {};
      for (const [key, ref] of Object.entries(refs)) snapshots[key] = await transaction.get(ref);
      const event = (scope, amount, reason, checkInId = completionId) => ({
        pigeon_id: state.user.uid, nest_id: task.nest_id, scope, amount, reason, check_in_id: checkInId, created_at: now,
      });
      transaction.set(completionRef, {
        id: completionId,
        task_id: task.id,
        pigeon_id: state.user.uid,
        date,
        is_complete: complete,
        shield_protected: previous.data()?.shield_protected === true,
        created_at: previous.exists() ? previous.data().created_at : now,
        updated_at: now,
      });
      let pigeonDelta = 0;
      let nestDelta = 0;
      if (complete) {
        if (!snapshots.personal.exists()) {
          pigeonDelta += 10;
          transaction.set(refs.personal, event("pigeon", 10, "check_in"));
        }
        if (task.task_type === "shared" && !snapshots.nest.exists()) {
          nestDelta += 5;
          transaction.set(refs.nest, event("nest", 5, "shared_check_in"));
        }
        if (partnerComplete && state.nest.pigeons.length === 2 && !snapshots.together.exists()) {
          nestDelta += 5;
          transaction.set(refs.together, event("nest", 5, "together_bonus", `${task.id}_${date}`));
        }
      } else {
        if (snapshots.personal.exists() && !snapshots.personalReversal.exists()) {
          pigeonDelta -= 10;
          transaction.set(refs.personalReversal, event("pigeon", -10, "check_in_reversal"));
        }
        if (snapshots.nest.exists() && !snapshots.nestReversal.exists()) {
          nestDelta -= 5;
          transaction.set(refs.nestReversal, event("nest", -5, "shared_check_in_reversal"));
        }
        if (partnerComplete && snapshots.together.exists() && !snapshots.togetherReversal.exists()) {
          nestDelta -= 5;
          transaction.set(refs.togetherReversal, event("nest", -5, "together_bonus_reversal", `${task.id}_${date}`));
        }
      }
      transaction.update(profileRef, { total_tasks_completed: increment(complete ? 1 : -1), last_active_at: now, ...(pigeonDelta ? { coin_balance: increment(pigeonDelta) } : {}) });
      if (nestDelta) transaction.update(nestRef, { coin_balance: increment(nestDelta) });
      return true;
    });
    if (changed && complete) {
      let reward;
      if (checkpoint) {
        try {
          reward = await awardChest(completionId, task.nest_id);
          await unlockAchievement("first_checkpoint");
          savePendingChest(null);
        } catch (error) {
          state.error = `Check-in saved, but the chest failed. Retry it below. ${friendlyError(error)}`;
        }
      }
      const nextDates = previousTaskDates;
      nextDates.push(date);
      const newStreak = streak(task, nextDates, state.profile.shielded_dates || [], now).days;
      const milestones = [];
      if (historyReady) {
        if (!priorCompletions.length) milestones.push("first_check_in");
        if (task.task_type === "shared" && !state.tasks.some((item) => item.task_type === "shared" && priorCompletions.some((done) => done.task_id === item.id))) milestones.push("first_shared_completion");
      }
      if (previousStreak < 7 && newStreak >= 7) milestones.push("seven_day_streak");
      for (const milestone of milestones) await unlockAchievement(milestone);
      const streakMilestone = [7, 14, 30].find((value) => previousStreak < value && newStreak >= value);
      if (checkpoint || (historyReady && !previousToday) || streakMilestone) {
        state.celebration = { title: checkpoint ? "Checkpoint reached" : streakMilestone ? `${streakMilestone}-day momentum` : "Check-in complete", message: checkpoint ? `You've reached ${checkpoint.day_threshold} check-ins for ${task.name}.` : "Your progress is recorded. Keep the path moving.", reward: reward?.title };
        state.modal = "celebration";
        navigator.vibrate?.(80);
        playCelebrationSound();
      }
    }
    state.busy = false;
    if (!state.error) showMessage(complete ? "Check-in saved. Keep that promise to yourself." : "Check-in removed.", "success");
    else render();
  } catch (error) {
    state.busy = false;
    state.error = `Check-in or its follow-up could not be completed. ${friendlyError(error)}`;
    render();
  }
}

function playCelebrationSound() {
  const AudioContext = window.AudioContext || window.webkitAudioContext;
  if (!AudioContext) return;
  try {
    const context = new AudioContext();
    const oscillator = context.createOscillator();
    const volume = context.createGain();
    oscillator.type = "sine";
    oscillator.frequency.setValueAtTime(660, context.currentTime);
    oscillator.frequency.exponentialRampToValueAtTime(990, context.currentTime + 0.15);
    volume.gain.setValueAtTime(0.06, context.currentTime);
    volume.gain.exponentialRampToValueAtTime(0.001, context.currentTime + 0.22);
    oscillator.connect(volume);
    volume.connect(context.destination);
    oscillator.onended = () => context.close().catch((error) => showMessage(`Celebration audio could not close. ${friendlyError(error)}`));
    oscillator.start();
    oscillator.stop(context.currentTime + 0.22);
  } catch (error) {
    showMessage(`Celebration sound is unavailable. ${friendlyError(error)}`);
  }
}

async function awardChest(checkInId, nestId) {
  const reward = chestReward(checkInId);
  const ref = doc(db, "coin_transactions", `chest_${checkInId}`);
  const completionRef = doc(db, "task_completions", checkInId);
  const profileRef = doc(db, "pigeons", state.user.uid);
  const now = new Date();
  await runTransaction(db, async (transaction) => {
    const event = await transaction.get(ref);
    if (event.exists()) return;
    const completion = await transaction.get(completionRef);
    if (!completion.exists() || !completion.data().is_complete || completion.data().pigeon_id !== state.user.uid) {
      throw new Error("The checkpoint check-in is not complete.");
    }
    const profile = await transaction.get(profileRef);
    if (!profile.exists()) throw new Error("Your profile could not be found.");
    const fields = reward.type === "coins" ? { coin_balance: increment(reward.amount) }
      : reward.type === "cosmetic" ? { unlocked_cosmetics: arrayUnion(reward.value) }
        : { streak_shields: increment(1) };
    transaction.update(profileRef, fields);
    transaction.set(ref, {
      pigeon_id: state.user.uid, nest_id: nestId, scope: "pigeon", amount: reward.amount || 0,
      reason: "checkpoint_chest", check_in_id: checkInId, created_at: now,
      reward_type: reward.type, ...(reward.value ? { reward_value: reward.value } : {}),
    });
  });
  return reward;
}

const achievementDetails = {
  first_check_in: ["First Flight", "Completed your first task check-in."],
  first_shared_completion: ["In Sync", "Completed a shared task with your nest."],
  seven_day_streak: ["Seven-Day Momentum", "Kept a task streak alive for seven scheduled days."],
  first_checkpoint: ["First Milestone", "Reached your first task checkpoint."],
};

async function unlockAchievement(type) {
  const profileRef = doc(db, "pigeons", state.user.uid);
  const now = new Date();
  await runTransaction(db, async (transaction) => {
    const profile = await transaction.get(profileRef);
    if (!profile.exists()) throw new Error("Your profile could not be found.");
    const id = `${state.user.uid}_${type}`;
    if ((profile.data().achievements || []).some((item) => item.id === id)) return;
    const [title, description] = achievementDetails[type];
    transaction.update(profileRef, { achievements: arrayUnion({
      id, nest_id: state.nest.id, pigeon_id: state.user.uid, type, title, description, unlocked_at: now,
    }) });
  });
}

async function purchaseItem(itemId) {
  const prices = { pigeon_aura: 60, pigeon_crown: 100, streak_shield: 40, nest_banner: 80 };
  const price = prices[itemId];
  if (!price) throw new Error("That shop item is unavailable.");
  const isNest = itemId === "nest_banner";
  const balanceRef = doc(db, isNest ? "nests" : "pigeons", isNest ? state.nest.id : state.user.uid);
  const eventRef = doc(db, "coin_transactions", `purchase_${crypto.randomUUID()}`);
  const now = new Date();
  await runTransaction(db, async (transaction) => {
    const balance = await transaction.get(balanceRef);
    if (!balance.exists()) throw new Error("Your profile or nest could not be found.");
    if (itemId !== "streak_shield" && (balance.data().unlocked_cosmetics || []).includes(itemId)) throw new Error("You already own that item.");
    if ((balance.data().coin_balance || 0) < price) throw new Error("You don't have enough coins for this item.");
    transaction.update(balanceRef, {
      coin_balance: increment(-price), updated_at: now,
      ...(itemId === "streak_shield" ? { streak_shields: increment(1) } : { unlocked_cosmetics: arrayUnion(itemId) }),
    });
    transaction.set(eventRef, { pigeon_id: state.user.uid, nest_id: state.nest.id, scope: isNest ? "nest" : "pigeon", amount: -price, reason: "shop_purchase", item_id: itemId, created_at: now });
  });
}

async function useShield(task) {
  const date = localDateKey(new Date());
  const shieldKey = `${task.id}_${date}`;
  const profileRef = doc(db, "pigeons", state.user.uid);
  const eventRef = doc(db, "coin_transactions", `shield_use_${state.user.uid}_${shieldKey}`);
  const completionId = `${task.id}_${state.user.uid}_${date}`;
  const completionRef = doc(db, "task_completions", completionId);
  await runTransaction(db, async (transaction) => {
    const profile = await transaction.get(profileRef);
    const event = await transaction.get(eventRef);
    const completion = await transaction.get(completionRef);
    if (!profile.exists()) throw new Error("Your profile could not be found.");
    if ((profile.data().streak_shields || 0) < 1) throw new Error("You don't have a streak shield available.");
    if ((profile.data().shielded_dates || []).includes(shieldKey) || event.exists()) throw new Error("A shield has already been used for this task today.");
    transaction.update(profileRef, { streak_shields: increment(-1), shielded_dates: arrayUnion(shieldKey) });
    transaction.set(completionRef, {
      id: completionId, task_id: task.id, pigeon_id: state.user.uid, date,
      is_complete: completion.data()?.is_complete === true, shield_protected: true,
      created_at: completion.data()?.created_at || new Date(),
      updated_at: completion.data()?.updated_at || new Date(),
    }, { merge: true });
    transaction.set(eventRef, { pigeon_id: state.user.uid, nest_id: task.nest_id, scope: "pigeon", amount: 0, reason: "streak_shield_used", item_id: "streak_shield", shielded_date: date, task_id: task.id, created_at: new Date() });
  });
}

async function claimCheckpoint(task, checkpoint) {
  const count = Object.values(state.completions[task.id] || {}).filter((item) => item.pigeon_id === state.user.uid && item.is_complete).length;
  if (!state.completions[task.id] || count < checkpoint.day_threshold) throw new Error("This checkpoint is not ready to claim.");
  const id = `${task.id}_${state.user.uid}_${checkpoint.id}`;
  const ref = doc(db, "claimed_deservings", id);
  await runTransaction(db, async (transaction) => {
    const existing = await transaction.get(ref);
    if (existing.exists()) throw new Error("This deserving has already been claimed.");
    transaction.set(ref, { id, task_id: task.id, deserving: checkpoint.deserving, pigeon_id: state.user.uid, date_claimed: localDateKey(new Date()), claimed_at: new Date(), task_type: task.task_type });
  });
}

function maybeSendReminder() {
  if (!state.remindersEnabled || !state.user || !state.nest || typeof Notification === "undefined" || Notification.permission !== "granted") return;
  const now = new Date();
  const today = localDateKey(now);
  if (now.getHours() < 19 || lastReminderDate === today) return;
  const tasks = state.tasks.filter((task) => task.task_type === "shared" || task.created_by === state.user.uid);
  if (tasks.some((task) => !state.completions[task.id] || state.completionErrors[task.id])) return;
  const atRisk = tasks.filter((task) => taskStreak(task).isAtRisk);
  const upcoming = tasks.filter((task) => {
    const count = Object.values(state.completions[task.id]).filter((item) => item.pigeon_id === state.user.uid && item.is_complete).length;
    return (task.checkpoints || []).some((checkpoint) => checkpoint.day_threshold === count + 1);
  });
  if (!atRisk.length && !upcoming.length) return;
  try {
    new Notification(atRisk.length ? "SYSTEM // Your streak needs you" : "Your next reward is close!", {
      body: atRisk.length ? `${atRisk.length} streak${atRisk.length === 1 ? " is" : "s are"} at risk today.` : `${upcoming.length} reward${upcoming.length === 1 ? " is" : "s are"} one check-in away.`,
      tag: `pigeon-reminder-${today}`,
    });
    lastReminderDate = today;
  } catch (error) {
    showMessage(`Browser reminder could not be shown. ${friendlyError(error)}`);
  }
}

async function handleSignOut() {
  try {
    await signOut(auth);
  } catch (error) {
    showMessage(friendlyError(error));
  }
}

function render() {
  coverDrag = null;
  document.documentElement.dataset.theme = state.theme;
  if (!state.user) {
    root.innerHTML = renderAuth();
    return;
  }
  if (!state.profile) {
    root.innerHTML = `<div class="boot-screen"><span class="brand-mark">P</span><p>Loading your profile…</p>${state.error ? `<div class="alert error">${escapeHtml(state.error)}</div><button class="button ghost" data-action="signout">Sign out</button>` : ""}</div>`;
    return;
  }
  if (!state.profile.nest_id || !state.nest) {
    root.innerHTML = renderNestSetup();
    return;
  }
  root.innerHTML = renderApp();
  updateCoverEditor();
}

window.addEventListener("resize", updateCoverEditor);

root.addEventListener("load", (event) => {
  if (event.target.matches?.("#cover-editor-viewport img")) updateCoverEditor();
}, true);

root.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (state.busy) return;
  if (event.target.id === "auth-form") await handleAuthSubmit(event.target);
  else if (event.target.id === "create-nest-form") await createNest(event.target);
  else if (event.target.id === "join-nest-form") await joinNest(event.target);
  else if (event.target.id === "goal-form") await createTask(event.target);
});

root.addEventListener("input", (event) => {
  if (event.target.id === "cover-zoom" && state.coverDraft && !state.coverBusy) {
    state.coverDraft.layout.zoom = Number(event.target.value);
    updateCoverEditor();
  }
  if (event.target.name === "inviteCode") event.target.value = event.target.value.toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (event.target.form?.id === "goal-form") {
    state.goalDraft[event.target.name] = event.target.value;
    state.modalError = "";
  }
});

root.addEventListener("change", async (event) => {
  if (event.target.id === "nest-cover-input" && event.target.files?.[0]) {
    await prepareCoverDraft(event.target.files[0]);
  }
});

root.addEventListener("pointerdown", (event) => {
  const viewport = event.target.closest("#cover-editor-viewport");
  if (!viewport || !state.coverDraft || state.coverBusy || !event.isPrimary || event.button !== 0) return;
  const image = viewport.querySelector("img");
  if (!image.naturalWidth || !image.naturalHeight) return;
  event.preventDefault();
  viewport.focus();
  const crop = viewport.querySelector(".cover-crop-frame").getBoundingClientRect();
  coverDrag = { pointerId: event.pointerId, startX: event.clientX, startY: event.clientY,
    layout: { ...state.coverDraft.layout }, width: crop.width, height: crop.height,
    imageWidth: image.naturalWidth, imageHeight: image.naturalHeight };
  viewport.setPointerCapture(event.pointerId);
});

root.addEventListener("pointermove", (event) => {
  if (!coverDrag || coverDrag.pointerId !== event.pointerId || !state.coverDraft || state.coverBusy) return;
  const drag = coverDrag;
  state.coverDraft.layout = panCover(drag.layout, event.clientX - drag.startX, event.clientY - drag.startY,
    drag.imageWidth, drag.imageHeight, drag.width, drag.height);
  updateCoverEditor();
});

for (const name of ["pointerup", "pointercancel", "lostpointercapture"]) {
  root.addEventListener(name, () => { coverDrag = null; });
}

root.addEventListener("error", (event) => {
  if (event.target.matches?.("#cover-editor-viewport img")) {
    state.modalError = "This photo could not be displayed. Cancel and choose another photo.";
    const alert = root.querySelector(".cover-editor .alert") || document.createElement("div");
    alert.className = "alert error";
    alert.setAttribute("role", "alert");
    alert.textContent = state.modalError;
    if (!alert.isConnected) {
      root.querySelector(".cover-editor-actions")?.before(alert);
    }
  } else if (event.target.matches?.(".nest-cover-photo img")) {
    state.coverSource = "";
    state.coverError = "The nest cover could not be displayed. Replace it with another photo.";
    render();
  }
}, true);

root.addEventListener("keydown", (event) => {
  const menu = root.querySelector(".cover-menu[open]");
  if (event.key === "Escape" && menu) {
    menu.open = false;
    menu.querySelector("summary").focus();
    event.preventDefault();
    return;
  }
  if (event.target.id === "cover-editor-viewport" && state.coverDraft && !state.coverBusy) {
    const shifts = { ArrowLeft: ["position_x", 0.02], ArrowRight: ["position_x", -0.02],
      ArrowUp: ["position_y", 0.02], ArrowDown: ["position_y", -0.02] };
    const shift = shifts[event.key];
    if (shift) {
      event.preventDefault();
      state.coverDraft.layout[shift[0]] = Math.min(1, Math.max(0, state.coverDraft.layout[shift[0]] + shift[1]));
      updateCoverEditor();
      return;
    }
  }
  if (event.key === "Escape" && state.modal) {
    if (state.modal === "cover-editor" && state.coverBusy) return;
    state.coverDraft = null;
    coverDrag = null;
    state.modal = null;
    state.modalError = "";
    state.goalDraft = {};
    render();
  }
});

root.addEventListener("click", async (event) => {
  const button = event.target.closest("[data-action]");
  if (!button) {
    if (event.target.classList.contains("modal-backdrop") && state.modal !== "cover-editor") state.modal = null, render();
    return;
  }
  const action = button.dataset.action;
  if (action === "cover-options") {
    if (state.coverBusy || state.coverLoading) event.preventDefault();
  } else if (action === "choose-cover") {
    root.querySelector(".cover-menu")?.removeAttribute("open");
    root.querySelector("#nest-cover-input")?.click();
  } else if (action === "edit-cover") {
    if (state.coverData && !state.coverBusy) openCoverEditor(state.coverData);
  } else if (action === "reset-cover-layout") {
    if (!state.coverDraft || state.coverBusy) return;
    state.coverDraft.layout = coverLayout({});
    updateCoverEditor();
  } else if (action === "save-cover-layout") {
    if (!state.coverDraft || state.coverBusy) return;
    await saveCover({ ...state.coverDraft.cover, layout: { ...state.coverDraft.layout } });
  } else if (action === "remove-cover") {
    state.modal = "remove-cover";
    render();
    root.querySelector('[data-action="close-modal"]')?.focus();
  } else if (action === "confirm-remove-cover") {
    state.modal = null;
    await saveCover(null);
  } else if (action === "retry-cover") {
    subscribeCover(state.nest.id);
    render();
  } else if (action === "auth-mode") {
    state.authMode = button.dataset.mode;
    state.error = "";
    render();
  } else if (action === "google-signin") {
    await handleGoogleSignIn();
  } else if (action === "avatar") {
    state.avatar = button.dataset.avatar;
    render();
  } else if (action === "signout") {
    await handleSignOut();
  } else if (action === "navigate") {
    state.screen = button.dataset.screen;
    state.error = "";
    render();
  } else if (action === "theme") {
    state.theme = state.theme === "dark" ? "light" : "dark";
    try {
      localStorage.setItem("ppp-theme", state.theme);
      state.error = "";
    } catch {
      state.error = "Your appearance changed, but this browser could not save the preference.";
    }
    render();
  } else if (action === "new-task") {
    state.modal = "goal";
    state.modalError = "";
    state.goalDraft = {};
    render();
    root.querySelector('input[name="name"]')?.focus();
  } else if (action === "close-modal") {
    if (state.modal === "cover-editor" && state.coverBusy) return;
    state.coverDraft = null;
    coverDrag = null;
    state.modal = null;
    state.modalError = "";
    state.goalDraft = {};
    render();
  } else if (action === "toggle-task") {
    await toggleTask(button.dataset.task);
  } else if (action === "shop") {
    state.screen = "shop";
    state.error = "";
    render();
  } else if (action === "shop-help") {
    state.shopHelp = !state.shopHelp;
    render();
  } else if (action === "reminders") {
    try {
      if (state.remindersEnabled) {
        localStorage.setItem("ppp-reward-reminders", "disabled");
        state.remindersEnabled = false;
      } else {
        if (typeof Notification === "undefined") throw new Error("This browser does not support notifications.");
        if (await Notification.requestPermission() !== "granted") throw new Error("Notification permission was not granted.");
        localStorage.setItem("ppp-reward-reminders", "enabled");
        state.remindersEnabled = true;
        maybeSendReminder();
      }
    } catch (error) {
      state.error = `Could not update browser reminders. ${friendlyError(error)}`;
    }
    render();
  } else if (action === "open-chest") {
    state.celebration.opened = true;
    render();
  } else if (["purchase", "shield", "claim", "retry-chest"].includes(action)) {
    if (state.busy) return;
    state.busy = true;
    state.error = "";
    state.modalError = "";
    render();
    try {
      if (action === "purchase") {
        await purchaseItem(button.dataset.item);
        showMessage("Unlocked. Your balance has been updated.", "success");
      } else if (action === "retry-chest") {
        const pending = state.pendingChest;
        const completion = await getDoc(doc(db, "task_completions", pending.completionId));
        if (!completion.exists() || !completion.data().is_complete) {
          savePendingChest(null);
          throw new Error("The check-in was not saved. Please check in again.");
        }
        const task = state.tasks.find((item) => item.id === completion.data().task_id);
        const checkpoint = task?.checkpoints?.find((item) => item.id === pending.checkpointId);
        if (!task || !state.completions[task.id] || !checkpoint) throw new Error("Checkpoint history is unavailable. Try again.");
        const count = Object.values(state.completions[task.id]).filter((item) => item.pigeon_id === state.user.uid && item.is_complete).length;
        if (count < checkpoint.day_threshold) throw new Error("The checkpoint has not been reached yet.");
        const reward = await awardChest(pending.completionId, pending.nestId);
        await unlockAchievement("first_checkpoint");
        savePendingChest(null);
        state.celebration = { title: "Checkpoint reward", message: "Your checkpoint reward is ready.", reward: reward.title };
        state.modal = "celebration";
      } else {
        const task = state.tasks.find((item) => item.id === button.dataset.task);
        if (!task || !state.completions[task.id]) throw new Error("Goal history is unavailable. Try again.");
        if (action === "shield") {
          if (!taskStreak(task).isAtRisk) throw new Error("This streak is not currently at risk.");
          await useShield(task);
          showMessage("Your streak is protected today.", "success");
        } else {
          const checkpoint = (task.checkpoints || []).find((item) => item.id === button.dataset.checkpoint);
          if (!checkpoint || !state.claims) throw new Error("Reward history is unavailable. Try again.");
          await claimCheckpoint(task, checkpoint);
          showMessage("Your deserving was added to reward history.", "success");
        }
      }
    } catch (error) {
      state.error = friendlyError(error);
    }
    state.busy = false;
    render();
  } else if (action === "copy-code") {
    try {
      await navigator.clipboard.writeText(state.nest.invite_code);
      showMessage("Invite code copied.", "success");
    } catch {
      showMessage(`Invite code: ${state.nest.invite_code}`);
    }
  } else if (action === "filter") {
    state.filter = button.dataset.filter;
    render();
  } else if (action === "month-shift") {
    state.calendarDate = new Date(state.calendarDate.getFullYear(), state.calendarDate.getMonth() + Number(button.dataset.direction), 1);
    render();
  } else if (action === "current-month") {
    state.calendarDate = new Date();
    state.selectedDate = localDateKey(new Date());
    render();
  } else if (action === "select-date") {
    state.selectedDate = button.dataset.date;
    render();
  } else if (action === "dismiss-error") {
    state.error = "";
    render();
  }
});

document.addEventListener("pointerdown", (event) => {
  const menu = root.querySelector(".cover-menu[open]");
  if (menu && !menu.contains(event.target)) menu.open = false;
});

async function start() {
  try {
    const { firebaseConfig } = await import("./firebase-config.js");
    if (!firebaseConfig?.apiKey || !firebaseConfig?.projectId || !firebaseConfig?.appId) {
      throw new Error("Firebase is not configured yet. Add the Firebase Web app values to Render as described in README.md.");
    }
    const app = initializeApp(firebaseConfig);
    auth = getAuth(app);
    db = getFirestore(app);
    onAuthStateChanged(auth, (user) => {
      state.user = user;
      state.busy = false;
      state.error = "";
      if (user) subscribeProfile(user);
      else {
        clearListeners();
        state.screen = "home";
        render();
      }
    }, (error) => showMessage(friendlyError(error)));
  } catch (error) {
    root.innerHTML = `<main class="config-error"><span class="brand-mark">P</span><p class="eyebrow">ONE LAST SETUP STEP</p><h1>Connect your Firebase project</h1><p>${escapeHtml(error.message)}</p><a class="button primary" href="https://console.firebase.google.com/" target="_blank" rel="noreferrer">Open Firebase Console ↗</a><small>See the Render deployment instructions in README.md.</small></main>`;
  }
}

start();
let lastActivityDate = localDateKey(new Date());
function refreshActivityDate() {
  const date = localDateKey(new Date());
  if (date !== lastActivityDate) {
    lastActivityDate = date;
    render();
  }
}
setInterval(() => {
  refreshActivityDate();
  maybeSendReminder();
}, 60_000);
document.addEventListener("visibilitychange", () => {
  if (!document.hidden) refreshActivityDate();
});
