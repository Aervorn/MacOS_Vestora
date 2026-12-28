/* Mise en forme seulement : aucun calcul sur les montants. */

const money = (currency: string) => new Intl.NumberFormat("fr-FR", { style: "currency", currency, currencyDisplay: "narrowSymbol" });
const eurFormat = money("EUR");
const usdFormat = money("USD");
const numberFormat = new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 4 });
const percentFormat = new Intl.NumberFormat("fr-FR", {
  style: "percent",
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
  signDisplay: "exceptZero",
});

export interface Format {
  /** Montant personnel : masqué en mode masqué. */
  eur: (value: string | null) => string;
  usd: (value: string | null) => string;
  /** Nombre d'actions : masqué en mode masqué. */
  qty: (value: string) => string;
}

export function formatter(masked: boolean): Format {
  return {
    eur: (value) => (value === null ? "—" : masked ? "•••• €" : eurFormat.format(Number(value))),
    usd: (value) => (value === null ? "—" : masked ? "•••• $" : usdFormat.format(Number(value))),
    qty: (value) => (masked ? "••" : numberFormat.format(Number(value))),
  };
}

/* Valeurs publiques : jamais masquées. */
export const publicEur = (value: string | null) => (value === null ? "—" : eurFormat.format(Number(value)));
export const usd = (value: string | null) => (value === null ? "—" : usdFormat.format(Number(value)));
export const percent = (value: string) => percentFormat.format(Number(value));
export const plain = (value: string) => numberFormat.format(Number(value));

/* Les dates sont des jours calendaires (« 2026-12-15 ») : lues et affichées en UTC pour ne pas glisser. */
const long = new Intl.DateTimeFormat("fr-FR", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
export const date = (day: string) => long.format(new Date(`${day}T00:00:00Z`));

export const daysBetween = (from: string, to: string) => Math.round((Date.parse(to) - Date.parse(from)) / 86_400_000);

/** Séance de la Bourse de New York (9 h 30 – 16 h) en heure de Paris. */
export function newYorkSession(day: string): string {
  const paris = new Intl.DateTimeFormat("fr-FR", { hour: "2-digit", minute: "2-digit", timeZone: "Europe/Paris" });
  const offset = new Intl.DateTimeFormat("en-US", { timeZone: "America/New_York", timeZoneName: "longOffset" })
    .formatToParts(new Date(`${day}T15:00:00Z`))
    .find((part) => part.type === "timeZoneName")!
    .value.replace("GMT", "");
  const at = (time: string) => paris.format(new Date(`${day}T${time}:00${offset}`));
  return `${at("09:30")} – ${at("16:00")}`;
}

/** « 1 lot », « 2 lots ». */
export const count = (n: number, one: string, many = `${one}s`) => `${n} ${n > 1 ? many : one}`;
