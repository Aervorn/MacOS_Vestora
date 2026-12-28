import { useEffect, useMemo, useState, type CSSProperties } from "react";
import { SlidersHorizontal } from "lucide-react";
import { api, type Dashboard, type DotState, type FriseData } from "../api";
import * as show from "../format";
import { axisPrice, priceTicks } from "./PriceChart";

const month = new Intl.DateTimeFormat("fr-FR", { month: "long", year: "numeric", timeZone: "UTC" });
const short = new Intl.DateTimeFormat("fr-FR", { month: "short", year: "numeric", timeZone: "UTC" });
const monthOf = (day: string) => month.format(new Date(`${day}T00:00:00Z`));
const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);

const STATES: Record<DotState, string> = {
  sold: "déjà vendu",
  sellable: "cessible",
  holding: "en conservation",
  upcoming: "à venir",
};

interface Props {
  data: Dashboard;
  format: show.Format;
  onSimulate: () => void;
}

export default function Frise({ data, format, onSimulate }: Props) {
  const [frise, setFrise] = useState<FriseData | null>(null);
  const [loaded, setLoaded] = useState(false);
  const [observed, setObserved] = useState<number | null>(null);
  const [picked, setPicked] = useState<[number, number] | null>(null);

  useEffect(() => {
    api.frise().then(setFrise).catch(() => undefined).finally(() => setLoaded(true));
  }, [data]);

  const index = frise ? Math.min(observed ?? frise.current, frise.months - 1) : 0;
  const pct = (at: number) => `${(at / Math.max(frise?.months ?? 1, 1)) * 100}%`;

  /* Cours passé, puis le cours du jour prolongé en pointillés. */
  const curve = useMemo(() => {
    if (!frise) return null;
    // En mois depuis le début, comme les lots et les ventes placés par Rust.
    const [startYear, startMonth] = frise.start.split("-").map(Number);
    const at = (day: string) => {
      const [y, m, d] = day.split("-").map(Number);
      return (y - startYear) * 12 + m - startMonth + (d - 1) / 31;
    };
    const points = data.history.filter((p) => p.date >= frise.start);
    if (!points.length) return null;
    const values = points.map((p) => Number(p.close));
    const now = Number(data.priceUsd ?? values[values.length - 1]);
    const ticks = priceTicks(Math.min(...values, now), Math.max(...values, now));
    const low = ticks[0];
    const high = ticks[ticks.length - 1];
    const x = (m: number) => (m / frise.months) * 1000;
    const y = (v: number) => 100 - ((v - low) / (high - low)) * 100;
    const line = points.map((p, i) => `${i ? "L" : "M"}${x(at(p.date)).toFixed(1)} ${y(Number(p.close)).toFixed(1)}`).join(" ");
    const last = x(at(data.today));
    return { line, ticks: ticks.map((value) => ({ value, y: y(value) })), ahead: `M${last.toFixed(1)} ${y(now).toFixed(1)} L1000 ${y(now).toFixed(1)}` };
  }, [frise, data]);

  if (!frise) {
    return (
      <main className="main">
        {loaded && <p className="muted">Ajoute tes lots pour voir la frise.</p>}
      </main>
    );
  }

  const state = frise.states[index];
  const cursor = <span className="frise-cursor" style={{ left: pct(index + 0.5) }} />;

  /* Le lot choisi, sinon la prochaine échéance après la date observée. */
  const next = frise.lanes
    .flatMap((lane, i) => lane.lots.map((lot, j) => ({ lane: i, lot: j, date: lot.date })))
    .filter((l) => l.date > state.date)
    .sort((a, b) => a.date.localeCompare(b.date))[0];
  const shown = picked && frise.lanes[picked[0]]?.lots[picked[1]] ? picked : null;
  let title = "Clique un point de la frise pour voir le détail du lot.";
  let detail = "";
  if (shown) {
    const lane = frise.lanes[shown[0]];
    const lot = lane.lots[shown[1]];
    title = `Vesting de ${format.qty(lot.shares)} actions, ${monthOf(lot.date)}`;
    detail = `${lane.number ? `Attribution n° ${lane.number}` : `Attribution du ${show.date(lane.granted)}`} · ${STATES[state.lots[shown[0]][shown[1]]]} à la date observée · cessible dès ${monthOf(lot.sellableFrom)}`;
  } else if (next) {
    const lot = frise.lanes[next.lane].lots[next.lot];
    title = `Prochaine échéance : vesting de ${format.qty(lot.shares)} actions le ${show.date(lot.date)}`;
    detail = "Clique un point de la frise pour voir le détail du lot.";
  }

  const hint = index === frise.current ? "Aujourd'hui" : index > frise.current ? "Projection, au cours actuel" : "Passé, valorisé au cours actuel";
  const cards = [
    ["sellable", "Cessibles", state.sellable, "vendables"],
    ["holding", "En conservation", state.holding, "pas encore vendables"],
    ["upcoming", "À venir", state.upcoming, "encore à acquérir"],
  ] as const;

  return (
    <main className="main">
      <div className="page-head">
        {data.priceUsd && (
          <span>
            {data.symbol} <strong>{show.usd(data.priceUsd)}</strong>{" "}
            {data.changeRatio && <span className={Number(data.changeRatio) >= 0 ? "up" : "down"}>{show.percent(data.changeRatio)}</span>}
          </span>
        )}
      </div>

      <section className="frise-cards" aria-label="Situation à la date choisie">
        <div className="tile">
          <div className="tile-title">Date observée</div>
          <div className="tile-value">{capital(monthOf(state.date))}</div>
          <div className="small">{hint}</div>
        </div>
        {cards.map(([tone, label, amount, note]) => (
          <div key={tone} className={`tile tile-${tone}`}>
            <div className="tile-title">{label}</div>
            <div className="tile-value">{format.eur(amount.value)}</div>
            <div className="small">{format.qty(amount.shares)} actions, {note}</div>
          </div>
        ))}
      </section>

      <section className="card frise-board">
        {curve && (
          <>
            <div className="frise-row price">
              <div className="frise-label">
                <span>Cours ($)<small>au-delà : cours d'aujourd'hui, pas une prévision</small></span>
                <span className="price-ticks" aria-hidden="true">
                  {curve.ticks.map((t) => <span key={t.value} style={{ top: `${t.y}%` }}>{axisPrice.format(t.value)} $</span>)}
                </span>
              </div>
              <div className="frise-track curve">
                <svg viewBox="0 0 1000 100" preserveAspectRatio="none" role="img" aria-label="Cours de l'action, puis supposé constant">
                  <path className="grid" d={curve.ticks.map((t) => `M0 ${t.y}H1000`).join(" ")} />
                  <path d={curve.line} />
                  <path d={curve.ahead} className="ahead" />
                </svg>
                {cursor}
              </div>
            </div>
            <div className="frise-row">
              <div className="frise-label" />
              <div className="frise-track price-years" aria-hidden="true">
                {frise.years.map(([at, year]) => <span key={year} style={{ left: pct(at) }}>{year}</span>)}
              </div>
            </div>
          </>
        )}
        {frise.lanes.map((lane, i) => (
          <div key={i} className="frise-row">
            <div className="frise-label">{lane.number ? `N° ${lane.number}` : "Attribution"}<small>attribuée en {monthOf(lane.granted)}</small></div>
            <div className="frise-track">
              <span className="lane-bar" style={{ left: pct(lane.from), width: pct(lane.to - lane.from) }} />
              {cursor}
              {lane.lots.map((lot, j) => {
                const status = state.lots[i][j];
                return (
                  <button
                    key={j}
                    className={`frise-dot dot-${status} ${lot.large ? "large" : ""}`}
                    style={{ "--at": pct(lot.at) } as CSSProperties}
                    aria-pressed={shown?.[0] === i && shown[1] === j}
                    aria-label={`${show.date(lot.date)} : ${format.qty(lot.shares)} actions, ${STATES[status]}`}
                    title={`${show.date(lot.date)} · ${format.qty(lot.shares)} actions · ${STATES[status]}`}
                    onClick={() => setPicked([i, j])}
                  />
                );
              })}
            </div>
          </div>
        ))}
        {frise.sales.length > 0 && (
          <div className="frise-row">
            <div className="frise-label">Ventes</div>
            <div className="frise-track">
              {cursor}
              {frise.sales.map((sale, i) => (
                <span key={i} className="sale-pill" style={{ left: pct(sale.at), top: i % 2 ? 24 : 4 }}>
                  {format.qty(sale.shares)} vendues · {short.format(new Date(`${sale.date}T00:00:00Z`))}
                </span>
              ))}
            </div>
          </div>
        )}
        <div className="frise-row">
          <div className="frise-label" />
          <div className="frise-track years-axis">
            {frise.years.map(([at, year]) => <span key={year} style={{ left: pct(at) }}>{year}</span>)}
            <span className="observed" style={{ left: pct(index + 0.5) }}>▲ observé</span>
          </div>
        </div>
        <div className="frise-row">
          <label className="frise-label" htmlFor="curseur">Voyager dans le temps</label>
          <input
            id="curseur"
            className="frise-range"
            type="range"
            min={0}
            max={frise.months - 1}
            value={index}
            aria-valuetext={monthOf(state.date)}
            onChange={(e) => setObserved(Number(e.target.value))}
          />
          {index !== frise.current && <button className="chip" onClick={() => setObserved(null)}>Aujourd'hui</button>}
        </div>
      </section>

      <section className="card row">
        <div>
          <strong>{title}</strong>
          <div className="small muted">{detail}</div>
        </div>
        <button className="button primary" onClick={onSimulate}>
          <SlidersHorizontal size={14} /> Simuler une vente
        </button>
      </section>

      <div className="frise-legend small muted">
        <span><i className="frise-dot dot-sellable" /> cessible</span>
        <span><i className="frise-dot dot-holding" /> en conservation</span>
        <span><i className="frise-dot dot-upcoming" /> à venir</span>
        <span><i className="frise-dot dot-sold" /> déjà vendu</span>
      </div>
    </main>
  );
}
