import {
  Calculator, ChartNoAxesColumn, HardDriveDownload, Layers, Lock, Newspaper, Receipt, Settings, SlidersHorizontal, TrendingUp, Users,
} from "lucide-react";
import { useUpdater } from "../updater";

const HOUSEHOLD = [
  ["tax", "Fiscalité", Calculator],
  ["income", "Revenus", Users],
  ["news", "Actualités", Newspaper],
] as const;

export type Screen = "dashboard" | "frise" | "simulator" | "lots" | "sales" | "tax" | "income" | "news" | "settings";

const SCREENS = [
  ["dashboard", "Tableau de bord", ChartNoAxesColumn],
  ["frise", "Frise", TrendingUp],
  ["simulator", "Simulateur", SlidersHorizontal],
] as const;

const TABLES = [
  ["lots", "Lots", Layers],
  ["sales", "Ventes", Receipt],
] as const;

interface Props {
  demo: boolean;
  screen: Screen;
  onScreen: (screen: Screen) => void;
  onClose: () => void;
  onExport: () => void;
}

export default function Sidebar({ demo, screen, onScreen, onClose, onExport }: Props) {
  const updater = useUpdater();
  return (
    <nav className="sidebar" aria-label="Sections">
      <div className="titlebar" data-tauri-drag-region />
      <div className="app-name">Vestora</div>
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
      <div className="sidebar-foot">
        {updater.status === "available" && (
          <button className="button primary" onClick={() => onScreen("settings")}>Version {updater.version} disponible</button>
        )}
        {demo && <div className="demo-note">Démonstration<br />Portefeuille et cours fictifs</div>}
        {!demo && (
          <button className="nav-item" onClick={onExport} title="Exporter une sauvegarde chiffrée">
            <HardDriveDownload size={15} /> Exporter…
          </button>
        )}
        <button
          className={screen === "settings" ? "nav-item active" : "nav-item"}
          aria-current={screen === "settings" ? "page" : undefined}
          onClick={() => onScreen("settings")}
        >
          <Settings size={15} /> Réglages
        </button>
        <button className="nav-item" onClick={onClose}>
          <Lock size={15} /> {demo ? "Quitter la démonstration" : "Verrouiller"}
        </button>
      </div>
    </nav>
  );
}
