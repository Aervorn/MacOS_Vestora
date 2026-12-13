import { useCallback, useEffect, useState, type FormEvent } from "react";
import { confirm, open } from "@tauri-apps/plugin-dialog";
import { getVersion } from "@tauri-apps/api/app";
import { Cloud, Download, Info, KeyRound, Newspaper, PanelTop, Split as SplitIcon, Trash2, TrendingUp } from "lucide-react";
import { api, type BackupState, type Edited, type Preferences, type SettingValue, type View } from "../api";
import { Panel } from "./Household";
import { decimal } from "./Form";
import { useEditor } from "./useEditor";
import * as show from "../format";
import { autoCheck, checkForUpdates, installUpdate, setAutoCheck, updatesEnabled, useUpdater } from "../updater";

interface Props {
  view: View;
  onEdited: (edited: Edited) => void;
  onView: (view: View) => void;
}

const stamp = new Intl.DateTimeFormat("fr-FR", { dateStyle: "long", timeStyle: "short" });
const when = (at: string) => stamp.format(new Date(at));

export default function Settings({ view, onEdited, onView }: Props) {
  const [preferences, setPreferences] = useState<Preferences | null>(null);
  const [version, setVersion] = useState(0);
  const edited = useCallback(
    (result: Edited) => {
      onEdited(result);
      setVersion((v) => v + 1);
    },
    [onEdited],
  );
  const editor = useEditor(edited);
  useEffect(() => {
    api.preferences().then(setPreferences).catch(() => undefined);
  }, [version]);

  const set = (key: string, value: SettingValue) => void editor.run({ kind: "setSetting", key, value });

  return (
    <main className="main">
      <div className="titlebar" data-tauri-drag-region />
      <h1 className="page-title">Réglages</h1>
      {editor.error && <div className="notice" role="alert">{editor.error}</div>}
      {preferences && (
        <div className="panels">
          <Market view={view} preferences={preferences} set={set} onView={onView} />
          <Panel title="Barre des menus" icon={<PanelTop size={15} />}>
            <label className="check">
              <input type="checkbox" checked={preferences.menubarVisible} onChange={(e) => set("menubar.visible", { bool: e.target.checked })} />
              Afficher Vestora dans la barre des menus
            </label>
            <label className="input">
              <span>Contenu</span>
              <select className="field" value={preferences.menubarContent} disabled={!preferences.menubarVisible} onChange={(e) => set("menubar.content", { string: e.target.value })}>
                <option value="price">Le cours</option>
                <option value="value">La valeur de mes actions</option>
                <option value="both">Les deux</option>
              </select>
            </label>
            <p className="hint">Verrouillée ou montants masqués, seul le cours apparaît. Avec l'icône, fermer la fenêtre ne quitte pas l'app.</p>
          </Panel>
          <Panel title="Actualités" icon={<Newspaper size={15} />}>
            <label className="input">
              <span>Ancienneté maximale des articles, en jours (0 : sans limite)</span>
              <input
                key={preferences.newsMaxAgeDays}
                className="field"
                type="number"
                min={0}
                defaultValue={preferences.newsMaxAgeDays}
                onBlur={(e) => {
                  const days = Math.max(0, Math.floor(Number(e.target.value) || 0));
                  if (days !== preferences.newsMaxAgeDays) set("news.maxAgeDays", { int: days });
                }}
              />
            </label>
          </Panel>
          <Splits preferences={preferences} run={editor.run} />
          <Backups demo={view.demo} onView={onView} />
          <Updates />
          <About />
        </div>
      )}
    </main>
  );
}

