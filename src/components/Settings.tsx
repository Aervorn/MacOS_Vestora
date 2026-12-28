import { useCallback, useEffect, useState, type CSSProperties, type FormEvent, type ReactNode } from "react";
import { confirm, open } from "@tauri-apps/plugin-dialog";
import { getVersion } from "@tauri-apps/api/app";
import { Cloud, Download, Newspaper, PanelTop, Pencil, Settings2, Split as SplitIcon, Trash2, TrendingUp, type LucideIcon } from "lucide-react";
import { api, type BackupState, type Edited, type Preferences, type SettingValue, type View } from "../api";
import { AGES } from "./News";
import { applyFont, applyTheme, savedFont, savedTheme, THEMES, type ThemeChoice } from "../preferences";
import { applyAppearance, savedAppearance, type Appearance } from "../appearance";
import { decimal } from "./Form";
import Segmented from "./Segmented";
import { useEditor } from "./useEditor";
import * as show from "../format";
import { autoCheck, checkForUpdates, openUpdate, setAutoCheck, updatesEnabled, useUpdater } from "../updater";
import { errorText } from "aervorn-ui";

interface Props {
  view: View;
  onEdited: (edited: Edited) => void;
  onView: (view: View) => void;
}

const stamp = new Intl.DateTimeFormat("fr-FR", { dateStyle: "long", timeStyle: "short" });
/* Plus court, pour tenir à côté d'un bouton. */
const shortStamp = new Intl.DateTimeFormat("fr-FR", { dateStyle: "short", timeStyle: "short" });
const when = (at: string) => stamp.format(new Date(at));

/** Un groupe de réglages : une carte dont l'icône du titre prend la teinte, comme dans Nuvora et Glypho. */
function Panel({ title, icon: Icon, tint, children }: { title: string; icon: LucideIcon; tint: string; children: ReactNode }) {
  return (
    <section className="setting-panel" style={{ "--tint": `var(--${tint})` } as CSSProperties}>
      <h2><Icon size={17} strokeWidth={1.9} /> {title}</h2>
      {children}
    </section>
  );
}

/** Sous-groupe : petit titre en capitales, réglages, explication. */
function Group({ title, footer, children }: { title?: string; footer?: ReactNode; children: ReactNode }) {
  return (
    <div className="setting-group">
      {title && <div className="setting-title">{title}</div>}
      {children}
      {footer && <p className="setting-footer">{footer}</p>}
    </div>
  );
}

/** Une ligne : libellé à gauche, réglage à droite. */
function Row({ label, children }: { label: ReactNode; children: ReactNode }) {
  return (
    <div className="setting-row">
      <span>{label}</span>
      {children}
    </div>
  );
}

function Toggle({ label, checked, disabled, onChange }: { label: string; checked: boolean; disabled?: boolean; onChange: (on: boolean) => void }) {
  return (
    <label className="setting-row">
      <span>{label}</span>
      <input type="checkbox" role="switch" className="switch" checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />
    </label>
  );
}

export default function Settings({ view, onEdited, onView }: Props) {
  const [preferences, setPreferences] = useState<Preferences | null>(null);
  const [version, setVersion] = useState(0);
  /* Augmente après une restauration : les formulaires repartent des données restaurées. */
  const [restored, setRestored] = useState(0);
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
  const onRestored = async (next: View) => {
    onView(next);
    setPreferences(await api.preferences());
    setRestored((n) => n + 1);
  };

  return (
    <main className="main settings-main">
      {editor.error && <div className="notice" role="alert">{editor.error}</div>}
      {preferences && (
        <div className="settings">
          <div className="settings-column">
            <General demo={view.demo} />
            <Market key={`market-${restored}`} view={view} preferences={preferences} set={set} onView={onView} />
          </div>
          <div className="settings-column">
            <Backups demo={view.demo} onRestored={onRestored} />
            <Updates />
          </div>
          <div className="settings-column">
            <Panel title="Barre des menus" icon={PanelTop} tint="sold">
              <Group footer="Verrouillée ou montants masqués, seul le cours apparaît. Avec l'icône, fermer la fenêtre ne quitte pas l'app.">
                <Toggle label="Afficher Vestora dans la barre des menus" checked={preferences.menubarVisible} onChange={(on) => set("menubar.visible", { bool: on })} />
                <Row label="Contenu">
                  <select className="field" value={preferences.menubarContent} disabled={!preferences.menubarVisible} onChange={(e) => set("menubar.content", { string: e.target.value })}>
                    <option value="price">Le cours</option>
                    <option value="value">La valeur de mes actions</option>
                    <option value="both">Les deux</option>
                  </select>
                </Row>
              </Group>
            </Panel>
            <Panel title="Actualités" icon={Newspaper} tint="owned">
              <Group footer="Les articles plus anciens ne sont pas affichés.">
                <Row label="Ancienneté maximale des articles">
                  <select className="field" value={preferences.newsMaxAgeDays} onChange={(e) => set("news.maxAgeDays", { int: Number(e.target.value) })}>
                    {AGES.map(([days, label]) => <option key={days} value={days}>{label}</option>)}
                  </select>
                </Row>
              </Group>
            </Panel>
            <Splits key={`splits-${restored}`} preferences={preferences} run={editor.run} />
          </div>
        </div>
      )}
    </main>
  );
}

