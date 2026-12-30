import { useState } from "react";
import { confirm, open as pickFile } from "@tauri-apps/plugin-dialog";
import { Calculator, FileUp, ListChecks, Mail, Plus, Stamp, Trash2, Users, CircleCheck } from "lucide-react";
import { taxApi, type IncomeScreen, type Notice, type ProfileField, type ReadDeclaration } from "../api";
import { count, publicEur, type Format } from "../format";
import { decimal, Modal } from "./Form";
import { useDraft } from "../drafts";
import { Line, NumberField, PageHead, Panel, useScreen, type Run, type ScreenProps } from "./Household";
import { errorText } from "aervorn-ui";

type Pending =
  | { kind: "declaration"; read: ReadDeclaration }
  | { kind: "notice"; year: number; notice: Notice };

export default function Income({ format, masked, onEdited }: ScreenProps) {
  const { data, setYear, failure, editor } = useScreen(taxApi.income, onEdited);
  const [pending, setPending] = useState<Pending | null>(null);
  const [importError, setImportError] = useState("");

  if (!data) {
    return (
      <main className="main">
        {failure && <p className="error">{failure}</p>}
      </main>
    );
  }

  const read = async (kind: Pending["kind"]) => {
    setImportError("");
    const path = await pickFile({ filters: [{ name: "PDF", extensions: ["pdf"] }] });
    if (typeof path !== "string") return;
    try {
      editor.clear();
      setPending(
        kind === "declaration"
          ? { kind, read: await taxApi.readDeclaration(path, data.year) }
          : { kind, ...(await taxApi.readNotice(path, data.year)) },
      );
    } catch (e) {
      setImportError(errorText(e));
    }
  };

  const applied = (year: number) => () => {
    setPending(null);
    setYear(year);
  };

  return (
    <main className="main">
      <PageHead years={data.years} year={data.year} onYear={setYear} />
      <p className="muted intro">
        Les cases de ta déclaration, hors ventes d'actions : l'app calcule elle-même les abattements, réductions et
        crédits qu'elles donnent.
      </p>
      <div className="imports">
        <button className="button" onClick={() => void read("declaration")}><FileUp size={15} /> Importer la déclaration…</button>
        <button className="button" onClick={() => void read("notice")}><Mail size={15} /> Importer l'avis d'imposition…</button>
      </div>
      {(importError || (!pending && editor.error)) && <p className="notice" role="alert">{importError || editor.error}</p>}

      <div className="panels">
        <Panel title="Foyer" icon={<Users size={16} />} tone="input">
          <HouseholdCard key={data.year} data={data} format={format} masked={masked} run={editor.run} />
        </Panel>
        <Panel title="Ce que l'app en déduit" icon={<Calculator size={16} />} tone="result">
          <SummaryCard data={data} format={format} />
        </Panel>
        <Panel title="Comparaison avec l'avis" icon={<Stamp size={16} />} tone="result">
          <ComparisonCard data={data} format={format} />
        </Panel>
      </div>

      <Panel title="Cases de la déclaration" icon={<ListChecks size={16} />} tone="input">
        <BoxesEditor key={data.year} data={data} masked={masked} run={editor.run} />
      </Panel>

      {pending?.kind === "declaration" && (
        <DeclarationPreview
          read={pending.read}
          format={format}
          error={editor.error}
          busy={editor.busy}
          onCancel={() => setPending(null)}
          onApply={(replace) => {
            const { preview, boxes } = pending.read;
            void editor.run(
              {
                kind: "applyDeclaration", year: preview.year, boxes, replace,
                advanceReceived: preview.advanceReceived, children: preview.children,
              },
              applied(preview.year),
            );
          }}
        />
      )}
      {pending?.kind === "notice" && (
        <NoticePreview
          year={pending.year}
          notice={pending.notice}
          format={format}
          error={editor.error}
          busy={editor.busy}
          onCancel={() => setPending(null)}
          onApply={() => void editor.run({ kind: "applyNotice", year: pending.year, notice: pending.notice }, applied(pending.year))}
        />
      )}
    </main>
  );
}

