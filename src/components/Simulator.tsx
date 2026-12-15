import { useEffect, useState } from "react";
import { api, type Dashboard, type LotOrder, type Workshop, type WorkshopSettings } from "../api";
import * as show from "../format";
import { priceTicks } from "./PriceChart";
import { errorText } from "aervorn-ui";

const ORDERS: [LotOrder, string][] = [
  ["old", "Plus anciens d'abord"],
  ["high", "Valeur au vesting haute"],
  ["low", "Valeur au vesting basse"],
  ["manual", "Choix manuel"],
];

/** Champs tels que saisis ; vide = valeur du moment. */
interface Form {
  mode: "quantity" | "net";
  date: string;
  quantity: string;
  targetNet: string;
  price: string;
  rate: string;
  fees: string;
  otherFees: string;
  repatriation: string;
  order: LotOrder;
  manual: Record<string, string>;
}

const EMPTY: Form = {
  mode: "quantity", date: "", quantity: "", targetNet: "", price: "", rate: "",
  fees: "", otherFees: "", repatriation: "", order: "old", manual: {},
};

/** « 1 234,5 » devient « 1234.5 » ; vide si ce n'est pas un nombre. */
function decimal(text: string): string | null {
  const clean = text.replace(/\s/g, "").replace(",", ".");
  return /^\d+(\.\d+)?$|^\d+\.$|^\.\d+$/.test(clean) ? clean.replace(/\.$/, "").replace(/^\./, "0.") : null;
}

function settings(form: Form): WorkshopSettings {
  const quantity = decimal(form.quantity);
  return {
    saleDate: form.date || null,
    quantity: form.mode === "quantity" && quantity !== null ? Math.floor(Number(quantity)) : null,
    // Net visé non saisi : zéro action, en attendant.
    targetNet: form.mode === "net" ? (decimal(form.targetNet) ?? "0") : null,
    priceUsd: decimal(form.price),
    eurPerUsd: decimal(form.rate),
    feesUsd: decimal(form.fees),
    otherFeesEur: decimal(form.otherFees),
    repatriationRate: decimal(form.repatriation),
    order: form.order,
    manual: Object.fromEntries(
      Object.entries(form.manual).flatMap(([id, text]) => {
        const value = decimal(text);
        return value === null ? [] : [[id, value]];
      }),
    ),
  };
}

interface Props {
  data: Dashboard;
  format: show.Format;
  masked: boolean;
}

export default function Simulator({ data, format, masked }: Props) {
  const [form, setForm] = useState<Form>(EMPTY);
  const [result, setResult] = useState<Workshop | null>(null);
  const [error, setError] = useState("");
  const [loaded, setLoaded] = useState(false);
  const change = (values: Partial<Form>) => setForm((current) => ({ ...current, ...values }));

  useEffect(() => {
    // Seule la réponse au dernier réglage est affichée.
    let current = true;
    api
      .workshop(settings(form))
      .then((value) => {
        if (!current) return;
        setResult(value);
        setError("");
        setLoaded(true);
      })
      .catch((e) => current && setError(errorText(e)));
    return () => {
      current = false;
    };
  }, [form, data.priceUsd, data.usdPerEur]);

  return (
    <main className="main">
      <div className="page-head end">
        <div className="row">
          <button className="button plain" onClick={() => setForm(EMPTY)}>Réinitialiser</button>
        </div>
      </div>
      {error && <div className="notice">{error}</div>}
      {loaded && (
        <Inputs form={form} result={result} format={format} masked={masked} onChange={change} />
      )}
      {!result && loaded && (
        <div className="card muted">Saisis un cours et un taux de change, ou attends la lecture du cours du moment.</div>
      )}
      {result && <Results result={result} form={form} format={format} masked={masked} onChange={change} />}
    </main>
  );
}

interface PartProps {
  form: Form;
  format: show.Format;
  masked: boolean;
  onChange: (values: Partial<Form>) => void;
}

