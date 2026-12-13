import { useState } from "react";
import type { ChartPoint } from "../api";
import * as show from "../format";

const PERIODS = [["1 mois", 1], ["3 mois", 3], ["6 mois", 6], ["1 an", 12], ["5 ans", 60], ["Tout", 0]] as const;

interface Props {
  history: ChartPoint[];
  vests: ChartPoint[];
  today: string;
  name: string | null;
}

export default function PriceChart({ history, vests, today, name }: Props) {
  const [months, setMonths] = useState(12);
  const [hover, setHover] = useState<number | null>(null);

  const start = new Date(`${today}T00:00:00Z`);
  start.setUTCMonth(start.getUTCMonth() - months);
  const from = months ? start.toISOString().slice(0, 10) : "";
  const points = history.filter((p) => p.date >= from);

  const values = points.map((p) => Number(p.close));
  const low = Math.min(...values);
  const high = Math.max(...values);
  const margin = (high - low) * 0.08 || 1;
  const first = points.length ? Date.parse(points[0].date) : 0;
  const span = points.length ? Date.parse(points[points.length - 1].date) - first || 1 : 1;
  const x = (day: string) => ((Date.parse(day) - first) / span) * 1000;
  const y = (close: string) => 200 - ((Number(close) - low + margin) / (high - low + 2 * margin)) * 200;
  const line = points.map((p, i) => `${i ? "L" : "M"}${x(p.date).toFixed(1)} ${y(p.close).toFixed(1)}`).join(" ");
  const point = hover === null ? null : points[hover];

  const track = (clientX: number, box: DOMRect) => {
    const target = first + ((clientX - box.left) / box.width) * span;
    let best = 0;
    points.forEach((p, i) => {
      if (Math.abs(Date.parse(p.date) - target) < Math.abs(Date.parse(points[best].date) - target)) best = i;
    });
    setHover(best);
  };

  return (
    <section className="card" aria-label="Cours de l'action">
      <div className="chart-head">
        <h2>Cours {name ? `de ${name}` : "de l'action"}</h2>
        {PERIODS.map(([label, value]) => (
          <button key={label} className="chip" aria-pressed={months === value} onClick={() => setMonths(value)}>
            {label}
          </button>
        ))}
      </div>
      {points.length < 2 ? (
        <div className="chart-empty muted">L'historique apparaîtra après la lecture des cours.</div>
      ) : (
        <>
          <div className="chart-legend small">
            <span>{point ? `${show.date(point.date)} : ${show.usd(point.close)}` : `De ${show.usd(String(low))} à ${show.usd(String(high))}`}</span>
            <span className="vest-key">cours de tes vestings</span>
          </div>
          <div
            className="chart"
            onMouseMove={(e) => track(e.clientX, e.currentTarget.getBoundingClientRect())}
            onMouseLeave={() => setHover(null)}
          >
            <svg viewBox="0 0 1000 200" preserveAspectRatio="none" role="img" aria-label="Courbe du cours sur la période choisie">
              <path className="grid" d="M0 50H1000 M0 100H1000 M0 150H1000" />
              <path className="area" d={`${line} L1000 200 L0 200Z`} />
              <path className="line" d={line} />
              {point && <path className="cursor" d={`M${x(point.date)} 0V200`} />}
            </svg>
            {vests
              .filter((v) => v.date >= points[0].date && Number(v.close) >= low - margin && Number(v.close) <= high + margin)
              .map((v) => (
                <span key={v.date} className="vest-dot" style={{ left: `${x(v.date) / 10}%`, top: `${y(v.close) / 2}%` }} title={`${show.date(v.date)} : ${show.usd(v.close)}`} />
              ))}
          </div>
        </>
      )}
    </section>
  );
}
