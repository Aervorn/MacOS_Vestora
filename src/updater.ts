import { getIdentifier, getVersion } from "@tauri-apps/api/app";
import { relaunch } from "@tauri-apps/plugin-process";
import { check } from "@tauri-apps/plugin-updater";
import { createUpdater, pluginBackend } from "aervorn-ui";
import { hasDraft } from "./drafts";

/** Mises à jour : logique, textes et interface viennent d'aervorn-ui, comme dans les autres apps. */
export const updater = createUpdater({
  name: "Vestora",
  backend: pluginBackend(check, relaunch),
  version: getVersion,
  identifier: getIdentifier,
  dev: import.meta.env.DEV,
  language: () => "fr",
  // Les écritures en cours, elles, sont attendues par Rust au moment de quitter (writes.rs).
  beforeRelaunch: async () => {
    if (hasDraft()) throw new Error("une saisie est en cours. Enregistre-la ou annule-la, puis relance.");
  },
});
