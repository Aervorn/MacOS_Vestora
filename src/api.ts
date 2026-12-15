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
  lots: number;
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

export type SettingValue = { bool: boolean } | { int: number } | { string: string };

export type Change =
  | { kind: "setSetting"; key: string; value: SettingValue }
  | { kind: "saveSplit"; id: string | null; date: string; ratio: string; note: string }
  | { kind: "deleteSplit"; id: string }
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
  | { kind: "deleteSale"; id: string }
  | { kind: "setProfile"; year: number; field: ProfileField; value: string | null }
  | { kind: "saveBox"; year: number; code: string; amount: string; customKind: string | null; note: string }
  | { kind: "deleteBox"; year: number; code: string }
  | {
      kind: "applyDeclaration"; year: number; boxes: DeclarationBox[]; advanceReceived: string | null;
      children: number | null; replace: boolean;
    }
  | { kind: "applyNotice"; year: number; notice: Notice }
  | { kind: "saveRules"; year: number; rules: RulesInput; today: string };

export type ProfileField =
  | "parts" | "isCouple" | "children" | "advanceReceived" | "priorReferenceIncome1" | "priorReferenceIncome2"
  | "carriedLosses" | "netTaxableIncome" | "taxReductions" | "taxCredits" | "withholdingPaid"
  | "priorIncome1" | "priorIncome2" | "priorIncome3";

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
  fontFamilies: () => invoke<string[]>("font_families"),
  previewCalendar: (path: string) => invoke<CalendarPreview>("preview_calendar", { path }),
  importCalendar: (path: string) => invoke<Imported<ImportReport>>("import_calendar", { path }),
  previewPrices: (path: string) => invoke<PricePreview>("preview_prices", { path }),
  importPrices: (path: string) => invoke<Imported<number>>("import_prices", { path }),
  loadReferences: () => invoke<string[]>("load_references"),
  verification: (options: VerificationOptions) => invoke<Verification>("verification", { options }),
  replaceReferences: (options: VerificationOptions, dates: string[], scope: Scope) =>
    invoke<Imported<number>>("replace_references", { options, dates, scope }),
  intraday: (range: "1d" | "1w") => invoke<ChartPoint[]>("intraday", { range }),
  setTouchId: (password: string | null) => invoke<void>("set_touch_id", { password }),
  workshop: (settings: WorkshopSettings) => invoke<Workshop | null>("workshop", { settings }),
  status: () => invoke<{ hasArchive: boolean; hasKey: boolean; canTouchId: boolean; touchId: boolean }>("status"),
  importArchive: (path: string, password: string, touchId: boolean) =>
    invoke<View>("import_archive", { path, password, touchId }),
  unlock: (password: string, touchId: boolean) => invoke<View>("unlock", { password, touchId }),
  createPortfolio: (password: string, touchId: boolean) => invoke<View>("create_portfolio", { password, touchId }),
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
  frise: () => invoke<FriseData | null>("frise_screen"),
  preferences: () => invoke<Preferences>("preferences"),
  news: (force: boolean) => invoke<NewsData>("news", { force }),
  setMasked: (masked: boolean) => invoke<void>("set_masked", { masked }),
  open: (target: string) => invoke<void>("open_external", { target }),
  backupState: () => invoke<BackupState>("backup_state"),
  setBackup: (auto: boolean) => invoke<void>("set_backup", { auto }),
  setBackupFolder: (path: string | null) => invoke<void>("set_backup_folder", { path }),
  backupNow: () => invoke<void>("backup_now"),
};

/* Revenus du foyer et fiscalité. */

export interface BoxRow {
  code: string;
  label: string;
  kindLabel: string | null;
  amount: string;
}

export interface IncomeScreen {
  year: number;
  years: number[];
  household: {
    parts: string;
    isCouple: boolean;
    children: number;
    advanceReceived: string;
    priorReferenceIncome1: string | null;
    priorReferenceIncome2: string | null;
    estimate1: string | null;
    estimate2: string | null;
  };
  summary: {
    salary1Gross: string | null;
    salary1Deduction: string;
    salary2Gross: string | null;
    salary2Deduction: string;
    otherIncome: string | null;
    deductions: string | null;
    netTaxableIncome: string;
    flatIncome: string | null;
    socialBase: string;
    donations: string | null;
    childcare: string | null;
    childcareRetained: string;
    childcareCap: string;
    homeEmployment: string | null;
    reductionsUsed: string;
    credits: string;
    withholding: string;
  };
  comparison: { label: string; app: string; notice: string | null; gap: string | null; ok: boolean; bold: boolean }[] | null;
  hasSales: boolean;
  sections: { title: string; boxes: BoxRow[] }[];
  boxCount: number;
  catalog: { code: string; label: string; computed: boolean }[];
  kinds: { id: string; label: string }[];
}

export interface DeclarationBox {
  code: string;
  amount: number;
  customKind?: string | null;
  note: string;
}

