import { useEffect, useState } from "react";
import { api, type CalendarPreview, type Edited, type ImportReport, type PricePreview } from "../api";
import * as show from "../format";
import { Modal } from "./Form";
import { errorText } from "aervorn-ui";

interface Props {
  path: string;
  onEdited: (edited: Edited) => void;
  onClose: () => void;
}

/** Aperçu lu à l'ouverture, puis compte rendu de l'import. */
function useImport<P, R>(
  path: string,
  preview: (path: string) => Promise<P>,
  apply: (path: string) => Promise<{ report: R; edited: Edited }>,
  onEdited: (edited: Edited) => void,
) {
  const [plan, setPlan] = useState<P | null>(null);
  const [report, setReport] = useState<R | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    preview(path).then(setPlan).catch((e) => setError(errorText(e)));
  }, [path, preview]);
  const run = async () => {
    setBusy(true);
    setError("");
    try {
      const done = await apply(path);
      onEdited(done.edited);
      setReport(done.report);
    } catch (e) {
      setError(errorText(e));
    } finally {
      setBusy(false);
    }
  };
  return { plan, report, error, busy, run };
}

const Warnings = ({ list }: { list: string[] }) => (
  <>
    {list.map((warning) => (
      <p key={warning} className="notice small">{warning}</p>
    ))}
  </>
);

export function CalendarImportModal({ path, format, onEdited, onClose }: Props & { format: show.Format }) {
  const { plan, report, error, busy, run } = useImport<CalendarPreview, ImportReport>(
    path, api.previewCalendar, api.importCalendar, onEdited,
  );
  return (
    <Modal
      title={report ? "Import terminé" : "Importer le calendrier"}
      large
      error={error}
      canSave={!busy && !!plan?.canImport}
      saveLabel="Importer"
      onSave={report ? undefined : () => void run()}
      onCancel={onClose}
    >
      {report ? (
        <>
          <p>Ajouté : {show.count(report.grantsCreated, "attribution")}, {show.count(report.lotsCreated, "lot")}, {show.count(report.salesCreated, "vente")}.</p>
          {report.skippedGrants.length > 0 && <p className="small">Attributions déjà présentes : {report.skippedGrants.join(", ")}</p>}
          {report.skippedSales.length > 0 && <p className="small">Ventes déjà présentes : {report.skippedSales.map(show.date).join(", ")}</p>}
          {report.unmatchedSaleLines > 0 && <p className="notice small">{show.count(report.unmatchedSaleLines, "ligne de vente n'a pas trouvé son lot", "lignes de vente n'ont pas trouvé leur lot")}.</p>}
          {report.salesCreated > 0 && <p className="notice small">Complète maintenant le cours et le taux de chaque vente dans l'écran Ventes.</p>}
        </>
      ) : !plan ? (
        !error && <p className="muted">Lecture du fichier…</p>
      ) : (
        <>
          <p>{show.count(plan.grants.length, "attribution")}, {show.count(plan.lotCount, "lot")} dont {plan.pricedCount} avec cours et taux, {show.count(plan.sales.length, "vente")} à créer.</p>
          <p className="small">Les valeurs sont reprises telles qu'affichées dans Excel : affiche plus de décimales avant l'export pour éviter des écarts.</p>
          <table className="lots">
            <thead><tr><th>Attribution</th><th>Numéro</th><th>Actions</th><th>Lots</th><th /></tr></thead>
            <tbody>
              {plan.grants.map((grant, index) => (
                <tr key={index}>
                  <td>{show.date(grant.date)}</td>
                  <td>{grant.number || "—"}</td>
                  <td>{format.qty(grant.shares)}</td>
                  <td>{grant.lots}</td>
                  <td className="small">{grant.existing ? "Déjà présente, ignorée" : grant.mismatch ? "Écart de total" : ""}</td>
                </tr>
              ))}
            </tbody>
          </table>
          {plan.sales.map((sale) => (
            <p key={sale.date} className="small">Vente du {show.date(sale.date)} : {format.qty(sale.quantity)} actions, {show.count(sale.lots, "lot")}</p>
          ))}
          <Warnings list={plan.warnings} />
        </>
      )}
    </Modal>
  );
}

export function PriceImportModal({ path, onEdited, onClose }: Props) {
  const { plan, report, error, busy, run } = useImport<PricePreview, number>(path, api.previewPrices, api.importPrices, onEdited);
  return (
    <Modal
      title={report === null ? "Importer des cours de vesting" : "Cours mis à jour"}
      large
      error={error}
      canSave={!busy && !!plan && plan.changes > 0}
      saveLabel="Appliquer"
      onSave={report === null ? () => void run() : undefined}
      onCancel={onClose}
    >
      {report !== null ? (
        <p>{show.count(report, "lot mis à jour", "lots mis à jour")}.</p>
      ) : !plan ? (
        !error && <p className="muted">Lecture du fichier…</p>
      ) : (
        <>
          <p>{show.count(plan.rows.length, "date")} dans le fichier, {show.count(plan.changes, "lot")} à modifier.</p>
          <table className="lots">
            <thead><tr><th>Vesting</th><th>Lots</th><th>Cours actuel</th><th>Nouveau cours</th><th /></tr></thead>
            <tbody>
              {plan.rows.map((row) => (
                <tr key={row.date}>
                  <td>{show.date(row.date)}</td>
                  <td>{row.lots}</td>
                  <td>{row.current.map(show.usd).join(" / ") || "—"}</td>
                  <td>{show.usd(row.price)}</td>
                  <td className="small">{row.lots === 0 ? "Aucun lot à cette date" : row.changes === 0 ? "Déjà à jour" : ""}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="small">Le cours remplace celui de tous les lots de la date. Les taux ne changent pas ; les ventes de ces lots seront recalculées.</p>
          <Warnings list={plan.warnings} />
        </>
      )}
    </Modal>
  );
}