function Market({ view, preferences, set, onView }: {
  view: View;
  preferences: Preferences;
  set: (key: string, value: SettingValue) => void;
  onView: (view: View) => void;
}) {
  const [symbol, setSymbol] = useState(preferences.symbol);
  const [name, setName] = useState(preferences.name);
  const [key, setKey] = useState("");
  const [status, setStatus] = useState("");

  const stock = (event: FormEvent) => {
    event.preventDefault();
    set("stock.symbol", { string: symbol });
    set("stock.name", { string: name });
  };
  const saveKey = async (event: FormEvent) => {
    event.preventDefault();
    try {
      await api.saveApiKey(key);
      setKey("");
      setStatus("Clé enregistrée dans le trousseau.");
      onView(await api.refresh());
    } catch (e) {
      setStatus(String(e));
    }
  };

  return (
    <Panel title="Données de marché" icon={<TrendingUp size={15} />}>
      <form className="inline-form" onSubmit={stock}>
        <label className="input"><span>Symbole</span><input className="field" value={symbol} onChange={(e) => setSymbol(e.target.value)} /></label>
        <label className="input"><span>Nom</span><input className="field" value={name} onChange={(e) => setName(e.target.value)} /></label>
        <button className="button">Enregistrer</button>
      </form>
      <p className="hint">L'action de tes RSU : son symbole sur une place américaine, cotée en dollars.</p>
      <form className="inline-form" onSubmit={saveKey}>
        <label className="input">
          <span><KeyRound size={11} /> Clé Twelve Data {view.hasKey && "(enregistrée)"}</span>
          <input className="field" type="password" value={key} onChange={(e) => setKey(e.target.value)} placeholder={view.hasKey ? "Remplacer la clé" : "Colle ta clé"} />
        </label>
        <button className="button" disabled={!key.trim() || view.demo}>Enregistrer</button>
      </form>
      {status && <p className="hint">{status}</p>}
      <button className="button plain" onClick={() => void api.open("https://twelvedata.com/register")}>Obtenir une clé gratuite</button>
      <label className="input">
        <span>Actualisation pendant la séance (toutes les heures en dehors)</span>
        <select className="field" value={preferences.refreshMinutes} onChange={(e) => set("market.refreshMinutes", { int: Number(e.target.value) })}>
          {[2, 5, 10, 15, 30].map((m) => <option key={m} value={m}>{m} minutes</option>)}
        </select>
      </label>
      <p className="hint">Sans clé, l'app prend le dernier taux de la BCE.</p>
    </Panel>
  );
}

function Splits({ preferences, run }: { preferences: Preferences; run: ReturnType<typeof useEditor>["run"] }) {
  const [date, setDate] = useState("");
  const [ratio, setRatio] = useState("");
  const [note, setNote] = useState("");

  const add = (event: FormEvent) => {
    event.preventDefault();
    const value = decimal(ratio);
    if (!date || !value) return;
    void run({ kind: "saveSplit", id: null, date, ratio: value, note }, () => {
      setDate("");
      setRatio("");
      setNote("");
    });
  };

  return (
    <Panel title="Opérations sur titres" icon={<SplitIcon size={15} />}>
      {preferences.splits.map((split) => (
        <div key={split.id} className="row">
          <span>
            Split {show.plain(split.ratio)} pour 1
            <div className="small muted">Cotation ajustée à partir du {show.date(split.date)}{split.note && ` · ${split.note}`}</div>
          </span>
          <button
            className="icon-button"
            title="Supprimer"
            onClick={async () => {
              if (await confirm("Supprimer ce split ? Les quantités seront recalculées.", { title: "Vestora", kind: "warning" })) {
                void run({ kind: "deleteSplit", id: split.id });
              }
            }}
          >
            <Trash2 size={14} />
          </button>
        </div>
      ))}
      <form className="inline-form" onSubmit={add}>
        <label className="input"><span>Premier jour de cotation ajustée</span><input className="field" type="date" value={date} onChange={(e) => setDate(e.target.value)} /></label>
        <label className="input"><span>Actions nouvelles pour une</span><input className="field" inputMode="decimal" value={ratio} onChange={(e) => setRatio(e.target.value)} /></label>
        <label className="input"><span>Note</span><input className="field" value={note} onChange={(e) => setNote(e.target.value)} /></label>
        <button className="button" disabled={!date || !decimal(ratio)}>Ajouter</button>
      </form>
      <p className="hint">Inutile si ton broker affiche déjà l'historique ajusté des splits.</p>
    </Panel>
  );
}