function Inputs({ form, result: r, format, masked, onChange }: PartProps & { result: Workshop | null }) {
  const manual = form.order === "manual";
  const market = r?.marketPriceUsd ? Number(r.marketPriceUsd) : null;
  const shown = Number(r?.priceUsd ?? 0);
  const secret = masked ? "password" : "text";
  return (
    <section className="card" aria-label="Réglages de la vente">
      {!manual && (
        <div className="orders mode">
          <button className="chip" aria-pressed={form.mode === "quantity"} onClick={() => onChange({ mode: "quantity" })}>Nombre d'actions</button>
          <button className="chip" aria-pressed={form.mode === "net"} onClick={() => onChange({ mode: "net" })}>Montant net visé</button>
        </div>
      )}
      <div className="sliders">
        {manual ? (
          <>
            <span className="label">Actions</span>
            <span className="muted">Saisis les quantités lot par lot plus bas.</span>
            <output>{r ? format.qty(r.quantity) : "—"}</output>
          </>
        ) : form.mode === "quantity" ? (
          <>
            <label htmlFor="quantity">Actions</label>
            <input id="quantity" type="range" min={0} max={r?.available ?? 0} value={r ? Number(r.quantity) : 0} onChange={(e) => onChange({ quantity: e.target.value })} />
            <input className="field number" type={secret} inputMode="numeric" aria-label="Nombre d'actions" value={form.quantity} placeholder={r ? (masked ? "••" : r.quantity) : ""} onChange={(e) => onChange({ quantity: e.target.value })} />
          </>
        ) : (
          <>
            <label htmlFor="target">Net visé (€)</label>
            <input id="target" className="field" type={secret} inputMode="decimal" placeholder="ex. 50 000" value={form.targetNet} onChange={(e) => onChange({ targetNet: e.target.value })} />
            <output title="Nombre d'actions à vendre">{r ? `${format.qty(r.quantity)} act.` : "—"}</output>
          </>
        )}

        <label htmlFor="price">Cours ($)</label>
        <input id="price" type="range" disabled={!market} min={Math.floor((market ?? 0) * 0.4)} max={Math.ceil((market ?? 0) * 1.6)} step={1} value={Math.round(shown)} onChange={(e) => onChange({ price: e.target.value })} />
        <input className="field number" inputMode="decimal" aria-label="Cours de vente en dollars" value={form.price} placeholder={market ? show.plain(String(market)) : "ex. 150"} onChange={(e) => onChange({ price: e.target.value })} />

        <span className="muted">Lots vendus</span>
        <div className="orders">
          {ORDERS.map(([id, label]) => (
            <button key={id} className="chip" aria-pressed={form.order === id} onClick={() => onChange({ order: id })}>{label}</button>
          ))}
        </div>
        <span />
      </div>

      <details className="more">
        <summary>Date, taux de change et frais</summary>
        <div className="more-grid">
          <Field label="Date de vente" type="date" value={form.date || (r?.date ?? "")} onChange={(date) => onChange({ date })} />
          <Field label="Taux de change (€ pour 1 $)" value={form.rate} placeholder={r?.marketEurPerUsd ?? "ex. 0,92"} onChange={(rate) => onChange({ rate })} />
          <Field label="Taux de rapatriement envisagé" value={form.repatriation} placeholder="facultatif" onChange={(repatriation) => onChange({ repatriation })} />
          <Field label="Frais du broker ($)" type={secret} value={form.fees} placeholder="0" onChange={(fees) => onChange({ fees })} />
          <Field label="Frais de change et virement (€)" value={form.otherFees} placeholder="0" onChange={(otherFees) => onChange({ otherFees })} />
        </div>
        <div className="small">L'impôt se calcule au taux du jour de la vente ; le taux de rapatriement, si tu convertis les dollars plus tard, donne le montant réellement reçu en euros.</div>
      </details>
    </section>
  );
}

function Field({ label, value, placeholder, type = "text", onChange }: { label: string; value: string; placeholder?: string; type?: string; onChange: (value: string) => void }) {
  return (
    <label className="stacked">
      <span className="small">{label}</span>
      <input className="field" type={type} value={value} placeholder={placeholder} onChange={(e) => onChange(e.target.value)} />
    </label>
  );
}

