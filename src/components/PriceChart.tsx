import { useEffect, useState } from "react";
import { api, type ChartPoint } from "../api";
import * as show from "../format";
import { errorText } from "aervorn-ui";

/* Mêmes périodes que l'app Swift. `months` : clôtures journalières (0 : tout l'historique). */
const RANGES = [
  { id: "1d", label: "1 j" },
  { id: "1w", label: "1 sem." },
  { id: "1m", label: "1 mois", months: 1 },
  { id: "3m", label: "3 mois", months: 3 },
  { id: "6m", label: "6 mois", months: 6 },
  { id: "1y", label: "1 an", months: 12 },
  { id: "2y", label: "2 ans", months: 24 },
  { id: "3y", label: "3 ans", months: 36 },
  { id: "4y", label: "4 ans", months: 48 },
  { id: "5y", label: "5 ans", months: 60 },
  { id: "10y", label: "10 ans", months: 120 },
  { id: "all", label: "Tout", months: 0 },
] as const;

type RangeId = (typeof RANGES)[number]["id"];

const STORAGE = "dashboard.chartRange";

function savedRange(): RangeId {
  try {
    const value = localStorage.getItem(STORAGE);
    return RANGES.find((r) => r.id === value)?.id ?? "1y";
  } catch {
    return "1y";
  }
}

/* Les clôtures sont des jours (lus en UTC) ; les cours de séance, des instants affichés à l'heure du Mac. */
const at = (date: string) => Date.parse(date);
const format = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-FR", options);
const hour = format({ hour: "2-digit", minute: "2-digit" });
const weekday = format({ weekday: "short", day: "numeric" });
const dayMonth = format({ day: "numeric", month: "short", timeZone: "UTC" });
const monthYear = format({ month: "short", year: "2-digit", timeZone: "UTC" });
const year = format({ year: "numeric", timeZone: "UTC" });
const moment = format({ weekday: "short", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" });
export const axisPrice = new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 2 });

/** Graduations rondes (1, 2, 2,5 ou 5 × une puissance de dix) qui encadrent la courbe. */
export function priceTicks(low: number, high: number): number[] {
  const rough = (high - low || 1) / 4;
  const power = 10 ** Math.floor(Math.log10(rough));
  const step = power * [1, 2, 2.5, 5, 10].find((s) => s * power >= rough)!;
  const ticks = [];
  for (let i = Math.floor(low / step); i <= Math.ceil(high / step); i++) ticks.push(i * step);
  return ticks.length > 1 ? ticks : [ticks[0] - step, ticks[0], ticks[0] + step];
}

/** Dates repères, réparties régulièrement, au format adapté à la période. */
function timeTicks(range: RangeId, first: number, last: number) {
  const days = (last - first) / 86_400_000;
  const text = range === "1d" ? hour : range === "1w" ? weekday : days <= 100 ? dayMonth : days <= 1100 ? monthYear : year;
  return [0.06, 0.28, 0.5, 0.72, 0.94].map((ratio) => ({ ratio, label: text.format(first + (last - first) * ratio) }));
}

interface Props {
  history: ChartPoint[];
  vests: ChartPoint[];
  today: string;
  name: string | null;
}