interface CardProps {
  data: IncomeScreen;
  format: Format;
}

function HouseholdCard({ data, format, masked, run }: CardProps & { masked: boolean; run: Run }) {
  const h = data.household;
  const set = (field: ProfileField) => (value: string | null) =>
    void run({ kind: "setProfile", year: data.year, field, value });
  const suggestion = (value: string | null, field: ProfileField) =>
    value !== null && (
      <div className="suggestion">
        <span className="small">Estimation de l'app : {format.eur(value)}</span>
        <button className="chip" onClick={() => set(field)(value)}>Reprendre</button>
      </div>
    );
  return (
    <>
      <NumberField label="Nombre de parts" value={h.parts} unit="parts" onCommit={set("parts")} />
      <label className="check left">
        <input type="checkbox" checked={h.isCouple} onChange={(e) => set("isCouple")(e.target.checked ? "1" : "0")} />
        Couple soumis à imposition commune
      </label>
      <div className="stepper">
        <span>Enfants à charge : {h.children}</span>
        <button className="chip" disabled={h.children <= 0} onClick={() => set("children")(String(h.children - 1))}>−</button>
        <button className="chip" disabled={h.children >= 12} onClick={() => set("children")(String(h.children + 1))}>+</button>
      </div>
      <NumberField label="Avance de 60 % reçue en janvier" value={h.advanceReceived} unit="€" masked={masked} onCommit={set("advanceReceived")} />
      <hr />
      <strong>Revenu fiscal de référence des années précédentes</strong>
      <NumberField label={`Année ${data.year - 1}`} value={h.priorReferenceIncome1} unit="€" masked={masked} onCommit={set("priorReferenceIncome1")} />
      {suggestion(h.estimate1, "priorReferenceIncome1")}
      <NumberField label={`Année ${data.year - 2}`} value={h.priorReferenceIncome2} unit="€" masked={masked} onCommit={set("priorReferenceIncome2")} />
      {suggestion(h.estimate2, "priorReferenceIncome2")}
      <p className="small foot">
        Le revenu fiscal de référence des deux années précédentes sert au lissage de la contribution sur les hauts
        revenus. Il se remplit seul avec les avis importés ; sinon, l'app propose son estimation à partir des cases de
        ces années.
      </p>
    </>
  );
}

function SummaryCard({ data, format }: CardProps) {
  const s = data.summary;
  return (
    <>
      {s.salary1Gross && <Line label="Salaires déclarant 1" value={format.eur(s.salary1Gross)} note={`abattement de 10 % : − ${format.eur(s.salary1Deduction)}`} />}
      {s.salary2Gross && <Line label="Salaires déclarant 2" value={format.eur(s.salary2Gross)} note={`abattement de 10 % : − ${format.eur(s.salary2Deduction)}`} />}
      {s.otherIncome && <Line label="Autres revenus au barème" value={format.eur(s.otherIncome)} />}
      {s.deductions && <Line label="Charges déductibles" value={format.eur(s.deductions)} kind="deduction" />}
      <Line label="Revenu imposable hors ventes" value={format.eur(s.netTaxableIncome)} kind="subtotal" />
      {s.flatIncome && <Line label="Revenus de capitaux à 12,8 %" value={format.eur(s.flatIncome)} note={`prélèvements sociaux sur ${format.eur(s.socialBase)}`} />}
      <hr />
      {s.donations && <Line label="Dons" value={format.eur(s.donations)} note="réduction de 75 % ou 66 %" />}
      {s.childcare && (
        <Line
          label="Frais de garde déclarés"
          value={format.eur(s.childcare)}
          note={`retenus ${format.eur(s.childcareRetained)} (plafond de ${publicEur(s.childcareCap)} par enfant), crédit de 50 %`}
        />
      )}
      {s.homeEmployment && <Line label="Emploi à domicile" value={format.eur(s.homeEmployment)} note="crédit de 50 %" />}
      <Line label="Réductions retenues" value={format.eur(s.reductionsUsed)} />
      <Line label="Crédits d'impôt" value={format.eur(s.credits)} note="garde, emploi à domicile, impôt étranger, prélèvement déjà versé" />
      <Line label="Prélèvement à la source payé" value={format.eur(s.withholding)} />
    </>
  );
}

