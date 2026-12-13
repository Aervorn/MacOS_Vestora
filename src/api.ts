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

export interface LotRow {
  id: string;
  date: string;
  quantity: string;
  currentQuantity: string | null;
  remaining: string | null;
  fmvUsd: string | null;
  eurPerUsd: string | null;
  shareValueEur: string | null;
  remainingValueEur: string | null;
  status: "sold" | "upcoming" | "holding" | "sellable";
  sellableFrom: string;
  hasSales: boolean;
}

export interface GrantRow {
  id: string;
  date: string;
  number: string;
  shares: string;
  note: string;
  lotsTotal: string;
  mismatch: boolean;
  hasSales: boolean;
  breakdown: Breakdown | null;
  lots: LotRow[];
}

export interface Breakdown {
  dominant: LotRow["status"];
  parts: { status: LotRow["status"]; shares: string; ratio: string; value_eur: string | null }[];
}

export interface SaleRow {
  id: string;
  date: string;
  priceUsd: string;
  eurPerUsd: string;
  feesUsd: string;
  otherFeesEur: string;
  note: string;
  broker: string;
  repatriationRate: string | null;
  repatriationDate: string | null;
  quantity: string;
  grossEur: string | null;
  fxGainEur: string | null;
  parts: { number: string; date: string; quantity: string; lots: number }[];
  lines: { lotId: string; vestDate: string; grant: string; quantity: string }[];
}

export interface Registers {
  grants: GrantRow[];
  sales: SaleRow[];
}

export interface Candidate {
  lotId: string;
  vestDate: string;
  grant: string;
  available: string;
  missingData: boolean;
}

export type Change =
  | { kind: "saveGrant"; id: string | null; date: string; number: string; shares: string; note: string }
  | { kind: "deleteGrant"; id: string }
  | { kind: "saveLot"; grantId: string; id: string | null; date: string; quantity: string; fmvUsd: string | null; eurPerUsd: string | null }
  | { kind: "deleteLot"; id: string }
  | { kind: "addSchedule"; grantId: string; total: string; firstDate: string; firstPercent: string; quarters: number }
  | { kind: "vestEntry"; date: string; fmvUsd: string | null; amountUsd: string | null; quantity: string | null; eurPerUsd: string; fromEcb: boolean }
  | {
      kind: "saveSale"; id: string | null; date: string; priceUsd: string; eurPerUsd: string; feesUsd: string;
      otherFeesEur: string; note: string; broker: string; repatriationRate: string | null;
      repatriationDate: string | null; quantities: Record<string, string>;
    }
  | { kind: "deleteSale"; id: string };

export interface Edited {
  view: View;
  registers: Registers;
}

export interface CalendarPreview {
  grants: { date: string; number: string; shares: string; lots: number; mismatch: boolean; existing: boolean }[];
  sales: { date: string; quantity: string; lots: number }[];
  lotCount: number;
  pricedCount: number;
  warnings: string[];
  canImport: boolean;
}

export interface ImportReport {
  grantsCreated: number;
  lotsCreated: number;
  salesCreated: number;
  skippedGrants: string[];
  skippedSales: string[];
  unmatchedSaleLines: number;
}

export interface PricePreview {
  rows: { date: string; lots: number; current: string[]; price: string; changes: number }[];
  changes: number;
  warnings: string[];
}

export type Reference = "delivery" | "close" | "previousClose" | "open" | "midpoint" | "nextClose";
export type Scope = "price" | "rate" | "both";

export interface VerificationOptions {
  reference: Reference;
  priceTolerance: string;
  rateTolerance: string;
}

export interface Check {
  date: string;
  operationDate: string;
  lotCount: number;
  grants: string[];
  inconsistent: boolean;
  price: string | null;
  referencePrice: string | null;
  priceGap: string | null;
  priceOut: boolean;
  closeOffset: number | null;
  rate: string | null;
  referenceRate: string | null;
  rateGap: string | null;
  rateOut: boolean;
  canReplacePrice: boolean;
  canReplaceRate: boolean;
}

export interface Verification {
  checks: Check[];
  matches: [Reference, number][];
  comparable: number;
}

export interface Imported<T> {
  report: T;
  edited: Edited;
}

export const api = {
  previewCalendar: (path: string) => invoke<CalendarPreview>("preview_calendar", { path }),
  importCalendar: (path: string) => invoke<Imported<ImportReport>>("import_calendar", { path }),
  previewPrices: (path: string) => invoke<PricePreview>("preview_prices", { path }),
  importPrices: (path: string) => invoke<Imported<number>>("import_prices", { path }),
  loadReferences: () => invoke<string[]>("load_references"),
  verification: (options: VerificationOptions) => invoke<Verification>("verification", { options }),
  replaceReferences: (options: VerificationOptions, dates: string[], scope: Scope) =>
    invoke<Imported<number>>("replace_references", { options, dates, scope }),
  workshop: (settings: WorkshopSettings) => invoke<Workshop | null>("workshop", { settings }),
  status: () => invoke<{ hasArchive: boolean; hasKey: boolean; canTouchId: boolean; touchId: boolean }>("status"),
  importArchive: (path: string, password: string, touchId: boolean) =>
    invoke<View>("import_archive", { path, password, touchId }),
  unlock: (password: string, touchId: boolean) => invoke<View>("unlock", { password, touchId }),
  unlockTouchId: () => invoke<View>("unlock_touch_id"),
  registers: () => invoke<Registers>("registers"),
  edit: (change: Change) => invoke<Edited>("edit", { change }),
  candidates: (date: string, editing: string | null) => invoke<Candidate[]>("candidates", { date, editing }),
  allocate: (total: string, date: string, editing: string | null) =>
    invoke<Record<string, string>>("allocate", { total, date, editing }),
  ecbRate: (date: string) => invoke<string>("ecb_rate", { date }),
  exportArchive: (path: string) => invoke<void>("export_archive", { path }),
  openDemo: () => invoke<View>("open_demo"),
  refresh: () => invoke<View>("refresh"),
  saveApiKey: (key: string) => invoke<void>("save_api_key", { key }),
  close: () => invoke<void>("close_session"),
};
