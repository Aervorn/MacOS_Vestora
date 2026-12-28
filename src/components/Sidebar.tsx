import {
  Calculator, ChartNoAxesColumn, Layers, Newspaper, Receipt, RefreshCw, Settings, SlidersHorizontal, TrendingUp, Users,
} from "lucide-react";
import { useEffect, useState } from "react";
import { getVersion } from "@tauri-apps/api/app";
import { api } from "../api";
import { Keys } from "aervorn-ui";
import { checkForUpdates, openUpdate, updatesEnabled, useUpdater } from "../updater";

const HOUSEHOLD = [
  ["tax", "Fiscalité", Calculator],
  ["income", "Revenus", Users],
] as const;

export type Screen = "dashboard" | "frise" | "simulator" | "lots" | "sales" | "tax" | "income" | "news" | "settings";

const SCREENS = [
  ["dashboard", "Tableau de bord", ChartNoAxesColumn],
  ["frise", "Frise", TrendingUp],
  ["simulator", "Simulateur", SlidersHorizontal],
  ["news", "Actualités", Newspaper],
] as const;

const TABLES = [
  ["lots", "Lots", Layers],
  ["sales", "Ventes", Receipt],
] as const;

interface Props {
  demo: boolean;
  grants: number;
  lots: number;
  screen: Screen;
  onScreen: (screen: Screen) => void;
}

const count = (n: number, word: string) => `${n} ${word}${n > 1 ? "s" : ""}`;

export default function Sidebar({ demo, grants, lots, screen, onScreen }: Props) {
  const updater = useUpdater();
  const [version, setVersion] = useState("");
  useEffect(() => void getVersion().then(setVersion), []);
  const available = updater.status === "available" || updater.status === "installing";
  const update = updater.status === "installing"
    ? "Installation…"
    : available
    ? `Mise à jour ${updater.version}`
    : updater.status === "checking"
      ? "Recherche…"
      : updater.status === "upToDate"
        ? "Vestora est à jour"
        : updatesEnabled
          ? "Mises à jour"
          : "Version";
  const reveal = () => void api.backupState().then((state) => api.open(state.dataFolder));
  return (
    <nav className="sidebar" aria-label="Sections">
      <div className="titlebar" data-tauri-drag-region />
      <div className="sidebar-list">
      <div className="nav-title">Portefeuille</div>
      {SCREENS.map(([id, label, Icon]) => (
        <button
          key={id}
          className={screen === id ? "nav-item active" : "nav-item"}
          aria-current={screen === id ? "page" : undefined}
          onClick={() => onScreen(id)}
        >
          <Icon size={15} /> {label}
        </button>
      ))}
      <div className="nav-title">Tableaux</div>
      {TABLES.map(([id, label, Icon]) => (
        <button
          key={id}
          className={screen === id ? "nav-item active" : "nav-item"}
          aria-current={screen === id ? "page" : undefined}
          onClick={() => onScreen(id)}
        >
          <Icon size={15} /> {label}
        </button>
      ))}
      <div className="nav-title">Foyer</div>
      {HOUSEHOLD.map(([id, label, Icon]) => (
        <button
          key={id}
          className={screen === id ? "nav-item active" : "nav-item"}
          aria-current={screen === id ? "page" : undefined}
          onClick={() => onScreen(id)}
        >
          <Icon size={15} /> {label}
        </button>
      ))}
      </div>
      <div className="sidebar-foot">
        <button
          className={screen === "settings" ? "nav-item active" : "nav-item"}
          aria-current={screen === "settings" ? "page" : undefined}
          onClick={() => onScreen("settings")}
        >
          <Settings size={15} /> <span>Réglages</span> <Keys combo="⌘," />
        </button>
        <button
          className={available ? "nav-item update" : "nav-item"}
          onClick={() => (available ? openUpdate() : void checkForUpdates("row"))}
          disabled={!updatesEnabled || updater.status === "installing"}
          title={version ? `Version ${version}` : undefined}
        >
          {available ? <i className="update-dot" /> : <RefreshCw size={15} />} <span>{update}</span>
          {!available && <small>{version}</small>}
        </button>
        <button className="foot-summary" onClick={reveal} title={demo ? "Portefeuille et cours fictifs" : "Afficher les données dans le Finder"} disabled={demo}>
          <span className="foot-summary-badge">Ve</span>
          <span className="foot-summary-text">
            <strong>{demo ? "Démonstration" : "Vestora"}</strong>
            <span>{demo ? "Données fictives" : `${count(grants, "attribution")} · ${count(lots, "lot")}`}</span>
          </span>
        </button>
      </div>
    </nav>
  );
}
