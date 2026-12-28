import { useCallback, useEffect, useState } from "react";
import { confirm } from "@tauri-apps/plugin-dialog";
import { api, type Check, type Edited, type Reference, type Scope, type Verification } from "../api";
import * as show from "../format";
import { decimal, Field, Modal } from "./Form";
import { errorText } from "aervorn-ui";

const REFERENCES: Record<Reference, string> = {
  delivery: "Clôture de livraison (J à J+3)",
  close: "Clôture du jour",
  previousClose: "Clôture de la veille",
  open: "Ouverture du jour",
  midpoint: "Moyenne plus haut / plus bas",
  nextClose: "Clôture du lendemain",
};

const DEFAULTS = { reference: "delivery" as Reference, price: "0,5", rate: "0,2" };
const KEY = "lots.verification";

function settings(): typeof DEFAULTS {
  try {
    return { ...DEFAULTS, ...JSON.parse(localStorage.getItem(KEY) ?? "{}") };
  } catch {
    return DEFAULTS;
  }
}

const offset = (value: number) => (value === 0 ? "J" : value > 0 ? `J+${value}` : `J−${-value}`);

interface Props {
  onEdited: (edited: Edited) => void;
  onClose: () => void;
}

export default function Verify({ onEdited, onClose }: Props) {
  const [values, setValues] = useState(settings);
  const [notes, setNotes] = useState<string[] | null>(null);
  const [report, setReport] = useState<Verification | null>(null);
  const [gapsOnly, setGapsOnly] = useState(false);
  const [replaced, setReplaced] = useState(0);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const options = useCallback(
    () => ({
      reference: values.reference,
      priceTolerance: decimal(values.price) ?? "0",
      rateTolerance: decimal(values.rate) ?? "0",
    }),
    [values],
  );

  useEffect(() => {
    api.loadReferences().then(setNotes).catch((e) => setError(errorText(e)));
  }, []);

  useEffect(() => {
    try {
      localStorage.setItem(KEY, JSON.stringify(values));
    } catch {
      /* un confort seulement */
    }
    if (notes === null) return;
    let current = true;
    api.verification(options()).then((value) => current && setReport(value)).catch((e) => setError(errorText(e)));
    return () => {
      current = false;
    };
  }, [values, notes, options, replaced]);

  const replace = async (checks: Check[], scope: Scope) => {
    setBusy(true);
    setError("");
    try {
      const done = await api.replaceReferences(options(), checks.map((c) => c.date), scope);
      onEdited(done.edited);
      setReplaced((n) => n + done.report);
    } catch (e) {
      setError(errorText(e));
    } finally {
      setBusy(false);
    }
  };

  const bulk = async (scope: "price" | "rate", checks: Check[]) => {
    const message =
      scope === "rate"
        ? `Remplacer les taux en écart par le taux BCE (${checks.length} dates) ?`
        : `Remplacer les cours en écart par la référence (${checks.length} dates) ?\nLe cours retenu par le broker est la valeur officielle : vérifie que la règle choisie est la sienne.`;
    if (await confirm(message, { title: "Vestora", kind: "warning", okLabel: "Remplacer", cancelLabel: "Annuler" })) {
      await replace(checks, scope);
    }
  };

  const checks = report?.checks ?? [];
  const hasGap = (c: Check) => c.inconsistent || c.priceOut || c.rateOut;
  const gaps = checks.filter(hasGap).length;
  const compared = checks.filter((c) => c.referencePrice !== null || c.referenceRate !== null).length;
  const rates = checks.filter((c) => c.canReplaceRate);
  const prices = checks.filter((c) => c.canReplacePrice);
  const matching = report?.matches.filter(([, count]) => count > 0) ?? [];

  return (
    <Modal title="Vérification des cours et des taux" large="full" error={error} canSave={false} onCancel={onClose}>
      {!report ? (
        !error && <p className="muted">Récupération des valeurs de référence…</p>
      ) : (
        <>
          {notes?.map((note) => <p key={note} className="notice small">{note}</p>)}
          <div className="verify-controls">
            <label className="input">
              <span>Cours de référence</span>
              <select
                className="field"
                value={values.reference}
                onChange={(e) => setValues((v) => ({ ...v, reference: e.target.value as Reference }))}
              >
                {Object.entries(REFERENCES).map(([id, label]) => <option key={id} value={id}>{label}</option>)}
              </select>
            </label>
            <Field label="Tolérance cours (%)" type="decimal" value={values.price} onChange={(price) => setValues((v) => ({ ...v, price }))} />
            <Field label="Tolérance taux (%)" type="decimal" value={values.rate} onChange={(rate) => setValues((v) => ({ ...v, rate }))} />
            <button type="button" className="button plain" onClick={() => setValues(DEFAULTS)}>Valeurs par défaut</button>
          </div>
          <div className="page-head">
            <span className="page-summary">
              {checks.length === 0 ? "Aucun lot valorisé à vérifier." : compared === 0 && gaps === 0 ? `${checks.length} dates · aucune référence disponible` : `${compared} dates vérifiées sur ${checks.length} · ${gaps === 0 ? "aucun écart" : `${gaps} avec écart`}`}
              {replaced > 0 && <span className="up"> · {replaced} {replaced > 1 ? "lots mis à jour" : "lot mis à jour"}</span>}
            </span>
            <label className="check">
              <input type="checkbox" checked={gapsOnly} onChange={(e) => setGapsOnly(e.target.checked)} /> Écarts seulement
            </label>
            <button type="button" className="button" disabled={busy || !rates.length} onClick={() => void bulk("rate", rates)}>
              Remplacer les taux ({rates.length})
            </button>
            <button type="button" className="button" disabled={busy || !prices.length} onClick={() => void bulk("price", prices)}>
              Remplacer les cours ({prices.length})
            </button>
          </div>
          <table className="lots">
            <thead>
              <tr>
                <th>Vesting</th><th>Attributions</th><th>Cours saisi</th><th>Référence</th><th>Écart</th>
                <th>Clôture identique</th><th>Taux saisi</th><th>BCE</th><th>Écart</th><th />
              </tr>
            </thead>
            <tbody>
              {checks.filter((c) => !gapsOnly || hasGap(c)).map((c) => (
                <tr key={c.date}>
                  <td title={c.operationDate === c.date ? undefined : `Opération le ${show.date(c.operationDate)}`}>{show.date(c.date)}</td>
                  <td className="small">{c.grants.join(", ") || show.count(c.lotCount, "lot")}</td>
                  {c.inconsistent ? (
                    <td colSpan={7} className="warning-cell">Valeurs différentes selon les lots de cette date</td>
                  ) : (
                    <>
                      <td>{show.usd(c.price)}</td>
                      <td>{show.usd(c.referencePrice)}</td>
                      <td className={c.priceGap === null ? "" : c.priceOut ? "gap-out" : "up"}>{c.priceGap === null ? "—" : show.percent(c.priceGap)}</td>
                      <td>{c.closeOffset === null ? "—" : offset(c.closeOffset)}</td>
                      <td>{c.rate ? show.plain(c.rate) : "—"}</td>
                      <td>{c.referenceRate ? show.plain(c.referenceRate) : "—"}</td>
                      <td className={c.rateGap === null ? "" : c.rateOut ? "gap-out" : "up"}>{c.rateGap === null ? "—" : show.percent(c.rateGap)}</td>
                    </>
                  )}
                  <td className="actions">
                    {(c.canReplacePrice || c.canReplaceRate) && (
                      <button
                        type="button"
                        className="button"
                        disabled={busy}
                        onClick={() => void replace([c], c.canReplacePrice && c.canReplaceRate ? "both" : c.canReplacePrice ? "price" : "rate")}
                      >
                        Remplacer {c.canReplacePrice && c.canReplaceRate ? "les deux" : c.canReplacePrice ? "le cours" : "le taux"}
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {report.comparable > 0 && (
            <p className="small">
              {matching.length
                ? `Correspondance de tes cours, à 0,05 % près : ${matching.map(([r, n]) => `${REFERENCES[r]} : ${n}/${report.comparable}`).join(" · ")}`
                : "Aucune référence ne correspond à tes cours à 0,05 % près."}
            </p>
          )}
          <p className="small">Un vesting tombant un week-end est traité le lundi suivant. Le broker valorise les actions à la clôture de leur jour de livraison, entre J et J+3.</p>
        </>
      )}
    </Modal>
  );
}
