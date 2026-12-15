/* Mises à jour : plugin updater de Tauri. La release publie « latest.json », signé avec la clé de mise à jour.
   Rien ne s'installe sans ton accord, et rien n'est cherché en développement. */
import { useSyncExternalStore } from "react";
import { check, type Update } from "@tauri-apps/plugin-updater";
import { relaunch } from "@tauri-apps/plugin-process";
import { errorText } from "aervorn-ui";

export interface UpdaterState {
  status: "idle" | "checking" | "upToDate" | "available" | "installing" | "error";
  version: string | null;
  /** Notes de version de la mise à jour proposée (deux langues, voir notes.ts) */
  notes: string | null;
  error: string | null;
  lastCheck: number | null;
}

const AUTO = "updates.auto";
const LAST = "updates.lastCheck";

export const updatesEnabled = !import.meta.env.DEV;
export const autoCheck = () => localStorage.getItem(AUTO) !== "no";
export const setAutoCheck = (on: boolean) => localStorage.setItem(AUTO, on ? "yes" : "no");

let state: UpdaterState = { status: "idle", version: null, notes: null, error: null, lastCheck: Number(localStorage.getItem(LAST)) || null };
const listeners = new Set<() => void>();
const set = (next: Partial<UpdaterState>) => {
  state = { ...state, ...next };
  listeners.forEach((listener) => listener());
};
let pending: Update | null = null;

export const useUpdater = () =>
  useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    () => state,
  );

/** `quiet` : recherche automatique, une erreur (hors ligne…) ne s'affiche pas. */
export async function checkForUpdates(quiet = false) {
  if (!updatesEnabled || state.status === "checking" || state.status === "installing") return;
  set({ status: "checking", error: null });
  try {
    pending = await check();
    const now = Date.now();
    localStorage.setItem(LAST, String(now));
    set({ status: pending ? "available" : "upToDate", version: pending?.version ?? null, notes: pending?.body ?? null, lastCheck: now });
  } catch (e) {
    set(quiet ? { status: "idle" } : { status: "error", error: errorText(e) });
  }
}

export async function installUpdate() {
  if (!pending) return;
  set({ status: "installing", error: null });
  try {
    await pending.downloadAndInstall();
    await relaunch();
  } catch (e) {
    set({ status: "error", error: errorText(e) });
  }
}

/** Au lancement, puis une fois par jour tant que l'app tourne. */
export function watchUpdates(): () => void {
  const due = () => {
    if (autoCheck() && Date.now() - (state.lastCheck ?? 0) > 86_400_000) void checkForUpdates(true);
  };
  const first = setTimeout(() => autoCheck() && void checkForUpdates(true), 4000);
  const hourly = setInterval(due, 3_600_000);
  return () => {
    clearTimeout(first);
    clearInterval(hourly);
  };
}
