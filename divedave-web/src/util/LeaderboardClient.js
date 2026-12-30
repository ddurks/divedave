import {
  LEADERBOARD_NAME_MAX,
  LEADERBOARD_SECRET,
  LEADERBOARD_TOP_N,
  LEADERBOARD_URL,
} from "./Constants.js";
import { GameState } from "./GameState.js";

const TIMEOUT_MS = 3000;

async function request(path, options = {}) {
  if (!LEADERBOARD_URL) return null;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
  try {
    const response = await fetch(LEADERBOARD_URL + path, {
      ...options,
      signal: controller.signal,
    });
    if (!response.ok) return null;
    return await response.json();
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function signSubmission(name, score, streak, ts) {
  const payload = `web|${name}|${score}|${streak}|${ts}|${LEADERBOARD_SECRET}`;
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(payload),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export const LeaderboardClient = {
  sanitizeName(raw) {
    return raw
      .replace(/[^A-Za-z0-9 .-]/g, "")
      .trim()
      .slice(0, LEADERBOARD_NAME_MAX);
  },

  qualifies(score) {
    const entries = GameState.leaderboardTop && GameState.leaderboardTop.web;
    if (!entries || score <= 0) return false;
    return (
      entries.length < LEADERBOARD_TOP_N ||
      score > entries[entries.length - 1].score
    );
  },

  refreshTop() {
    return request("/top").then((top) => {
      if (top) GameState.leaderboardTop = top;
    });
  },

  async submitScore(name, score, streak) {
    const ts = Math.floor(Date.now() / 1000);
    const sig = await signSubmission(name, score, streak, ts);
    return request("/score", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ platform: "web", name, score, streak, ts, sig }),
    });
  },

  async report(platform, entry) {
    const result = await request("/report", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ platform, name: entry.name, score: entry.score }),
    });
    return Boolean(result && result.ok);
  },
};
