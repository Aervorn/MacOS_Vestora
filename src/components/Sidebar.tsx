import { Fragment } from "react";
import {
  Calculator, ChartNoAxesColumn, Layers, Lock, Newspaper, Receipt, SlidersHorizontal, TrendingUp, Users,
} from "lucide-react";

const SOON = [
  { title: "Tableaux", items: [["Lots", Layers], ["Ventes", Receipt]] },
  { title: "Foyer", items: [["Fiscalité", Calculator], ["Revenus", Users], ["Actualités", Newspaper]] },
] as const;

export type Screen = "dashboard" | "simulator";

const SCREENS = [
  ["dashboard", "Tableau de bord", ChartNoAxesColumn],
  ["simulator", "Simulateur", SlidersHorizontal],
] as const;

interface Props {
  demo: boolean;
  screen: Screen;
  onScreen: (screen: Screen) => void;
  onClose: () => void;
}

export default function Sidebar({ demo, screen, onScreen, onClose }: Props) {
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
      {SOON.map((group) => (
        <div key={group.title}>
          <div className="nav-title">{group.title}</div>
          {group.items.map(([label, Icon]) => (
            <div key={label} className="nav-item soon" title="Bientôt">
              <Icon size={15} /> {label}
            </div>
          ))}
        </div>
      ))}
      <div className="sidebar-foot">
        {demo && <div className="demo-note">Démonstration<br />Portefeuille et cours fictifs</div>}
        <button className="nav-item" onClick={onClose}>
          <Lock size={15} /> {demo ? "Quitter la démonstration" : "Verrouiller"}
        </button>
      </div>
    </nav>
  );
}