function ComparisonCard({ data, format }: CardProps) {
  if (!data.comparison) {
    return (
      <p className="muted">
        Importe l'avis d'imposition de cette année pour comparer, ligne par ligne, le calcul de l'app avec le vrai.
      </p>
    );
  }
  return (
    <>
      <table className="compare-table">
        <thead>
          <tr><th /><th>App</th><th>Avis</th><th>Écart</th></tr>
        </thead>
        <tbody>
          {data.comparison.map((row) => (
            <tr key={row.label} className={row.bold ? "bold" : ""}>
              <th scope="row">{row.label}</th>
              <td>{format.eur(row.app)}</td>
              <td>{format.eur(row.notice)}</td>
              <td>
                {row.ok ? <CircleCheck size={14} className="up" aria-label="Identique" />
                  : row.gap !== null && <span className="gap-out">{format.eur(row.gap)}</span>}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <p className="small foot">
        {data.hasSales
          ? "Les ventes d'actions sont calculées avec les cours de tes relevés : un écart sur le revenu imposable vient souvent de là (montants déclarés à l'époque différents)."
          : "Aucune vente d'actions cette année-là."}
      </p>
    </>
  );
}

function BoxesEditor({ data, masked, run }: { data: IncomeScreen; masked: boolean; run: Run }) {
  const [code, setCode] = useState("");
  const [amount, setAmount] = useState("");
  const [kind, setKind] = useState("otherIncome");
  const [note, setNote] = useState("");
  useDraft(!!(code || amount || note));
  const normalized = code.trim().toUpperCase();
  const valid = /^[0-9][A-Z]{2}$/.test(normalized);
  const known = data.catalog.find((entry) => entry.code === normalized);
  const value = decimal(amount);

  const add = () => {
    if (!valid || value === null || known?.computed) return;
    void run(
      { kind: "saveBox", year: data.year, code: normalized, amount: value, customKind: known ? null : kind, note: known ? "" : note },
      () => {
        setCode("");
        setAmount("");
        setNote("");
      },
    );
  };

  const remove = async (code: string) => {
    if (await confirm(`Retirer la case ${code} de ${data.year} ?`, { title: "Vestora", kind: "warning", okLabel: "Retirer", cancelLabel: "Annuler" })) {
      await run({ kind: "deleteBox", year: data.year, code });
    }
  };

  return (
    <>
      {data.boxCount === 0 && (
        <p className="muted">Aucune case. Importe ta déclaration (bouton en haut) ou ajoute les cases une à une.</p>
      )}
      {data.sections.map((section) => (
        <div key={section.title} className="box-section">
          <h3>{section.title}</h3>
          {section.boxes.map((box) => (
            <div key={box.code} className="box-row">
              <span className="box-code">{box.code}</span>
              <span className="box-label">
                {box.label}
                {box.kindLabel && <small>{box.kindLabel}</small>}
              </span>
              <NumberField
                label=""
                name={`Montant de la case ${box.code}`}
                value={box.amount}
                unit="€"
                masked={masked}
                onCommit={(next) =>
                  void run({ kind: "saveBox", year: data.year, code: box.code, amount: next ?? "0", customKind: null, note: "" })
                }
              />
              <button className="button plain" onClick={() => void remove(box.code)}>
                <Trash2 size={14} /> Retirer
              </button>
            </div>
          ))}
        </div>
      ))}
      <hr />
      <div className="box-add">
        <input className="field code" aria-label="Code de la case" placeholder="ex. 7UF" value={code} maxLength={3} onChange={(e) => setCode(e.target.value)} />
        <span className="box-label muted">{known?.label}</span>
        {!known && valid && (
          <>
            <input className="field title" aria-label="Intitulé" placeholder="intitulé" value={note} onChange={(e) => setNote(e.target.value)} />
            <select className="button" aria-label="Rôle de la case" value={kind} onChange={(e) => setKind(e.target.value)}>
              {data.kinds.map((k) => <option key={k.id} value={k.id}>{k.label}</option>)}
            </select>
          </>
        )}
        <input
          className="field amount-input"
          aria-label="Montant"
          inputMode="decimal"
          placeholder="montant"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          onKeyDown={(e) => e.key === "Enter" && add()}
        />
        <span className="muted">€</span>
        <button className="button primary" disabled={!valid || value === null || known?.computed} onClick={add}>
          <Plus size={14} /> Ajouter la case
        </button>
      </div>
      {known?.computed && (
        <p className="small warning">Case de vente d'actions : l'app la calcule à partir de tes ventes, inutile de la saisir.</p>
      )}
    </>
  );
}

interface PreviewProps {
  format: Format;
  error: string;
  busy: boolean;
  onCancel: () => void;
}

function DeclarationPreview({ read, format, error, busy, onCancel, onApply }: PreviewProps & {
  read: ReadDeclaration;
  onApply: (replace: boolean) => void;
}) {
  const [replace, setReplace] = useState(true);
  const p = read.preview;
  return (
    <Modal title={`Déclaration des revenus ${p.year}`} large error={error} canSave={!busy} onCancel={onCancel} onSave={() => onApply(replace)}>
      <p className="muted">{count(p.boxes.length, "case trouvée", "cases trouvées")}. Vérifie-les avant de les enregistrer.</p>
      <table className="lots">
        <tbody>
          {p.boxes.map((box) => (
            <tr key={box.code}>
              <td><span className="box-code">{box.code}</span></td>
              <td>{box.label}</td>
              <td className="small">
                {box.previous !== null ? <span className="warning-cell">avant {format.eur(box.previous)}</span>
                  : box.new && <span className="up">nouvelle</span>}
              </td>
              <td className="number">{format.eur(box.amount)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {p.skipped.length > 0 && (
        <p className="muted">
          Écartées, car calculées à partir de tes ventes : {p.skipped.map((b) => `${b.code} (${format.eur(b.amount)})`).join(", ")}
        </p>
      )}
      {p.advanceReceived !== null && <p>Avance de 60 % reçue en janvier : {format.eur(p.advanceReceived)}</p>}
      {p.children !== null && <p>Enfants à charge : {p.children}</p>}
      <label className="check left">
        <input type="checkbox" checked={replace} onChange={(e) => setReplace(e.target.checked)} />
        Remplacer les cases déjà saisies pour {p.year}
      </label>
    </Modal>
  );
}

const NOTICE_LINES = [
  ["taxableIncome", "Revenu imposable"],
  ["progressiveTax", "Impôt au barème"],
  ["reductions", "Réductions d'impôt"],
  ["flatTax", "Impôt proportionnel"],
  ["netIncomeTax", "Impôt sur le revenu net"],
  ["socialCharges", "Prélèvements sociaux"],
  ["totalDue", "Reste à payer"],
  ["referenceIncome", "Revenu fiscal de référence"],
] as const;

function NoticePreview({ year, notice, format, error, busy, onCancel, onApply }: PreviewProps & {
  year: number;
  notice: Notice;
  onApply: () => void;
}) {
  return (
    <Modal title={`Avis d'imposition sur les revenus ${year}`} error={error} canSave={!busy} onCancel={onCancel} onSave={onApply}>
      <p className="muted">Montants relevés, pour comparer avec le calcul de l'app :</p>
      <div>
        {NOTICE_LINES.map(([key, label]) => (
          <Line
            key={key}
            label={label}
            value={notice[key] === undefined ? <span className="warning-cell">non trouvé</span> : format.eur(String(notice[key]))}
          />
        ))}
      </div>
      <p className="small">
        Le revenu fiscal de référence sera aussi repris pour le lissage de la contribution sur les hauts revenus de{" "}
        {year + 1} et {year + 2}.
      </p>
    </Modal>
  );
}
