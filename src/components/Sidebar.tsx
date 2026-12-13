import {
  Calculator, ChartNoAxesColumn, Layers, Lock, Newspaper, Receipt, SlidersHorizontal, TrendingUp, Users,
} from "lucide-react";

const SOON = [
  { title: null, items: [["Frise", TrendingUp], ["Simulateur", SlidersHorizontal]] },
  { title: "Tableaux", items: [["Lots", Layers], ["Ventes", Receipt]] },
  { title: "Foyer", items: [["Fiscalité", Calculator], ["Revenus", Users], ["Actualités", Newspaper]] },
] as const;

export default function Sidebar({ demo, onClose }: { demo: boolean; onClose: () => void }) {
  return (
    <nav className="sidebar" aria-label="Sections">
      <div className="titlebar" data-tauri-drag-region />
      <div className="app-name">Vestora</div>
      <div className="nav-item active" aria-current="page">
        <ChartNoAxesColumn size={15} /> Tableau de bord
      </div>
      {SOON.map((group) => (
        <div key={group.title ?? "vues"}>
          {group.title && <div className="nav-title">{group.title}</div>}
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
