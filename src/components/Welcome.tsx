import { useEffect, useState, type FormEvent } from "react";
import { open } from "@tauri-apps/plugin-dialog";
import { api, type View } from "../api";

export default function Welcome({ onOpen }: { onOpen: (view: View) => void }) {
  const [hasArchive, setHasArchive] = useState(false);
  const [path, setPath] = useState<string | null>(null);
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    api.status().then((status) => setHasArchive(status.hasArchive)).catch((e) => setError(String(e)));
  }, []);

  const run = async (action: () => Promise<View>) => {
    setBusy(true);
    setError("");
    try {
      onOpen(await action());
    } catch (e) {
      setError(String(e));
      setBusy(false);
    }
  };

  const choose = async () => {
    const chosen = await open({ filters: [{ name: "Sauvegarde Vestora", extensions: ["vestora"] }] });
    if (chosen) {
      setPath(chosen);
      setPassword("");
      setError("");
    }
  };

  const submit = (event: FormEvent) => {
    event.preventDefault();
    void run(() => (path ? api.importArchive(path, password) : api.unlock(password)));
  };

  const askPassword = path !== null || hasArchive;

  return (
    <div className="welcome" data-tauri-drag-region>
      <div className="welcome-card">
        <h1>Vestora</h1>
        <p className="muted">
          {path
            ? path.split("/").pop()
            : hasArchive
              ? "Saisis le mot de passe de ta sauvegarde."
              : "Importe une sauvegarde chiffrée faite avec Vestora pour retrouver tes données."}
        </p>
        {askPassword && (
          <form onSubmit={submit}>
            <input
              className="field"
              type="password"
              placeholder="Mot de passe de la sauvegarde"
              aria-label="Mot de passe de la sauvegarde"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoFocus
            />
            <button className="button primary" disabled={busy || !password}>
              {busy ? "Ouverture…" : "Ouvrir"}
            </button>
          </form>
        )}
        {error && <p className="error" role="alert">{error}</p>}
        <div className="welcome-actions">
          <button className={askPassword ? "button plain" : "button primary"} onClick={choose} disabled={busy}>
            {hasArchive ? "Importer une autre sauvegarde…" : "Choisir une sauvegarde…"}
          </button>
          <button className="button plain" onClick={() => void run(api.openDemo)} disabled={busy}>
            Voir la démonstration
          </button>
        </div>
        <p className="hint">Cette version est en lecture seule : la saisie se fait encore dans l'app actuelle.</p>
      </div>
    </div>
  );
}