const APPEARANCES = [["system", "Système"], ["light", "Clair"], ["dark", "Sombre"]] as const;

const THEME_LABELS: Record<ThemeChoice, string> = {
  system: "Couleur de macOS",
  aurora: "Aurore",
  ocean: "Océan",
  forest: "Forêt",
  sunset: "Crépuscule",
  rose: "Rose",
  graphite: "Graphite",
};

function General({ demo }: { demo: boolean }) {
  const [appearance, setAppearance] = useState<Appearance>(savedAppearance);
  const [theme, setTheme] = useState<ThemeChoice>(savedTheme);
  const [font, setFont] = useState(savedFont);
  const [fonts, setFonts] = useState<string[]>([]);
  useEffect(() => {
    api.fontFamilies().then(setFonts).catch(() => setFonts([]));
  }, []);
  const [access, setAccess] = useState({ canTouchId: false, touchId: false });
  const [asking, setAsking] = useState(false);
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");

  const reload = useCallback(() => {
    api.status().then(setAccess).catch(() => undefined);
  }, []);
  useEffect(reload, [reload]);

  const apply = async (value: string | null) => {
    setError("");
    try {
      await api.setTouchId(value);
      setAsking(false);
      setPassword("");
      reload();
    } catch (e) {
      setError(errorText(e));
    }
  };

  return (
    <Panel title="Apparence et sécurité" icon={Settings2} tint="sold">
      <Group title="Apparence">
        <Row label="Mode">
          <Segmented<Appearance>
            label="Apparence"
            value={appearance}
            options={APPEARANCES}
            onChange={(next) => {
              setAppearance(next);
              applyAppearance(next);
            }}
          />
        </Row>
        <Row label="Couleur">
          <select
            className="field"
            value={theme}
            onChange={(e) => {
              const next = e.target.value as ThemeChoice;
              setTheme(next);
              applyTheme(next);
            }}
          >
            {THEMES.map((id) => (
              <option key={id} value={id}>
                {THEME_LABELS[id]}
              </option>
            ))}
          </select>
        </Row>
        <Row label="Police de l'interface">
          <select
            className="field font-input"
            value={font}
            onChange={(e) => {
              setFont(e.target.value);
              applyFont(e.target.value);
            }}
          >
            <option value="">Police de macOS</option>
            {(font && !fonts.includes(font) ? [font, ...fonts] : fonts).map((f) => (
              <option key={f} value={f}>{f}</option>
            ))}
          </select>
        </Row>
        <p className="font-preview">Portez ce vieux whisky au juge blond qui fume.</p>
      </Group>
      <Group title="Verrouillage" footer="Vestora se verrouille quand l'écran se verrouille ou que le Mac se met en veille. Le mot de passe reste toujours accepté.">
        {access.canTouchId ? (
          <Toggle
            label="Déverrouiller avec Touch ID"
            checked={access.touchId || asking}
            disabled={demo}
            onChange={(on) => {
              if (on) setAsking(true);
              else if (access.touchId) void apply(null);
              else setAsking(false);
            }}
          />
        ) : (
          <p className="setting-footer">Touch ID n'est pas disponible ici.</p>
        )}
        {asking && (
          <form
            className="inline-form"
            onSubmit={(e) => {
              e.preventDefault();
              void apply(password);
            }}
          >
            <label className="input"><span>Mot de passe de Vestora</span><input className="field" type="password" autoFocus value={password} onChange={(e) => setPassword(e.target.value)} /></label>
            <button className="button primary" disabled={!password}>Activer</button>
          </form>
        )}
        {error && <p className="error" role="alert">{error}</p>}
      </Group>
    </Panel>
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
  const [busy, setBusy] = useState(false);

  const stock = (event: FormEvent) => {
    event.preventDefault();
    set("stock.symbol", { string: symbol });
    set("stock.name", { string: name });
  };
  const read = async () => {
    setBusy(true);
    try {
      onView(await api.refresh());
    } catch (e) {
      setStatus(errorText(e));
    } finally {
      setBusy(false);
    }
  };
  const saveKey = async (event: FormEvent) => {
    event.preventDefault();
    try {
      await api.saveApiKey(key);
      setKey("");
      setStatus("Clé enregistrée dans le trousseau.");
      await read();
    } catch (e) {
      setStatus(errorText(e));
    }
  };

  return (
    <Panel title="Données de marché" icon={TrendingUp} tint="sellable">
      <Group title="Action suivie" footer="Le symbole, sur une place américaine et cotée en dollars, sert à lire le cours ; le nom, à chercher les actualités.">
        <form className="inline-form" onSubmit={stock}>
          <label className="input short"><span>Symbole</span><input className="field" value={symbol} onChange={(e) => setSymbol(e.target.value)} /></label>
          <label className="input"><span>Nom</span><input className="field" value={name} onChange={(e) => setName(e.target.value)} /></label>
          <button className="button" disabled={symbol === preferences.symbol && name === preferences.name}>Enregistrer</button>
        </form>
      </Group>
      <Group title="Clé Twelve Data" footer="Elle sert à lire le cours et le taux €/$ en direct, et reste dans le trousseau de macOS. Sans clé, Vestora prend le dernier taux de la BCE.">
        <form className="inline-form" onSubmit={saveKey}>
          <label className="input">
            <span>{view.hasKey ? "Une clé est enregistrée" : "Aucune clé enregistrée"}</span>
            <input className="field" type="password" value={key} onChange={(e) => setKey(e.target.value)} placeholder={view.hasKey ? "Remplacer la clé" : "Colle ta clé"} />
          </label>
          <button className="button" disabled={!key.trim() || view.demo}>Enregistrer</button>
        </form>
        <button className="button link" onClick={() => void api.open("https://twelvedata.com/register")}>Créer une clé gratuite sur twelvedata.com</button>
      </Group>
      <Group title="Actualisation" footer="Toutes les heures en dehors de la séance. Chaque lecture consomme 2 des 800 crédits gratuits du jour.">
        <Row label="Pendant la séance">
          <select className="field" value={preferences.refreshMinutes} onChange={(e) => set("market.refreshMinutes", { int: Number(e.target.value) })}>
            {[2, 5, 10, 15, 30].map((m) => <option key={m} value={m}>Toutes les {m} minutes</option>)}
          </select>
        </Row>
        <Row label={`Dernier cours : ${view.dashboard.priceUsd ? show.usd(view.dashboard.priceUsd) : "aucun"}`}>
          <button className="button" disabled={busy || view.demo} onClick={() => void read()}>{busy ? "Lecture…" : "Actualiser"}</button>
        </Row>
        {status && <p className="setting-footer" role="status">{status}</p>}
      </Group>
    </Panel>
  );
}

function Splits({ preferences, run }: { preferences: Preferences; run: ReturnType<typeof useEditor>["run"] }) {
  const [date, setDate] = useState("");
  const [ratio, setRatio] = useState("");
  const [note, setNote] = useState("");
  const [editing, setEditing] = useState<string | null>(null);

  const reset = () => {
    setEditing(null);
    setDate("");
    setRatio("");
    setNote("");
  };
  const add = (event: FormEvent) => {
    event.preventDefault();
    const value = decimal(ratio);
    if (!date || !value) return;
    void run({ kind: "saveSplit", id: editing, date, ratio: value, note }, reset);
  };

  return (
    <Panel title="Opérations sur titres" icon={SplitIcon} tint="holding">
      {preferences.splits.length === 0 && <p className="setting-footer">Aucun split enregistré.</p>}
      {preferences.splits.map((split) => (
        <div key={split.id} className="row">
          <span>
            Split {show.plain(split.ratio)} pour 1
            <div className="small muted">Cotation ajustée à partir du {show.date(split.date)}{split.note && ` · ${split.note}`}</div>
          </span>
          <span>
          <button
            className="icon-button"
            title="Modifier"
            onClick={() => {
              setEditing(split.id);
              setDate(split.date);
              setRatio(split.ratio);
              setNote(split.note);
            }}
          >
            <Pencil size={14} />
          </button>
          <button
            className="icon-button"
            title="Supprimer"
            onClick={async () => {
              if (await confirm("Supprimer ce split ? Les quantités seront recalculées.", { title: "Vestora", kind: "warning", okLabel: "Supprimer", cancelLabel: "Annuler" })) {
                void run({ kind: "deleteSplit", id: split.id });
              }
            }}
          >
            <Trash2 size={14} />
          </button>
          </span>
        </div>
      ))}
      <form className="inline-form" onSubmit={add}>
        <label className="input"><span>Premier jour de cotation ajustée</span><input className="field" type="date" value={date} onChange={(e) => setDate(e.target.value)} /></label>
        <label className="input"><span>Actions nouvelles pour une</span><input className="field" inputMode="decimal" value={ratio} onChange={(e) => setRatio(e.target.value)} /></label>
        <label className="input"><span>Note</span><input className="field" value={note} onChange={(e) => setNote(e.target.value)} /></label>
        <button className="button" disabled={!date || !decimal(ratio)}>{editing ? "Enregistrer" : "Ajouter"}</button>
        {editing && <button type="button" className="button plain" onClick={reset}>Annuler</button>}
      </form>
      <p className="setting-footer">Inutile si ton broker affiche déjà l'historique ajusté des splits.</p>
    </Panel>
  );
}

function Backups({ demo, onRestored }: { demo: boolean; onRestored: (view: View) => Promise<void> }) {
  const [state, setState] = useState<BackupState | null>(null);
  const [status, setStatus] = useState("");
  const [restoring, setRestoring] = useState<string | null>(null);
  const [password, setPassword] = useState("");

  const reload = useCallback(() => {
    api.backupState().then(setState).catch((e) => setStatus(errorText(e)));
  }, []);
  useEffect(reload, [reload]);

  const act = async (action: () => Promise<unknown>, done = "") => {
    setStatus("");
    try {
      await action();
      setStatus(done);
      reload();
    } catch (e) {
      setStatus(errorText(e));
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
      await onRestored(await api.importArchive(restoring, password, touchId));
      setRestoring(null);
      setPassword("");
    }, "Données restaurées.");
  };

  if (!state) return null;
  return (
    <Panel title="Sauvegarde" icon={Cloud} tint="owned">
      <Group title="Automatique" footer="Même chiffrement et même mot de passe que tes données. 30 sauvegardes sont gardées ; les plus anciennes vont à la corbeille.">
      <div className="row">
        <span>{state.icloud ? "iCloud Drive › Vestora" : state.folder}</span>
        <span>
          <button className="button plain" onClick={() => void change()}>Changer…</button>
          {!state.icloud && <button className="button plain" onClick={() => void act(() => api.setBackupFolder(null))}>Revenir à iCloud Drive</button>}
        </span>
      </div>
      <Toggle label="Sauvegarder chaque jour, si les données ont changé" checked={state.auto} onChange={(on) => void act(() => api.setBackup(on))} />
      <div className="row">
        <span className="small muted">{state.lastAt ? `Dernière : ${when(state.lastAt)}` : "Aucune sauvegarde automatique pour l'instant."}</span>
        <button className="button" disabled={demo} onClick={() => void act(api.backupNow, "Sauvegarde écrite.")}>Sauvegarder maintenant</button>
      </div>
      </Group>
      {state.archives.length > 0 && <div className="setting-title">Dernières sauvegardes</div>}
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
      <Group title="Données sur ce Mac">
        <p className="setting-path">{state.dataFolder.replace(/^\/Users\/[^/]+/, "~")}</p>
        <button className="button" onClick={() => void act(() => api.open(state.dataFolder))}>Afficher dans le Finder</button>
      </Group>
    </Panel>
  );
}

