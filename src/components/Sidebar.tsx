import { Fragment } from "react";
import {
  Calculator, ChartNoAxesColumn, HardDriveDownload, Layers, Lock, Newspaper, Receipt, SlidersHorizontal, TrendingUp, Users,
} from "lucide-react";

const HOUSEHOLD = [
  ["tax", "Fiscalité", Calculator],
  ["income", "Revenus", Users],
] as const;

export type Screen = "dashboard" | "simulator" | "lots" | "sales" | "tax" | "income";

const SCREENS = [
  ["dashboard", "Tableau de bord", ChartNoAxesColumn],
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
  return (
    <nav className="sidebar" aria-label="Sections">
      <div className="titlebar" data-tauri-drag-region />
      <div className="app-name">Vestora</div>
      {SCREENS.map(([id, label, Icon]) => (
        <Fragment key={id}>
          <button
            className={screen === id ? "nav-item active" : "nav-item"}
            aria-current={screen === id ? "page" : undefined}
            onClick={() => onScreen(id)}
          >
            <Icon size={15} /> {label}
          </button>
          {/* La frise en plein écran viendra entre les deux, comme sur la maquette. */}
          {id === "dashboard" && (
            <div className="nav-item soon" title="Bientôt">
              <TrendingUp size={15} /> Frise
            </div>
          )}
        </Fragment>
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
      <div className="nav-item soon" title="Bientôt">
        <Newspaper size={15} /> Actualités
      </div>
      <div className="sidebar-foot">
        {demo && <div className="demo-note">Démonstration<br />Portefeuille et cours fictifs</div>}
        {!demo && (
          <button className="nav-item" onClick={onExport} title="Exporter une sauvegarde chiffrée">
            <HardDriveDownload size={15} /> Exporter…
          </button>
        )}
        <button className="nav-item" onClick={onClose}>
          <Lock size={15} /> {demo ? "Quitter la démonstration" : "Verrouiller"}
        </button>
      </div>
    </nav>
  );
}