function Backups({ demo, onView }: { demo: boolean; onView: (view: View) => void }) {
  const [state, setState] = useState<BackupState | null>(null);
  const [status, setStatus] = useState("");
  const [restoring, setRestoring] = useState<string | null>(null);
  const [password, setPassword] = useState("");

  const reload = useCallback(() => {
    api.backupState().then(setState).catch((e) => setStatus(String(e)));
  }, []);
  useEffect(reload, [reload]);

  const act = async (action: () => Promise<unknown>, done = "") => {
    setStatus("");
    try {
      await action();
      setStatus(done);
      reload();
    } catch (e) {
      setStatus(String(e));
    }
  };

  const change = async () => {
    const path = await open({ directory: true });
    if (path) await act(() => api.setBackupFolder(path));
  };

  const restore = async (event: FormEvent) => {
    event.preventDefault();
    if (!restoring) return;
    const ok = await confirm(
      "Remplacer les données par cette sauvegarde ?\nLes données actuelles sont d'abord copiées dans le dossier « sauvegardes ». Le mot de passe devient celui de la sauvegarde.",
      { title: "Vestora", kind: "warning", okLabel: "Restaurer", cancelLabel: "Annuler" },
    );
    if (!ok) return;
    await act(async () => {
      const { touchId } = await api.status();
      onView(await api.importArchive(restoring, password, touchId));
      setRestoring(null);
      setPassword("");
    }, "Données restaurées.");
  };

  if (!state) return null;
  return (
    <Panel title="Sauvegarde" icon={<Cloud size={15} />}>
      <div className="row">
        <span>{state.icloud ? "iCloud Drive › Vestora" : state.folder}</span>
        <span>
          <button className="button plain" onClick={() => void change()}>Changer…</button>
          {!state.icloud && <button className="button plain" onClick={() => void act(() => api.setBackupFolder(null))}>Revenir à iCloud Drive</button>}
        </span>
      </div>
      <label className="check">
        <input type="checkbox" checked={state.auto} onChange={(e) => void act(() => api.setBackup(e.target.checked))} />
        Sauvegarder chaque jour, si les données ont changé
      </label>
      <p className="hint">
        Même chiffrement et même mot de passe que tes données. 30 sauvegardes sont gardées ; les plus anciennes vont à la corbeille.
      </p>
      <div className="row">
        <span className="small muted">{state.lastAt ? `Dernière : ${when(state.lastAt)}` : "Aucune sauvegarde automatique pour l'instant."}</span>
        <button className="button" disabled={demo} onClick={() => void act(api.backupNow, "Sauvegarde écrite.")}>Sauvegarder maintenant</button>
      </div>
      {state.archives.slice(0, 5).map((archive) => (
        <div key={archive.path} className="row">
          <span>{when(archive.at)}</span>
          <button className="button plain" disabled={demo} onClick={() => { setRestoring(archive.path); setPassword(""); }}>Restaurer…</button>
        </div>
      ))}
      {restoring && (
        <form className="inline-form" onSubmit={restore}>
          <label className="input">
            <span>Mot de passe de la sauvegarde choisie</span>
            <input className="field" type="password" value={password} autoFocus onChange={(e) => setPassword(e.target.value)} />
          </label>
          <button className="button primary" disabled={!password}>Restaurer</button>
          <button type="button" className="button plain" onClick={() => setRestoring(null)}>Annuler</button>
        </form>
      )}
      {status && <p className="hint" role="status">{status}</p>}
      <button className="button plain" onClick={() => void act(() => api.open(state.dataFolder))}>Afficher les données dans le Finder</button>
    </Panel>
  );
}

function Updates() {
  const updater = useUpdater();
  const [auto, setAuto] = useState(autoCheck);
  const busy = updater.status === "checking" || updater.status === "installing";
  return (
    <Panel title="Mises à jour" icon={<Download size={15} />}>
      <label className="check">
        <input
          type="checkbox"
          checked={auto}
          onChange={(e) => {
            setAutoCheck(e.target.checked);
            setAuto(e.target.checked);
          }}
        />
        Chercher automatiquement, une fois par jour
      </label>
      <div className="row">
        <span className="small muted">
          {updater.lastCheck ? `Dernière recherche : ${stamp.format(updater.lastCheck)}` : "Jamais cherché."}
        </span>
        <button className="button" disabled={busy || !updatesEnabled} onClick={() => void checkForUpdates()}>
          {updater.status === "checking" ? "Recherche…" : "Rechercher maintenant"}
        </button>
      </div>
      {updater.status === "upToDate" && <p role="status">Vestora est à jour.</p>}
      {(updater.status === "available" || updater.status === "installing") && (
        <button className="button primary" disabled={busy} onClick={() => void installUpdate()}>
          {busy ? "Installation…" : `Installer la version ${updater.version} et relancer`}
        </button>
      )}
      {updater.error && <p className="error" role="alert">{updater.error}</p>}
      <p className="hint">
        {updatesEnabled ? "Rien ne s'installe sans ton accord." : "Désactivé en développement : seule l'app publiée se met à jour."}
      </p>
    </Panel>
  );
}

function About() {
  const [version, setVersion] = useState("");
  useEffect(() => void getVersion().then(setVersion), []);
  return (
    <Panel title="À propos" icon={<Info size={15} />}>
      <strong>Vestora {version}</strong>
      <p>Le suivi de tes RSU sur macOS : attributions, vestings et ventes, et ce qu'une vente coûterait en impôts en France.</p>
      <p className="muted">Créé par Aervorn, avec l'aide de Claude.</p>
      <p className="hint">Cours : Twelve Data. Taux de change : Frankfurter (BCE). Simulations indicatives : pas un conseil fiscal ni financier.</p>
      <button className="button plain" onClick={() => void api.open("https://github.com/Aervorn/MacOS_Vestora")}>Code source sur GitHub</button>
    </Panel>
  );
}
