/* Mises à jour : plugin updater de Tauri. La release publie « latest.json », signé avec la clé de mise à jour.
   Rien ne s'installe sans ton accord, et rien n'est cherché en développement.
   Même comportement que Glypho : au lancement, seule la ligne de la barre latérale change ; la fenêtre des
   nouveautés s'ouvre en cliquant cette ligne, ou après une recherche demandée par le menu ou les réglages. */
import { useSyncExternalStore } from "react";
import { getVersion } from "@tauri-apps/api/app";
import { check, type Update } from "@tauri-apps/plugin-updater";
import { relaunch } from "@tauri-apps/plugin-process";
import { errorText, showToast } from "aervorn-ui";

export interface UpdaterState {
  status: "idle" | "checking" | "upToDate" | "available" | "installing";
  version: string | null;
  /** Notes de version de la mise à jour proposée (deux langues, voir UpdateNotes d'aervorn-ui) */
  notes: string | null;
  lastCheck: number | null;
  /** La fenêtre des nouveautés est ouverte. */
  open: boolean;
}

/** « auto » : rien ne s'affiche. « row » : ligne de la barre latérale. « request » : menu ou réglages, le
    résultat est toujours annoncé. */
export type CheckOrigin = "auto" | "row" | "request";

const AUTO = "updates.auto";
const LAST = "updates.lastCheck";

export const updatesEnabled = !import.meta.env.DEV;
export const autoCheck = () => localStorage.getItem(AUTO) !== "no";
export const setAutoCheck = (on: boolean) => localStorage.setItem(AUTO, on ? "yes" : "no");

let state: UpdaterState = { status: "idle", version: null, notes: null, lastCheck: Number(localStorage.getItem(LAST)) || null, open: false };
const listeners = new Set<() => void>();
const set = (next: Partial<UpdaterState>) => {
  state = { ...state, ...next };
  listeners.forEach((listener) => listener());
};
let pending: Update | null = null;
/** Origine de la recherche en cours ; une demande faite pendant une recherche automatique est annoncée. */
let origin: CheckOrigin = "auto";

export const useUpdater = () =>
  useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    () => state,
  );

export const openUpdate = () => pending && set({ open: true });
export const closeUpdate = () => set({ open: false });

/** Les messages du plugin sont en anglais. */
function reason(error: unknown): string {
  const text = errorText(error);
  if (/signature|minisign|public key/i.test(text)) return "la signature du fichier n'est pas la bonne.";
  if (/request|network|connect|timed? ?out|dns|release json|download/i.test(text)) return "le serveur est injoignable. Vérifie ta connexion.";
  return text;
}

export async function checkForUpdates(from: CheckOrigin = "auto") {
  if (!updatesEnabled) {
    if (from === "request") showToast("Mises à jour désactivées en développement.");
    return;
  }
  if (state.status === "installing") return;
  if (state.status === "checking") {
    if (from !== "auto") origin = from;
    return;
  }
  origin = from;
  set({ status: "checking" });
  try {
    pending = await check();
    const now = Date.now();
    localStorage.setItem(LAST, String(now));
    set({
      status: pending ? "available" : "upToDate",
      version: pending?.version ?? null,
      notes: pending?.body ?? null,
      lastCheck: now,
      open: pending ? state.open || origin === "request" : false,
    });
    if (!pending && origin === "request") showToast(`Vestora ${await getVersion()} est à jour.`);
  } catch (e) {
    // Une mise à jour déjà trouvée reste proposée.
    set({ status: pending ? "available" : "idle" });
    if (origin !== "auto") showToast(`Impossible de rechercher les mises à jour : ${reason(e)}`);
  }
}

export async function installUpdate() {
  if (!pending || state.status === "installing") return;
  set({ status: "installing", open: false });
  showToast("Téléchargement de la mise à jour…");
  try {
    await pending.downloadAndInstall();
    await relaunch();
  } catch (e) {
    set({ status: "available" });
    showToast(`La mise à jour n'a pas été installée : ${reason(e)}`);
  }
}

/** Au lancement, puis une fois par jour tant que l'app tourne. */
export function watchUpdates(): () => void {
  const due = () => {
    if (autoCheck() && Date.now() - (state.lastCheck ?? 0) > 86_400_000) void checkForUpdates();
  };
  const first = setTimeout(() => autoCheck() && void checkForUpdates(), 4000);
  const hourly = setInterval(due, 3_600_000);
  return () => {
    clearTimeout(first);
    clearInterval(hourly);
  };
}
