import { useState } from "react";
import { api, type GrantRow, type LotRow, type Change } from "../api";
import * as show from "../format";
import { decimal, shown, Field, Modal } from "./Form";
import { errorText } from "aervorn-ui";

interface FormProps {
  error: string;
  busy: boolean;
  onSubmit: (change: Change) => void;
  onCancel: () => void;
}

export function GrantForm({ grant, today, error, busy, onSubmit, onCancel }: FormProps & { grant?: GrantRow; today: string }) {
  const [date, setDate] = useState(grant?.date ?? today);
  const [number, setNumber] = useState(grant?.number ?? "");
  const [shares, setShares] = useState(shown(grant?.shares));
  const [note, setNote] = useState(grant?.note ?? "");
  const value = decimal(shares);
  return (
    <Modal
      title={grant ? "Modifier l'attribution" : "Nouvelle attribution"}
      error={error}
      canSave={!busy && !!date && value !== null}
      onCancel={onCancel}
      onSave={() => onSubmit({ kind: "saveGrant", id: grant?.id ?? null, date, number, shares: value!, note })}
    >
      <Field label="Date d'attribution" type="date" value={date} onChange={setDate} />
      <Field label="Numéro (facultatif)" value={number} onChange={setNumber} autoFocus />
      <Field label="Actions attribuées" type="decimal" value={shares} onChange={setShares} />
      <Field label="Note" value={note} onChange={setNote} />
    </Modal>
  );
}

/** Bouton « Taux BCE » d'un champ de taux. */
export function EcbButton({ date, onRate, onError }: { date: string; onRate: (rate: string) => void; onError: (message: string) => void }) {
  const [busy, setBusy] = useState(false);
  const fetchRate = async () => {
    setBusy(true);
    onError("");
    try {
      onRate(await api.ecbRate(date));
    } catch (e) {
      onError(`Taux BCE indisponible : ${errorText(e)}`);
    } finally {
      setBusy(false);
    }
  };
  return (
    <button type="button" className="button" disabled={busy || !date} onClick={() => void fetchRate()}>
      Taux BCE
    </button>
  );
}

export function LotForm({ grant, lot, today, error, busy, onSubmit, onCancel }: FormProps & { grant: GrantRow; lot?: LotRow; today: string }) {
  const [date, setDate] = useState(lot?.date ?? today);
  const [quantity, setQuantity] = useState(shown(lot?.quantity));
  const [price, setPrice] = useState(shown(lot?.fmvUsd));
  const [rate, setRate] = useState(shown(lot?.eurPerUsd));
  const [rateError, setRateError] = useState("");
  const q = decimal(quantity);
  return (
    <Modal
      title={lot ? "Modifier le lot" : "Nouveau lot"}
      error={error || rateError}
      canSave={!busy && !!date && q !== null}
      onCancel={onCancel}
      onSave={() =>
        onSubmit({
          kind: "saveLot", grantId: grant.id, id: lot?.id ?? null, date, quantity: q!,
          fmvUsd: decimal(price), eurPerUsd: decimal(rate),
        })
      }
    >
      <Field label="Date du vesting" type="date" value={date} onChange={setDate} />
      <Field label="Quantité" type="decimal" value={quantity} onChange={setQuantity} autoFocus />
      <Field label="Cours au vesting ($)" type="decimal" value={price} onChange={setPrice} placeholder="vide si à venir" />
      <Field label="Taux (€ pour 1 $)" type="decimal" value={rate} onChange={setRate} placeholder="vide si à venir">
        <EcbButton date={date} onRate={(r) => setRate(shown(r))} onError={setRateError} />
      </Field>
      {lot?.hasSales && (
        <p className="notice small">Ce lot a des ventes : les modifier changera l'impôt calculé sur celles-ci.</p>
      )}
    </Modal>
  );
}

export function ScheduleForm({ grant, error, busy, onSubmit, onCancel }: FormProps & { grant: GrantRow }) {
  const remaining = Number(grant.shares) - Number(grant.lotsTotal);
  const nextYear = `${Number(grant.date.slice(0, 4)) + 1}${grant.date.slice(4)}`.replace("-02-29", "-02-28");
  const [total, setTotal] = useState(remaining > 0 ? shown(String(remaining)) : "");
  const [first, setFirst] = useState(nextYear);
  const [percent, setPercent] = useState("25");
  const [quarters, setQuarters] = useState("12");
  const values = { total: decimal(total), percent: decimal(percent), quarters: /^\d+$/.test(quarters) ? Number(quarters) : null };
  return (
    <Modal
      title="Calendrier de vesting"
      error={error}
      canSave={!busy && !!first && values.total !== null && values.percent !== null && values.quarters !== null && values.quarters <= 40}
      onCancel={onCancel}
      onSave={() =>
        onSubmit({
          kind: "addSchedule", grantId: grant.id, total: values.total!, firstDate: first,
          firstPercent: values.percent!, quarters: values.quarters!,
        })
      }
    >
      <p className="small">Un premier vesting plus gros, puis un vesting par trimestre. Les dates déjà saisies sont gardées.</p>
      <Field label="Actions à répartir" type="decimal" value={total} onChange={setTotal} autoFocus />
      <Field label="Premier vesting" type="date" value={first} onChange={setFirst} />
      <div className="pair">
        <Field label="Part du premier vesting (%)" type="decimal" value={percent} onChange={setPercent} />
        <Field label="Vestings trimestriels ensuite" type="decimal" value={quarters} onChange={setQuarters} />
      </div>
    </Modal>
  );
}