export interface ReadDeclaration {
  preview: {
    year: number;
    boxes: { code: string; label: string; amount: string; previous: string | null; new: boolean }[];
    skipped: BoxRow[];
    advanceReceived: string | null;
    children: number | null;
  };
  boxes: DeclarationBox[];
}

export type Notice = Partial<Record<
  | "taxableIncome" | "progressiveTax" | "reductions" | "flatTax" | "netIncomeTax" | "socialCharges"
  | "totalDue" | "referenceIncome" | "parts",
  number
>>;

export interface Rules {
  brackets: { upTo: string | null; percent: string }[];
  quotientCap: string;
  threshold: string;
  allowancePercent: string;
  socialPatrimonyPercent: string;
  socialActivityPercent: string;
  salaryContributionPercent: string;
  flatTaxPercent: string;
  cdhrPercent: string | null;
  provisional: boolean;
  updated: string | null;
}

export interface RulesInput {
  brackets: { upTo: string | null; percent: string }[];
  quotientCap: string;
  threshold: string;
  allowancePercent: string;
  socialPatrimonyPercent: string;
  socialActivityPercent: string;
  salaryContributionPercent: string;
  flatTaxPercent: string;
  cdhrPercent: string | null;
}

export interface TaxScreen {
  year: number;
  years: number[];
  issues: string[];
  figures: {
    gross: string; fees: string; acquisitionGain: string; capitalGain: string; totalTax: string;
    effectiveRate: string; net: string; fxGain: string;
  };
  composition: { key: string; label: string; value: string; ratio: string }[];
  household: {
    boxCount: number; netTaxableIncome: string; flatIncome: string | null; withholding: string; parts: string;
    isCouple: boolean; carriedLosses: string; taxReductions: string; taxCredits: string;
  };
  bases: {
    acquisitionGainGross: string; losses: string | null; acquisitionGain: string; threshold: string;
    underThreshold: string; allowancePercent: string; allowance: string; overThreshold: string | null;
    capitalGainGross: string; carriedLosses: string | null; capitalGain: string; referenceIncome: string;
  };
  taxes: {
    progressive: string; marginalPercent: string; flat: string; flatPercent: string; income: string;
    socialPatrimony: string; socialActivity: string | null; salaryContribution: string | null; social: string;
    cehr: string | null; cdhr: string | null; total: string; gainAfterAllowance: string; allowance: string;
    overThreshold: string | null; capitalGain: string;
  };
  notice: {
    taxableIncome: string; progressiveTax: string; reductions: string | null; reductionsCapped: boolean;
    flatTax: string; credits: string | null; highIncome: string | null; netIncomeTax: string;
    socialCharges: string; withholding: string; advances: string | null; balance: string; refund: boolean;
    realDue: string | null; gap: string | null;
  };
  sales: { date: string; quantity: string; priceUsd: string; eurPerUsd: string; gross: string | null }[];
  quotient: {
    priorIncomes: (string | null)[]; exceeds: boolean | null; average: string | null; exceptional: string;
    without: string; with: string; savings: string;
  } | null;
  rules: Rules;
  defaultRules: Rules;
}

export const taxApi = {
  income: (year: number | null) => invoke<IncomeScreen>("income_screen", { year }),
  tax: (year: number | null) => invoke<TaxScreen>("tax_screen", { year }),
  readDeclaration: (path: string, year: number) => invoke<ReadDeclaration>("read_declaration", { path, year }),
  readNotice: (path: string, year: number) => invoke<{ year: number; notice: Notice }>("read_notice", { path, year }),
  officialBareme: () => invoke<{ year: number; brackets: Rules["brackets"] }>("official_bareme"),
};

/* Frise, actualités, réglages et sauvegarde. */

export type DotState = "sold" | "sellable" | "holding" | "upcoming";

interface Amount {
  shares: string;
  value: string | null;
}

export interface FriseData {
  start: string;
  months: number;
  current: number;
  years: [number, number][];
  lanes: {
    number: string;
    granted: string;
    from: number;
    to: number;
    lots: { date: string; at: number; shares: string; large: boolean; sellableFrom: string }[];
  }[];
  sales: { date: string; at: number; shares: string }[];
  states: { date: string; sellable: Amount; holding: Amount; upcoming: Amount; lots: DotState[][] }[];
}

export interface NewsItem {
  title: string;
  link: string;
  source: string;
  date: number | null;
  summary: string;
  language: "FR" | "EN";
  paywalled: boolean;
}

export interface NewsData {
  symbol: string;
  updatedAt: number | null;
  items: NewsItem[];
  errors: string[];
}

export interface Preferences {
  symbol: string;
  name: string;
  menubarVisible: boolean;
  menubarContent: string;
  newsMaxAgeDays: number;
  refreshMinutes: number;
  splits: { id: string; date: string; ratio: string; note: string }[];
}

export interface BackupState {
  auto: boolean;
  icloud: boolean;
  folder: string;
  lastAt: string | null;
  archives: { path: string; at: string }[];
  dataFolder: string;
}
