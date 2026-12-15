import { getCurrentWindow } from "@tauri-apps/api/window";

/** Apparence choisie dans les réglages, propre à ce Mac. */
export type Appearance = "system" | "light" | "dark";

const STORAGE = "appearance";

export function savedAppearance(): Appearance {
  try {
    const value = localStorage.getItem(STORAGE);
    return value === "light" || value === "dark" ? value : "system";
  } catch {
    return "system";
  }
}

export function applyAppearance(appearance: Appearance) {
  if (appearance === "system") document.documentElement.removeAttribute("data-appearance");
  else document.documentElement.setAttribute("data-appearance", appearance);
  // Boutons de la fenêtre et dialogues de macOS.
  void getCurrentWindow()
    .setTheme(appearance === "system" ? null : appearance)
    .catch(() => undefined);
  try {
    localStorage.setItem(STORAGE, appearance);
  } catch {
    /* Le choix ne sera pas retenu. */
  }
}
