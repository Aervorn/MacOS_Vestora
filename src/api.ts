import { invoke } from "@tauri-apps/api/core";

/* Les montants arrivent en texte, déjà calculés en Rust : l'interface ne fait que les mettre en forme. */

export interface Figures {
  totalEur: string | null;
  totalShares: string;
  soldEur: string;
  soldShares: string;
  ownedEur: string | null;
  ownedShares: string;
  sinceVestRatio: string | null;
  sellableEur: string | null;
  sellableShares: string;
  holdingEur: string | null;
  holdingShares: string;
  upcomingEur: string | null;
  upcomingShares: string;
}

export interface Grant {
  number: string;
  date: string;
  valueEur: string | null;
  sold: string;
  sellable: string;
  holding: string;
  upcoming: string;
}

export interface SaleYear {
  year: number;
  netEur: string | null;
  taxEur: string | null;
  sales: { date: string; shares: string; priceUsd: string | null; grossEur: string | null }[];
}

export interface TimelineEvent {
  date: string;
  kind: "vest" | "becomesSellable" | "sale";
  shares: string;
  grants: string[];
  valueEur: string | null;
  locked: boolean;
}

export interface ChartPoint {
  date: string;
  close: string;
}

export interface Dashboard {
  today: string;
  symbol: string | null;
  company: string | null;
  priceUsd: string | null;
  changeRatio: string | null;
  shareEur: string | null;
  usdPerEur: string | null;
  figures: Figures;
  grants: Grant[];
  saleYears: SaleYear[];
  timeline: TimelineEvent[];
  history: ChartPoint[];
  vests: ChartPoint[];
  warnings: string[];
}

export interface View {
  dashboard: Dashboard;
  demo: boolean;
  hasKey: boolean;
  errors: string[];
}

export const api = {
  status: () => invoke<{ hasArchive: boolean; hasKey: boolean }>("status"),
  importArchive: (path: string, password: string) => invoke<View>("import_archive", { path, password }),
  unlock: (password: string) => invoke<View>("unlock", { password }),
  openDemo: () => invoke<View>("open_demo"),
  refresh: () => invoke<View>("refresh"),
  saveApiKey: (key: string) => invoke<void>("save_api_key", { key }),
  close: () => invoke<void>("close_session"),
};