function Updates() {
  const updater = useUpdater();
  const [auto, setAuto] = useState(autoCheck);
  const [installed, setInstalled] = useState("");
  useEffect(() => void getVersion().then(setInstalled), []);
  const busy = updater.status === "checking" || updater.status === "installing";
  return (
    <Panel title="Mises à jour" icon={Download} tint="sellable">
      <Group footer={updatesEnabled ? "Rien ne s'installe sans ton accord." : "Désactivées en développement : seule l'app publiée se met à jour."}>
        <Row label="Version installée"><span className="muted">{installed}</span></Row>
        <Toggle
          label="Chercher automatiquement, une fois par jour"
          checked={auto}
          onChange={(on) => {
            setAutoCheck(on);
            setAuto(on);
          }}
        />
        <Row label={<span className="muted">{updater.lastCheck ? `Dernière recherche : ${shortStamp.format(updater.lastCheck)}` : "Jamais cherché."}</span>}>
          {updater.status === "available" ? (
            <button className="button primary" onClick={openUpdate}>Voir la {updater.version}</button>
          ) : (
            <button className="button" disabled={busy || !updatesEnabled} onClick={() => void checkForUpdates("request")}>
              {updater.status === "checking" ? "Recherche…" : updater.status === "installing" ? "Installation…" : "Rechercher maintenant"}
            </button>
          )}
        </Row>
      </Group>
    </Panel>
  );
}