function Results({ result: r, form, format, masked, onChange }: PartProps & { result: Workshop }) {
  const manual = form.order === "manual";
  const gross = Number(r.gross) || 1;
  const share = (value: number) => `${Math.max(0, Math.min(100, (value / gross) * 100))}%`;
  const net = Number(r.net);
  const social = Number(r.socialCharges);
  const high = Number(r.highIncome);
  const fees = Number(r.fees);
  const fx = Number(r.fxGain);
  const taxes = Number(r.incomeTax) + high + social;
  // Nom, montant, signe, début et largeur de la barre, couleur.
  const steps: [string, string, string, string, string, string][] = [
    ["Produit brut", r.gross, "", "0%", share(gross), "sold"],
    ...(fees > 0 ? [["Frais", r.fees, "− ", share(net + taxes), share(fees), "fees"] as [string, string, string, string, string, string]] : []),
    ["Impôt sur le revenu", r.incomeTax, "− ", share(net + social + high), share(Number(r.incomeTax)), "tax"],
    ...(high > 0 ? [["Hauts revenus", r.highIncome, "− ", share(net + social), share(high), "tax"] as [string, string, string, string, string, string]] : []),
    ["Prélèvements sociaux", r.socialCharges, "− ", share(net), share(social), "social"],
    ["Net en poche", r.net, "", "0%", share(net), "net"],
  ];
  const splitGain = r.split ? Number(r.split.gain) : 0;
  const sellsAll = Number(r.quantity) === r.available;
  const best = Math.max(...r.orders.map((o) => Number(o.net)));

  return (
    <>
      {r.warnings.map((message) => (
        <div key={message} className="notice">{message}</div>
      ))}
      {r.available === 0 && <div className="card muted">Aucune action cessible à cette date.</div>}

      <section className="card" aria-label="Du brut au net">
        <h2>Du brut au net</h2>
        {steps.map(([name, value, sign, left, width, kind]) => (
          <div key={name} className="step">
            <span>{name}</span>
            <div className="track">
              <div className={`step-${kind}`} style={{ left, width }} />
            </div>
            <strong>{masked ? "" : sign}{format.eur(value)}</strong>
          </div>
        ))}
        {fx !== 0 && (
          <div className="received">
            <span>Reçu en euros, avec {fx > 0 ? "un gain" : "une perte"} de change de {format.eur(String(Math.abs(fx)))}</span>
            <strong>{format.eur(r.received)}</strong>
          </div>
        )}
      </section>

      <section className="card" aria-label="Détail des impôts">
        <h2>Détail des impôts de cette vente</h2>
        <Line label="Gain d'acquisition imposable" note="valeur au vesting des actions vendues, moins-values déduites" value={format.eur(r.acquisitionGain)} />
        <Line label="Plus-value de cession" note="hausse depuis le vesting, frais déduits" value={format.eur(r.capitalGain)} />
        <Line label="Seuil de 300 000 € encore disponible" note={`avant cette vente, après les ventes déjà faites en ${r.year}`} value={format.eur(r.thresholdLeft)} />
        <hr />
        <Line label="Impôt sur le revenu" note="barème sur le gain, 12,8 % sur la plus-value" value={format.eur(r.incomeTax)} />
        <Line label="Prélèvements sociaux" value={format.eur(r.socialCharges)} />
        {high > 0 && <Line label="CEHR et CDHR" value={format.eur(r.highIncome)} />}
        <hr />
        <div className="row total"><span>Total</span><strong className="down">{format.eur(r.tax)}</strong></div>
        <div className="small">Impôts supplémentaires dus pour {r.year} du fait de cette vente : différence entre l'impôt de l'année avec et sans elle.</div>
      </section>

      <section className="card" aria-label="Lots concernés">
        <h2>Les lots cessibles, dans l'ordre de vente</h2>
        <div className="blocks">
          {r.lots.map((lot) => (
            <div
              key={lot.id}
              className="block"
              style={{ flexGrow: Number(lot.available) }}
              title={`Vesting du ${show.date(lot.vestDate)}${lot.grant ? `, n° ${lot.grant}` : ""} : ${masked ? "••" : `${show.plain(lot.sold)} sur ${show.plain(lot.available)}`}, valeur au vesting ${show.publicEur(lot.vestValueEur)}`}
            >
              <div style={{ width: `${(Number(lot.sold) / Number(lot.available)) * 100}%` }} />
            </div>
          ))}
        </div>
        <div className="small">Un bloc par lot, largeur selon le nombre d'actions. La partie bleue est vendue.</div>
        {manual && (
          <table className="lots">
            <thead>
              <tr><th>Vesting</th><th>Attribution</th><th>Valeur au vesting</th><th>Cessibles</th><th>Vendues</th></tr>
            </thead>
            <tbody>
              {r.lots.map((lot) => (
                <tr key={lot.id}>
                  <td>{show.date(lot.vestDate)}</td>
                  <td>{lot.grant}</td>
                  <td>{show.publicEur(lot.vestValueEur)}</td>
                  <td>{format.qty(lot.available)}</td>
                  <td>
                    <input
                      className="field number"
                      type={masked ? "password" : "text"}
                      inputMode="decimal"
                      aria-label={`Actions vendues du lot du ${show.date(lot.vestDate)}`}
                      placeholder="0"
                      value={form.manual[lot.id] ?? ""}
                      onChange={(e) => onChange({ manual: { ...form.manual, [lot.id]: e.target.value } })}
                    />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>

      {r.curve.length > 1 && <Curve result={r} format={format} />}

      {r.split && (
        <section className="scenarios" aria-label="Scénarios">
          <div className={splitGain <= 1 ? "card best" : "card"}>
            <strong>{sellsAll ? "Tout vendre" : "Vendre"} en {r.year}</strong>
            <div className="scenario-net">{format.eur(r.received)}</div>
            <div className="muted">Impôts {format.eur(r.tax)}</div>
          </div>
          <div className={splitGain > 1 ? "card best" : "card"}>
            <strong>Moitié en {r.year}, moitié en {r.year + 1}</strong>
            <div className="scenario-net">{format.eur(r.split.net)}</div>
            <div className="muted">
              {splitGain > 1
                ? `${format.eur(r.split.gain)} de plus en poche`
                : splitGain < -1
                  ? `${format.eur(String(-splitGain))} de moins en poche`
                  : "Aucun gain à étaler pour cette quantité"}
            </div>
          </div>
        </section>
      )}

      {r.orders.length > 0 && Number(r.quantity) > 0 && (
        <section className="card" aria-label="Selon l'ordre des lots">
          <h2>Selon l'ordre des lots</h2>
          <div className="compare">
            {r.orders.map((o) => (
              <button key={o.order} className={form.order === o.order ? "choice current" : "choice"} onClick={() => onChange({ order: o.order })} aria-pressed={form.order === o.order}>
                <span>{ORDERS.find(([id]) => id === o.order)![1]}</span>
                <strong className={Number(o.net) === best ? "up" : undefined}>{format.eur(o.net)}</strong>
                <span className="small">impôts {format.eur(o.tax)}</span>
              </button>
            ))}
          </div>
        </section>
      )}
      <div className="hint">Estimation, pas un conseil fiscal. Pour la vente en deux fois, le cours et le taux sont supposés identiques et les frais répartis entre les deux ventes.</div>
    </>
  );
}

function Line({ label, note, value }: { label: string; note?: string; value: string }) {
  return (
    <div className="row line">
      <span>{label}{note && <span className="small block-note">{note}</span>}</span>
      <span className="amount">{value}</span>
    </div>
  );
}

function Curve({ result: r, format }: { format: show.Format; result: Workshop }) {
  const end = r.curve[r.curve.length - 1].quantity || 1;
  const values = r.curve.flatMap((p) => [Number(p.net), Number(p.tax)]);
  const ticks = priceTicks(Math.min(0, ...values), Math.max(1, ...values));
  const bottom = ticks[0];
  const top = ticks[ticks.length - 1];
  const x = (n: number) => (n / end) * 1000;
  const y = (value: string) => 165 - ((Number(value) - bottom) / (top - bottom)) * 158;
  const path = (key: "net" | "tax") => r.curve.map((p, i) => `${i ? "L" : "M"}${x(p.quantity).toFixed(1)} ${y(p[key]).toFixed(1)}`).join(" ");
  return (
    <section className="card" aria-label="Net selon la quantité">
      <h2>Net et impôts selon le nombre d'actions</h2>
      <div className="curve-frame">
        <div className="chart-y" aria-hidden="true">
          {ticks.map((t) => <span key={t} style={{ top: `${(y(String(t)) / 165) * 100}%` }}>{format.eur(String(t)).replace(",00", "")}</span>)}
        </div>
      <svg className="curve" viewBox="0 0 1000 165" preserveAspectRatio="none" role="img" aria-label={`Courbes du net et des impôts de 0 à ${end} actions`}>
        <path className="curve-grid" d={ticks.map((t) => `M0 ${y(String(t))}H1000`).join(" ")} />
        <path className="curve-net" d={path("net")} />
        <path className="curve-tax" d={path("tax")} />
        <path className="curve-mark" d={`M${x(Number(r.quantity))} 0V165`} />
        {r.thresholdQuantity !== null && <path className="curve-threshold" d={`M${x(r.thresholdQuantity)} 0V165`} />}
      </svg>
        <div className="curve-x" aria-hidden="true">
          {[0, 0.25, 0.5, 0.75, 1].map((ratio) => <span key={ratio} style={{ left: `${ratio * 100}%` }}>{format.qty(String(Math.round(end * ratio)))}</span>)}
        </div>
        <div className="curve-unit">actions vendues</div>
      </div>
      <div className="legend">
        <span className="key-net">Net</span>
        <span className="key-tax">Impôts</span>
        <span className="key-mark">Ta quantité</span>
        {r.thresholdQuantity !== null && <span className="key-threshold">Pointillés : seuil des 300 000 € de gain d'acquisition</span>}
      </div>
    </section>
  );
}
