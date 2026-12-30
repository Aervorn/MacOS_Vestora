import { useEffect, useRef, useState, type FormEvent } from "react";
import { confirm, open } from "@tauri-apps/plugin-dialog";
import { Fingerprint } from "lucide-react";
import { api, type View } from "../api";
import { errorText } from "aervorn-ui";
import { useDraft } from "../drafts";

export default function Welcome({ auto, onOpen }: { auto: boolean; onOpen: (view: View) => void }) {
  const [canTouchId, setCanTouchId] = useState(false);
  const [touchId, setTouchId] = useState(false);
  const [remember, setRemember] = useState(true);
  const asked = useRef(false);
  const [hasArchive, setHasArchive] = useState(false);
  const [path, setPath] = useState<string | null>(null);
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  /* Première utilisation sans sauvegarde : on choisit un mot de passe. */
  const [creating, setCreating] = useState(false);
  const [confirmation, setConfirmation] = useState("");

  useDraft(creating && password !== "");

  const run = async (action: () => Promise<View>) => {
    setBusy(true);
    setError("");
    try {
      onOpen(await action());
    } catch (e) {
      setError(errorText(e));
      setBusy(false);
    }
  };

  useEffect(() => {
    api
      .status()
      .then((status) => {
        setHasArchive(status.hasArchive);
        setCanTouchId(status.canTouchId);
        setTouchId(status.touchId && status.hasArchive);
        setRemember(!status.hasArchive || status.touchId);
        // Une seule fois, au lancement.
        if (auto && status.touchId && status.hasArchive && !asked.current) {
          asked.current = true;
          void run(api.unlockTouchId);
        }
      })
      .catch((e) => setError(errorText(e)));
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const choose = async () => {
    const chosen = await open({ filters: [{ name: "Sauvegarde Vestora", extensions: ["vestora"] }] });
    if (chosen) {
      setPath(chosen);
      setCreating(false);
      setPassword("");
      setError("");
    }
  };

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const keep = canTouchId && remember;
    if (creating) {
      if (password !== confirmation) {
        setError("Les deux mots de passe sont différents.");
        return;
      }
      void run(() => api.createPortfolio(password, keep));
      return;
    }
    if (path && hasArchive) {
      const ok = await confirm(
        "Remplacer les données de l'application par cette sauvegarde ?\nLes données actuelles sont gardées dans le dossier « sauvegardes ».",
        { title: "Vestora", kind: "warning", okLabel: "Remplacer", cancelLabel: "Annuler" },
      );
      if (!ok) return;
    }
    void run(() => (path ? api.importArchive(path, password, keep) : api.unlock(password, keep)));
  };

  const askPassword = path !== null || hasArchive || creating;
  const passwordLabel = creating ? "Nouveau mot de passe" : path ? "Mot de passe de la sauvegarde" : "Mot de passe";

  return (
    <div className="welcome" data-tauri-drag-region>
      <div className="welcome-card">
        <h1>Vestora</h1>
        <p className="muted">
          {creating
            ? "Choisis un mot de passe d'au moins 8 caractères. Il chiffre tes données et tes sauvegardes : sans lui, rien ne peut être récupéré."
            : path
              ? path.split("/").pop()
              : hasArchive
                ? "Saisis ton mot de passe pour ouvrir tes données."
                : "Commence un nouveau portefeuille, ou importe une sauvegarde Vestora. Tu viens de la version 0.1 ? Choisis la dernière dans iCloud Drive › Vestora."}
        </p>
        {touchId && !path && (
          <button className="button primary" onClick={() => void run(api.unlockTouchId)} disabled={busy}>
            <Fingerprint size={15} /> Déverrouiller avec Touch ID
          </button>
        )}
        {askPassword && (
          <form onSubmit={submit}>
            <input
              className="field"
              type="password"
              placeholder={passwordLabel}
              aria-label={passwordLabel}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoFocus
            />
            {creating && (
              <input
                className="field"
                type="password"
                placeholder="Confirme le mot de passe"
                aria-label="Confirme le mot de passe"
                value={confirmation}
                onChange={(e) => setConfirmation(e.target.value)}
              />
            )}
            {canTouchId && (
              <label className="check">
                <input type="checkbox" checked={remember} onChange={(e) => setRemember(e.target.checked)} />
                Ouvrir avec Touch ID la prochaine fois
              </label>
            )}
            <button className="button primary" disabled={busy || (creating ? password.length < 8 : !password)}>
              {busy ? "Ouverture…" : creating ? "Créer" : "Ouvrir"}
            </button>
          </form>
        )}
        {error && <p className="error" role="alert">{error}</p>}
        <div className="welcome-actions">
          {!hasArchive && !path && (
            <button
              className={creating ? "button plain" : "button primary"}
              onClick={() => {
                setCreating(!creating);
                setPassword("");
                setConfirmation("");
                setError("");
              }}
              disabled={busy}
            >
              {creating ? "Annuler" : "Créer un portefeuille"}
            </button>
          )}
          <button className={askPassword || !hasArchive ? "button plain" : "button primary"} onClick={choose} disabled={busy}>
            {hasArchive ? "Importer une autre sauvegarde…" : "Choisir une sauvegarde…"}
          </button>
          <button className="button plain" onClick={() => void run(api.openDemo)} disabled={busy}>
            Voir la démonstration
          </button>
        </div>
      </div>
    </div>
  );
}