export default function PriceChart({ history, vests, today, name }: Props) {
  const [range, setRange] = useState<RangeId>(savedRange);
  const [session, setSession] = useState<{ range: RangeId; points: ChartPoint[]; error: string | null } | null>(null);
  const [hover, setHover] = useState<number | null>(null);
  const intraday = range === "1d" || range === "1w";

  // Relu à chaque actualisation de l'écran ; le cache côté app évite les appels inutiles.
  useEffect(() => {
    if (range !== "1d" && range !== "1w") return;
    let stale = false;
    api.intraday(range).then(
      (points) => !stale && setSession({ range, points, error: null }),
      (error) => !stale && setSession({ range, points: [], error: errorText(error) }),
    );
    return () => {
      stale = true;
    };
  }, [range, history]);

  const choose = (id: RangeId) => {
    setRange(id);
    setHover(null);
    try {
      localStorage.setItem(STORAGE, id);
    } catch {
      /* Le choix ne sera pas retenu. */
    }
  };

  const chosen = RANGES.find((r) => r.id === range)!;
  const months = "months" in chosen ? chosen.months : 0;
  const start = new Date(`${today}T00:00:00Z`);
  const day = start.getUTCDate();
  start.setUTCDate(1);
  start.setUTCMonth(start.getUTCMonth() - months);
  // Le 31 mars moins un mois donne le 28 février, pas le 3 mars.
  start.setUTCDate(Math.min(day, new Date(Date.UTC(start.getUTCFullYear(), start.getUTCMonth() + 1, 0)).getUTCDate()));
  const from = months ? start.toISOString().slice(0, 10) : "";
  const loaded = session?.range === range ? session : null;
  const points = intraday ? (loaded?.points ?? []) : history.filter((p) => p.date >= from);

  const values = points.map((p) => Number(p.close));
  const low = Math.min(...values);
  const high = Math.max(...values);
  const ticks = points.length < 2 ? [] : priceTicks(Math.max(0, low - (high - low) * 0.08), high);
  const bottom = ticks[0] ?? 0;
  const top = ticks[ticks.length - 1] ?? 1;
  const first = points.length ? at(points[0].date) : 0;
  const last = points.length ? at(points[points.length - 1].date) : 0;
  const span = last - first || 1;
  const x = (date: string) => ((at(date) - first) / span) * 1000;
  const y = (close: number) => 200 - ((close - bottom) / (top - bottom)) * 200;
  const line = points.map((p, i) => `${i ? "L" : "M"}${x(p.date).toFixed(1)} ${y(Number(p.close)).toFixed(1)}`).join(" ");
  const point = hover === null ? null : points[hover];
  const markers = intraday || points.length < 2 ? [] : vests.filter((v) => v.date >= points[0].date && Number(v.close) >= bottom && Number(v.close) <= top);
  const change = points.length > 1 && values[0] > 0 ? values[values.length - 1] / values[0] - 1 : null;
  const when = (date: string) => (intraday ? moment.format(at(date)) : show.date(date));

  const track = (clientX: number, box: DOMRect) => {
    const target = first + ((clientX - box.left) / box.width) * span;
    let best = 0;
    points.forEach((p, i) => {
      if (Math.abs(at(p.date) - target) < Math.abs(at(points[best].date) - target)) best = i;
    });
    setHover(best);
  };

  return (
    <section className="card" aria-label="Cours de l'action">
      <div className="chart-head">
        <h2>Cours {name ? `de ${name}` : "de l'action"}</h2>
        {RANGES.map(({ id, label }) => (
          <button key={id} className="chip" aria-pressed={range === id} onClick={() => choose(id)}>
            {label}
          </button>
        ))}
      </div>
      {points.length < 2 ? (
        <div className="chart-empty muted">
          {!intraday
            ? "L'historique apparaîtra après la lecture des cours."
            : loaded?.error
              ? `Historique indisponible : ${loaded.error}`
              : loaded
                ? "Aucun cours pour cette période."
                : "Lecture de l'historique…"}
        </div>
      ) : (
        <>
          <div className="chart-legend small">
            {change !== null && <span className={change >= 0 ? "up" : "down"}>{show.percent(String(change))} sur la période</span>}
            {markers.length > 0 && <span className="vest-key">cours de tes vestings</span>}
            <span className="chart-point">{point ? `${when(point.date)} : ${show.usd(point.close)}` : ""}</span>
          </div>
          <div className="chart-frame">
            <div className="chart-y" aria-hidden="true">
              {ticks.map((t) => (
                <span key={t} style={{ top: `${y(t) / 2}%` }}>{axisPrice.format(t)} $</span>
              ))}
            </div>
            <div
              className="chart"
              onMouseMove={(e) => track(e.clientX, e.currentTarget.getBoundingClientRect())}
              onMouseLeave={() => setHover(null)}
            >
              <svg viewBox="0 0 1000 200" preserveAspectRatio="none" role="img" aria-label="Courbe du cours sur la période choisie">
                <path className="grid" d={ticks.map((t) => `M0 ${y(t)}H1000`).join(" ")} />
                <path className="area" d={`${line} L1000 200 L0 200Z`} />
                <path className="line" d={line} />
                {point && <path className="cursor" d={`M${x(point.date)} 0V200`} />}
              </svg>
              {markers.map((v) => (
                <span key={v.date} className="vest-dot" style={{ left: `${x(v.date) / 10}%`, top: `${y(Number(v.close)) / 2}%` }} title={`${show.date(v.date)} : ${show.usd(v.close)}`} />
              ))}
            </div>
            <div className="chart-x" aria-hidden="true">
              {timeTicks(range, first, last).map((t) => (
                <span key={t.ratio} style={{ left: `${t.ratio * 100}%` }}>{t.label}</span>
              ))}
            </div>
          </div>
        </>
      )}
    </section>
  );
}