/** Saisie d'après le relevé : cours et taux appliqués à tous les lots d'une date. */
export function VestEntryForm({ grants, today, format, error, busy, onSubmit, onCancel }: FormProps & { grants: GrantRow[]; today: string; format: show.Format }) {
  const lots = grants.flatMap((grant) => grant.lots.map((lot) => ({ ...lot, grant: grant.number })));
  const past = lots.filter((lot) => lot.date <= today).map((lot) => lot.date).sort();
  const missing = lots.filter((lot) => lot.date <= today && !(lot.fmvUsd && lot.eurPerUsd)).map((lot) => lot.date).sort();
  const at = (day: string) => lots.filter((lot) => lot.date === day);
  const common = (day: string, key: "fmvUsd" | "eurPerUsd") => {
    const values = new Set(at(day).map((lot) => lot[key]).filter(Boolean));
    return values.size === 1 ? shown([...values][0]) : "";
  };
  const suggested = missing[0] ?? past[past.length - 1] ?? today;
  const [date, setDate] = useState(suggested);
  const [mode, setMode] = useState<"price" | "amount">("price");
  const [price, setPrice] = useState(() => common(suggested, "fmvUsd"));
  const [amount, setAmount] = useState("");
  const [quantity, setQuantity] = useState("");
  const [rate, setRate] = useState(() => common(suggested, "eurPerUsd"));
  const [ecb, setEcb] = useState("");
  const [rateError, setRateError] = useState("");
  const concerned = at(date);
  const changeDate = (day: string) => {
    setDate(day);
    setMode("price");
    setPrice(common(day, "fmvUsd"));
    setRate(common(day, "eurPerUsd"));
    setEcb("");
    setAmount("");
    setQuantity("");
  };
  const ready = mode === "price" ? decimal(price) !== null : decimal(amount) !== null && decimal(quantity) !== null;
  const replaced = concerned.filter(
    (lot) =>
      (lot.fmvUsd && mode === "price" && decimal(price) !== null && Number(lot.fmvUsd) !== Number(decimal(price))) ||
      (lot.eurPerUsd && decimal(rate) !== null && Number(lot.eurPerUsd) !== Number(decimal(rate))),
  ).length;
  return (
    <Modal
      title="Saisir un vesting"
      error={error || rateError}
      canSave={!busy && concerned.length > 0 && ready && decimal(rate) !== null}
      onCancel={onCancel}
      onSave={() =>
        onSubmit({
          kind: "vestEntry", date,
          fmvUsd: mode === "price" ? decimal(price) : null,
          amountUsd: mode === "amount" ? decimal(amount) : null,
          quantity: mode === "amount" ? decimal(quantity) : null,
          eurPerUsd: decimal(rate)!,
          fromEcb: ecb !== "" && rate === ecb,
        })
      }
    >
      <Field label="Date du vesting" type="date" value={date} onChange={changeDate} />
      {concerned.length === 0 ? (
        <p className="notice small">Aucun lot à cette date.</p>
      ) : (
        <p className="small">
          {concerned.map((lot) => `${lot.grant ? `n° ${lot.grant} : ` : ""}${format.qty(lot.quantity)} actions`).join(" · ")}
        </p>
      )}
      <div className="orders">
        <button type="button" className="chip" aria-pressed={mode === "price"} onClick={() => setMode("price")}>Le relevé donne le cours</button>
        <button type="button" className="chip" aria-pressed={mode === "amount"} onClick={() => setMode("amount")}>Le montant et la quantité</button>
      </div>
      {mode === "price" ? (
        <Field label="Cours ($)" type="decimal" value={price} onChange={setPrice} autoFocus />
      ) : (
        <div className="pair">
          <Field label="Montant ($)" type="decimal" value={amount} onChange={setAmount} autoFocus />
          <Field label="Quantité" type="decimal" value={quantity} onChange={setQuantity} />
        </div>
      )}
      <Field label="Taux (€ pour 1 $)" type="decimal" value={rate} onChange={setRate}>
        <EcbButton date={date} onRate={(r) => { setRate(shown(r)); setEcb(shown(r)); }} onError={setRateError} />
      </Field>
      {replaced > 0 && (
        <p className="notice small">
          {replaced > 1 ? `${replaced} lots ont` : "1 lot a"} déjà des valeurs différentes, qui seront remplacées.
        </p>
      )}
    </Modal>
  );
}
