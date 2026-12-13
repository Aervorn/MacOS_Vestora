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

export type LotOrder = "old" | "high" | "low" | "manual";

/* Les nombres saisis partent en texte : Rust les lit sans passer par un flottant. */
export interface WorkshopSettings {
  saleDate: string | null;
  quantity: number | null;
  targetNet: string | null;
  priceUsd: string | null;
  eurPerUsd: string | null;
  feesUsd: string | null;
  otherFeesEur: string | null;
  repatriationRate: string | null;
  order: LotOrder;
  manual: Record<string, string>;
}

export interface Workshop {
  date: string;
  year: number;
  available: number;
  quantity: string;
  priceUsd: string;
  marketPriceUsd: string | null;
  eurPerUsd: string;
  marketEurPerUsd: string | null;
  gross: string;
  fees: string;
  incomeTax: string;
  socialCharges: string;
  highIncome: string;
  tax: string;
  net: string;
  fxGain: string;
  received: string;
  acquisitionGain: string;
  capitalGain: string;
  thresholdLeft: string;
  orders: { order: LotOrder; tax: string; net: string }[];
  lots: { id: string; vestDate: string; grant: string; available: string; sold: string; vestValueEur: string }[];
  curve: { quantity: number; net: string; tax: string }[];
  thresholdQuantity: number | null;
  split: { first: string; second: string; net: string; gain: string } | null;
  warnings: string[];
}

export const api = {
  workshop: (settings: WorkshopSettings) => invoke<Workshop | null>("workshop", { settings }),
  status: () => invoke<{ hasArchive: boolean; hasKey: boolean }>("status"),
  importArchive: (path: string, password: string) => invoke<View>("import_archive", { path, password }),
  unlock: (password: string) => invoke<View>("unlock", { password }),
  openDemo: () => invoke<View>("open_demo"),
  refresh: () => invoke<View>("refresh"),
  saveApiKey: (key: string) => invoke<void>("save_api_key", { key }),
  close: () => invoke<void>("close_session"),
};
