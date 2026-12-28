import { useEffect, useState } from "react";
import { confirm } from "@tauri-apps/plugin-dialog";
import { Building2, Plus, SquarePen, Trash2, TriangleAlert } from "lucide-react";
import { api, type Candidate, type Change, type Edited, type Registers, type SaleRow } from "../api";
import * as show from "../format";
import { decimal, shown, Field, Modal } from "./Form";
import { EcbButton } from "./LotForms";
import { useEditor } from "./useEditor";
import { errorText } from "aervorn-ui";

interface Props {
  registers: Registers;
  today: string;
  format: show.Format;
  onEdited: (edited: Edited) => void;
}

export default function Sales({ registers, today, format, onEdited }: Props) {
  /* undefined : fermé ; null : nouvelle vente. */
  const [open, setOpen] = useState<SaleRow | null | undefined>(undefined);
  const { run, error, busy, clear } = useEditor(onEdited);
  const edit = (sale: SaleRow | null | undefined) => {
    clear();
    setOpen(sale);
  };
  const remove = async (sale: SaleRow) => {
    const message = `Supprimer la vente du ${show.date(sale.date)} ?\nLes actions vendues redeviennent disponibles dans leurs lots.`;
    if (await confirm(message, { title: "Vestora", kind: "warning", okLabel: "Supprimer", cancelLabel: "Annuler" })) {
      await run({ kind: "deleteSale", id: sale.id });
    }
  };

  return (
    <main className="main">
      <div className="page-head">
        <button className="button primary" onClick={() => edit(null)}><Plus size={14} /> Nouvelle vente</button>
      </div>
      {error && open === undefined && <p className="notice" role="alert">{error}</p>}
      {!registers.sales.length && <p className="muted">Aucune vente pour l'instant.</p>}
      {registers.sales.map((sale) => (
        <SaleCard key={sale.id} sale={sale} format={format} busy={busy} onEdit={() => edit(sale)} onDelete={() => void remove(sale)} />
      ))}
      {open !== undefined && (
        <SaleForm
          sale={open}
          broker={registers.sales[0]?.broker ?? ""}
          today={today}
          format={format}
          error={error}
          busy={busy}
          onCancel={() => edit(undefined)}
          onSubmit={(change) => void run(change, () => setOpen(undefined))}
        />
      )}
    </main>
  );
}

interface CardProps {
  sale: SaleRow;
  format: show.Format;
  busy: boolean;
  onEdit: () => void;
  onDelete: () => void;
}

function SaleCard({ sale, format, busy, onEdit, onDelete }: CardProps) {
  // Sans cours ou sans taux, la vente reste à compléter.
  const incomplete = sale.grossEur === null;
  const summary = sale.parts
    .map((part) => {
      const label = part.number ? `Attribution n° ${part.number}` : `Attribution du ${show.date(part.date)}`;
      const lots = `${part.lots} ${part.lots > 1 ? "lots" : "lot"}`;
      return sale.parts.length > 1 ? `${label} : ${format.qty(part.quantity)} actions (${lots})` : `${label} (${lots})`;
    })
    .join(" · ");
  const fees = [
    Number(sale.feesUsd) > 0 && `${format.usd(sale.feesUsd)} chez ${sale.broker || "le broker"}`,
    Number(sale.otherFeesEur) > 0 && `${format.eur(sale.otherFeesEur)} de change et virement`,
  ].filter(Boolean);
  const loss = sale.fxGainEur?.startsWith("-") ?? false;
  return (
    <section className={incomplete ? "sale-card incomplete" : "sale-card"}>
      <div className="sale-head">
        <div>
          <div className="sale-title">
            <h2>Vente du {show.date(sale.date)}</h2>
            {sale.broker && <span className="pill" title="Broker de la vente"><Building2 size={13} /> {sale.broker}</span>}
          </div>
          <p className="muted sale-line" title={summary}>{summary || "Aucun lot rattaché"}</p>
        </div>
        <button className={incomplete ? "button warn" : "button"} onClick={onEdit}>
          <SquarePen size={14} /> {incomplete ? "Compléter…" : "Modifier…"}
        </button>
        <button className="icon-button" title="Supprimer la vente" disabled={busy} onClick={onDelete}><Trash2 size={14} /></button>
      </div>
      <div className="sale-tiles">
        <div className="sale-tile"><span>Actions vendues</span><strong>{format.qty(sale.quantity)}</strong></div>
        {incomplete ? (
          <div className="sale-tile missing"><TriangleAlert size={15} /> Cours et taux de vente à compléter</div>
        ) : (
          <>
            <div className="sale-tile"><span>Cours de vente</span><strong>{show.usd(sale.priceUsd)}</strong></div>
            <div className="sale-tile"><span>Taux</span><strong>{show.plain(sale.eurPerUsd)} € / $</strong></div>
            <div className="sale-tile gross" title="Produit brut, avant frais et impôts">
              <span>Produit brut</span><strong>{format.eur(sale.grossEur)}</strong>
            </div>
          </>
        )}
      </div>
      {/* Toujours trois lignes, renseignées ou non : les cartes gardent la même hauteur. */}
      <p className="muted sale-line">Frais : {fees.length > 0 ? fees.join(" · ") : format.eur("0")}</p>
      {sale.repatriationRate && !incomplete && sale.fxGainEur !== null ? (
        <p className={`sale-line ${loss ? "down" : "up"}`}>
          Rapatrié{sale.repatriationDate && ` le ${show.date(sale.repatriationDate)}`} à {show.plain(sale.repatriationRate)} € / $ :{" "}
          {loss ? "perte" : "gain"} de change de {format.eur(sale.fxGainEur.replace("-", ""))}
        </p>
      ) : (
        <p className="muted sale-line">
          {sale.repatriationRate ? "Gain de change : en attente du cours et du taux de vente" : "Rapatriement non renseigné"}
        </p>
      )}
      {sale.note.trim() ? (
        <p className="sale-line" title={sale.note.trim()}><em>« {sale.note.trim()} »</em></p>
      ) : (
        <p className="sale-line"><button className="sale-add" onClick={onEdit}>Éditer la vente pour ajouter une note</button></p>
      )}
    </section>
  );
}

interface FormProps {
  sale: SaleRow | null;
  broker: string;
  today: string;
  format: show.Format;
  error: string;
  busy: boolean;
  onSubmit: (change: Change) => void;
  onCancel: () => void;
}

function SaleForm({ sale, broker: lastBroker, today, format, error, busy, onSubmit, onCancel }: FormProps) {
  const [date, setDate] = useState(sale?.date ?? today);
  const [broker, setBroker] = useState(sale?.broker ?? lastBroker);
  const [price, setPrice] = useState(shown(sale?.priceUsd === "0" ? null : sale?.priceUsd));
  const [rate, setRate] = useState(shown(sale?.eurPerUsd === "0" ? null : sale?.eurPerUsd));
  const [fees, setFees] = useState(shown(sale?.feesUsd));
  const [otherFees, setOtherFees] = useState(shown(sale?.otherFeesEur));
  const [note, setNote] = useState(sale?.note ?? "");
  const [repatriation, setRepatriation] = useState(shown(sale?.repatriationRate));
  const [repatriationDate, setRepatriationDate] = useState(sale?.repatriationDate ?? "");
  const [quantities, setQuantities] = useState<Record<string, string>>(() =>
    Object.fromEntries((sale?.lines ?? []).map((line) => [line.lotId, shown(line.quantity)])),
  );
  const [candidates, setCandidates] = useState<Candidate[]>([]);
  const [total, setTotal] = useState("");
  const [localError, setLocalError] = useState("");

  useEffect(() => {
    let current = true;
    if (date) {
      api.candidates(date, sale?.id ?? null).then((list) => current && setCandidates(list)).catch((e) => setLocalError(errorText(e)));
    }
    return () => {
      current = false;
    };
  }, [date, sale]);

  const distribute = async () => {
    const value = decimal(total);
    if (value === null) return;
    try {
      const shares = await api.allocate(value, date, sale?.id ?? null);
      setQuantities(Object.fromEntries(Object.entries(shares).map(([id, q]) => [id, shown(q)])));
    } catch (e) {
      setLocalError(errorText(e));
    }
  };

  // Seuls les lots proposés à cette date sont enregistrés.
  const used = candidates.flatMap((lot) => {
    const value = decimal(quantities[lot.lotId] ?? "");
    return value !== null && Number(value) > 0 ? [[lot.lotId, value] as const] : [];
  });
  const selected = used.reduce((sum, [, value]) => sum + Number(value), 0);

  return (
    <Modal
      title={sale ? "Modifier la vente" : "Nouvelle vente"}
      large
      error={error || localError}
      canSave={!busy && !!date && decimal(price) !== null && decimal(rate) !== null && used.length > 0}
      onCancel={onCancel}
      onSave={() =>
        onSubmit({
          kind: "saveSale", id: sale?.id ?? null, date, priceUsd: decimal(price)!, eurPerUsd: decimal(rate)!,
          feesUsd: decimal(fees) ?? "0", otherFeesEur: decimal(otherFees) ?? "0", note, broker,
          repatriationRate: decimal(repatriation), repatriationDate: repatriationDate || null,
          quantities: Object.fromEntries(used),
        })
      }
    >
      <div className="pair">
        <Field label="Date de la vente" type="date" value={date} onChange={setDate} />
        <Field label="Broker" value={broker} onChange={setBroker} />
        <Field label="Cours de vente ($)" type="decimal" value={price} onChange={setPrice} autoFocus />
        <Field label="Taux (€ pour 1 $)" type="decimal" value={rate} onChange={setRate}>
          <EcbButton date={date} onRate={(r) => setRate(shown(r))} onError={setLocalError} />
        </Field>
        <Field label="Frais ($)" type="decimal" value={fees} onChange={setFees} />
        <Field label="Autres frais (€)" type="decimal" value={otherFees} onChange={setOtherFees} />
        <Field label="Taux au rapatriement (facultatif)" type="decimal" value={repatriation} onChange={setRepatriation} />
        <Field label="Date du rapatriement" type="date" value={repatriationDate} onChange={setRepatriationDate} />
      </div>
      <Field label="Note" value={note} onChange={setNote} />
      <Field label="Répartir un nombre d'actions, des plus anciennes aux plus récentes" type="decimal" value={total} onChange={setTotal}>
        <button type="button" className="button" onClick={() => void distribute()} disabled={decimal(total) === null}>Répartir</button>
      </Field>
      {candidates.length === 0 ? (
        <p className="notice small">Aucun lot cessible à cette date.</p>
      ) : (
        <table className="lots">
          <thead>
            <tr><th>Vesting</th><th>Attribution</th><th>Disponibles</th><th>Vendues</th><th /></tr>
          </thead>
          <tbody>
            {candidates.map((lot) => (
              <tr key={lot.lotId}>
                <td>
                  {show.date(lot.vestDate)}
                  {lot.missingData && <div className="small">Cours ou taux au vesting manquant</div>}
                </td>
                <td>{lot.grant}</td>
                <td>{format.qty(lot.available)}</td>
                <td>
                  <input
                    className="field"
                    inputMode="decimal"
                    aria-label={`Actions vendues du ${show.date(lot.vestDate)}`}
                    value={quantities[lot.lotId] ?? ""}
                    onChange={(e) => setQuantities((q) => ({ ...q, [lot.lotId]: e.target.value }))}
                  />
                </td>
                <td className="actions">
                  <button type="button" className="button plain" onClick={() => setQuantities((q) => ({ ...q, [lot.lotId]: shown(lot.available) }))}>Tout</button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <p className="small">Total : {format.qty(String(selected))} actions</p>
    </Modal>
  );
}
