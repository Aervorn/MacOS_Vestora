import { useEffect, useState } from "react";
import { getVersion } from "@tauri-apps/api/app";
import { UpdateNotes } from "aervorn-ui";
import { closeUpdate, installUpdate, useUpdater } from "../updater";

/** Mise à jour disponible, avec ses notes de version : la même fenêtre que dans Glypho. */
export default function UpdateDialog() {
  const { version, notes, open } = useUpdater();
  const [current, setCurrent] = useState("");
  useEffect(() => void getVersion().then(setCurrent), []);
  useEffect(() => {
    if (!open) return;
    const key = (e: KeyboardEvent) => e.key === "Escape" && closeUpdate();
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [open]);

  if (!open || !version) return null;
  return (
    <div className="about-backdrop" onMouseDown={closeUpdate}>
      <div className="update-dialog" role="dialog" aria-label="Mise à jour disponible" onMouseDown={(e) => e.stopPropagation()}>
        <h2>Mise à jour disponible</h2>
        <p className="muted">Vestora {version} est disponible — tu as la {current || "?"}.</p>
        <UpdateNotes notes={notes} lang="fr" title="Nouveautés" />
        <div className="update-actions">
          <button className="button" onClick={closeUpdate}>Plus tard</button>
          <button className="button primary" autoFocus onClick={() => void installUpdate()}>Installer et relancer</button>
        </div>
      </div>
    </div>
  );
}
