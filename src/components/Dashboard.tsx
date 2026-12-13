import { useState, type FormEvent } from "react";
import { Eye, EyeOff, RefreshCw } from "lucide-react";
import { api, type Figures, type View } from "../api";
import * as show from "../format";
import PriceChart from "./PriceChart";

interface Props {
  view: View;
  format: show.Format;
  masked: boolean;
  refreshing: boolean;
  onMask: () => void;
  onRefresh: () => void;
}

export default function Dashboard({ view, format, masked, refreshing, onMask, onRefresh }: Props) {
  const data = view.dashboard;
  return (
    <main className="main">
      <div className="titlebar" data-tauri-drag-region />
      <header className="card quote">
        <div>
          <div className="muted">{data.symbol ?? "Action"}</div>
          <div className="price">
            {show.usd(data.priceUsd)}{" "}
            {data.changeRatio !== null && (
              <span className={Number(data.changeRatio) < 0 ? "down" : "up"}>{show.percent(data.changeRatio)}</span>
            )}
          </div>
        </div>
        <Fact title="Une action" value={show.publicEur(data.shareEur)} />
        <Fact title="Taux de change" value={data.usdPerEur ? `1 € = ${show.plain(data.usdPerEur)} $` : "—"} />
        <Fact title="Bourse de New York" value={show.newYorkSession(data.today)} />
        <div className="quote-actions">
          {!view.demo && (
            <button className="icon-button" onClick={onRefresh} disabled={refreshing} title="Actualiser les cours" aria-label="Actualiser les cours">
              <RefreshCw size={15} />
            </button>
          )}
          <button className="button" onClick={onMask} aria-pressed={masked}>
            {masked ? <Eye size={14} /> : <EyeOff size={14} />}
            {masked ? "Afficher les montants" : "Masquer les montants"}
          </button>
        </div>
      </header>

      {[...view.errors, ...data.warnings].map((message) => (
        <div key={message} className="notice">{message}</div>
      ))}
      {!view.demo && !view.hasKey && <ApiKeyForm onSaved={onRefresh} />}

      <Tiles figures={data.figures} format={format} />
      <PriceChart history={data.history} vests={data.vests} today={data.today} name={data.company ?? data.symbol} />

      <section className="card" aria-label="Par attribution">
        <h2>Par attribution</h2>
        {data.grants.map((grant) => (
          <div key={`${grant.number}-${grant.date}`} className="grant">
            <div className="row">
              <strong>{grant.number ? `Attribution n° ${grant.number}` : `Attribution du ${show.date(grant.date)}`}</strong>
              <span>{format.eur(grant.valueEur)}</span>
            </div>
            <div className="bar">
              {STATUSES.map(([key]) => (
                <div key={key} className={`fill-${key}`} style={{ width: `${Number(grant[key]) * 100}%` }} />
              ))}
            </div>
            <div className="small">
              {STATUSES.filter(([key]) => Number(grant[key]) > 0)
                .map(([key, label]) => `${label} ${Math.round(Number(grant[key]) * 100)} %`)
                .join(" · ")}
            </div>
          </div>
        ))}
      </section>

      <section className="card" aria-label="Ventes réalisées">
        <h2>Ventes réalisées</h2>
        {data.saleYears.length === 0 && <div className="muted">Aucune vente enregistrée.</div>}
        {data.saleYears.map((year) => (
          <div key={year.year} className="sale-year">
            <div className="row">
              <strong>{year.year}</strong>
              {year.netEur && (
                <span>
                  <strong>net {format.eur(year.netEur)}</strong>
                  <span className="tax">impôts {format.eur(year.taxEur)}</span>
                </span>
              )}
            </div>
            {year.sales.map((sale, index) => (
              <div key={index} className="sale">
                <span>
                  {show.date(sale.date)}
                  <span className="small">
                    {" "}· {format.qty(sale.shares)} actions{sale.priceUsd ? ` à ${show.usd(sale.priceUsd)}` : ", à compléter"}
                  </span>
                </span>
                <span>{sale.grossEur && format.eur(sale.grossEur)}</span>
              </div>
            ))}
          </div>
        ))}
      </section>
    </main>
  );
}

const STATUSES = [
  ["sold", "Vendues"],
  ["sellable", "Cessibles"],
  ["holding", "En conservation"],
  ["upcoming", "À venir"],
] as const;

function Fact({ title, value }: { title: string; value: string }) {
  return (
    <div>
      <div className="muted">{title}</div>
      <div className="fact">{value}</div>
    </div>
  );
}

function Tiles({ figures: f, format }: { figures: Figures; format: show.Format }) {
  const since = f.sinceVestRatio ? ` · ${show.percent(f.sinceVestRatio)} depuis le vesting` : "";
  const tiles = [
    ["total", "Valeur totale", f.totalEur, `${format.qty(f.totalShares)} actions : vendues, détenues et à venir`],
    ["sold", "Déjà vendues", f.soldEur, `${format.qty(f.soldShares)} actions, produit brut`],
    ["owned", "Détenues", f.ownedEur, `${format.qty(f.ownedShares)} actions${since}`],
    ["sellable", "Cessibles", f.sellableEur, `${format.qty(f.sellableShares)} actions, vendables aujourd'hui`],
    ["holding", "En conservation", f.holdingEur, `${format.qty(f.holdingShares)} actions, pas encore vendables`],
    ["upcoming", "À venir", f.upcomingEur, `${format.qty(f.upcomingShares)} actions encore à acquérir`],
  ] as const;
  return (
    <section className="tiles" aria-label="Portefeuille">
      {tiles.map(([key, title, value, caption]) => (
        <div key={key} className={`tile tile-${key}`}>
          <div className="tile-title">{title}</div>
          <div className="tile-value">{format.eur(value)}</div>
          <div className="small">{caption}</div>
        </div>
      ))}
    </section>
  );
}

function ApiKeyForm({ onSaved }: { onSaved: () => void }) {
  const [key, setKey] = useState("");
  const [error, setError] = useState("");
  const submit = async (event: FormEvent) => {
    event.preventDefault();
    try {
      await api.saveApiKey(key);
      setKey("");
      onSaved();
    } catch (e) {
      setError(String(e));
    }
  };
  return (
    <form className="card key-form" onSubmit={submit}>
      <label htmlFor="key">Clé Twelve Data (gardée dans le trousseau du Mac)</label>
      <div className="row">
        <input id="key" className="field" type="password" value={key} onChange={(e) => setKey(e.target.value)} />
        <button className="button" disabled={!key.trim()}>Enregistrer</button>
      </div>
      {error && <div className="error">{error}</div>}
    </form>
  );
}
