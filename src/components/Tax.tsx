import { useState } from "react";
import {
  Building2, CircleArrowUp, CircleCheck, CircleHelp, CircleX, Clock, Divide, FileText, Layers, Mail, SlidersHorizontal,
  TriangleAlert, Users,
} from "lucide-react";
import { taxApi, type ProfileField, type Rules, type RulesInput, type TaxScreen } from "../api";
import { date, plain, publicEur, usd, type Format } from "../format";
import { decimal, Field, Modal, shown } from "./Form";
import { Line, NumberField, PageHead, Panel, useScreen, type Run, type ScreenProps } from "./Household";

const pct = (value: string) => `${plain(value)} %`;
const share = (ratio: string) => `${(Number(ratio) * 100).toLocaleString("fr-FR", { maximumFractionDigits: 1 })} %`;

export default function Tax({ today, format, masked, onMask, onEdited }: ScreenProps) {
  const { data, setYear, failure, editor } = useScreen(taxApi.tax, onEdited);
  const [editing, setEditing] = useState(false);

  if (!data) {
    return (
      <main className="main">
        <div className="titlebar" data-tauri-drag-region />
        {failure && <p className="error">{failure}</p>}
      </main>
    );
  }
  const next = data.year + 1;

  return (
    <main className="main">
      <div className="titlebar" data-tauri-drag-region />
      <PageHead title={`Impôts sur les ventes de ${data.year}`} masked={masked} onMask={onMask} years={data.years} year={data.year} onYear={setYear} />
      <p className="muted intro">Calcul à partir des valeurs du broker, de la situation du foyer et des paramètres de l'année.</p>
      {data.issues.length > 0 && (
        <div className="notice">
          {data.issues.map((issue) => <div key={issue} className="warning"><TriangleAlert size={14} /> {issue}</div>)}
        </div>
      )}
      {editor.error && !editing && <p className="notice" role="alert">{editor.error}</p>}

      <Figures data={data} format={format} />

      <div className="panels">
        <Panel title={`Foyer fiscal ${data.year}`} icon={<Users size={16} />} tone="input">
          <HouseholdCard key={data.year} data={data} format={format} masked={masked} run={editor.run} />
        </Panel>
        <Panel title="Assiettes" icon={<Layers size={16} />} tone="result">
          <Bases data={data} format={format} />
        </Panel>
        <Panel title="Détail des impôts" icon={<Building2 size={16} />} tone="result">
          <Taxes data={data} format={format} />
        </Panel>
        <Panel title={`Avis d'imposition ${next} estimé`} icon={<Mail size={16} />} tone="result">
          <NoticeCard data={data} format={format} />
        </Panel>
        <Panel title={`Ventes de ${data.year}`} icon={<CircleArrowUp size={16} />} tone="result">
          <SalesCard data={data} format={format} />
        </Panel>
        <Panel title={`À déclarer en ${next}`} icon={<FileText size={16} />} tone="result">
          <ToDeclare data={data} format={format} />
        </Panel>
      </div>

      {data.quotient && (
        <Panel title="Système du quotient (article 163-0 A)" icon={<Divide size={16} />} tone="input">
          <QuotientCard key={data.year} data={data} format={format} masked={masked} run={editor.run} />
        </Panel>
      )}

      <Panel title={`Paramètres fiscaux ${data.year}`} icon={<SlidersHorizontal size={16} />} tone="settings">
        <Parameters rules={data.rules} onEdit={() => { editor.clear(); setEditing(true); }} />
      </Panel>

      {editing && (
        <RulesForm
          year={data.year}
          initial={data.rules}
          defaults={data.defaultRules}
          error={editor.error}
          busy={editor.busy}
          onCancel={() => setEditing(false)}
          onSave={(rules) => void editor.run({ kind: "saveRules", year: data.year, rules, today }, () => setEditing(false))}
        />
      )}
    </main>
  );
}

interface CardProps {
  data: TaxScreen;
  format: Format;
}

function Figures({ data, format }: CardProps) {
  const f = data.figures;
  const fx = Number(f.fxGain);
  const tile = (title: string, value: string, caption: string, tone = "") => (
    <div className={`figure ${tone}`}>
      <span>{title}</span>
      <strong>{format.eur(value)}</strong>
      <small>{caption}</small>
    </div>
  );
  return (
    <>
      <div className="figures">
        {tile("Produit brut des ventes", f.gross, Number(f.fees) > 0 ? `dont ${format.eur(f.fees)} de frais` : "aucun frais saisi")}
        {tile("Gain d'acquisition imposable", f.acquisitionGain, "valeur au vesting des actions vendues")}
        {tile("Plus-value de cession", f.capitalGain, "au-delà de la valeur au vesting")}
        {tile("Total des impôts à payer", f.totalTax, `soit ${share(f.effectiveRate)} du produit brut`, "total")}
        {tile(
          "Net après frais et impôts",
          f.net,
          fx === 0 ? "ce qu'il te reste" : `dont ${fx > 0 ? "gain" : "perte"} de change de ${format.eur(f.fxGain.replace("-", ""))}`,
          "net",
        )}
      </div>
      {data.composition.length > 0 && (
        <div>
          <div className="composition">
            {data.composition.map((s) => (
              <span key={s.key} className={`part-${s.key}`} style={{ flexGrow: Number(s.ratio) }} title={`${s.label} : ${format.eur(s.value)}`} />
            ))}
          </div>
          <div className="legend">
            {data.composition.map((s) => (
              <span key={s.key} className={`dot part-${s.key}`}>{s.label} {share(s.ratio)}</span>
            ))}
          </div>
        </div>
      )}
    </>
  );
}

function HouseholdCard({ data, format, masked, run }: CardProps & { masked: boolean; run: Run }) {
  const h = data.household;
  const set = (field: ProfileField) => (value: string | null) =>
    void run({ kind: "setProfile", year: data.year, field, value });
  const amount = (label: string, field: ProfileField, value: string) => (
    <NumberField label={label} value={value} unit="€" masked={masked} onCommit={set(field)} />
  );

  if (h.boxCount > 0) {
    return (
      <>
        <Line label="Revenu imposable hors ventes" value={format.eur(h.netTaxableIncome)} note="salaires après abattement de 10 %, charges déduites" kind="subtotal" />
        {h.flatIncome && <Line label="Revenus de capitaux à 12,8 %" value={format.eur(h.flatIncome)} />}
        <Line label="Prélèvement à la source" value={format.eur(h.withholding)} />
        <Line label="Parts" value={plain(h.parts)} />
        <Line label="Situation" value={h.isCouple ? "imposition commune" : "personne seule"} />
        {amount("Moins-values reportables", "carriedLosses", h.carriedLosses)}
        <p className="small foot">
          D'après les {h.boxCount} cases saisies dans l'écran Revenus du foyer, où tu peux les modifier.
        </p>
      </>
    );
  }
  return (
    <>
      {amount("Revenu net imposable hors RSU", "netTaxableIncome", h.netTaxableIncome)}
      <NumberField label="Nombre de parts" value={h.parts} unit="parts" onCommit={set("parts")} />
      {amount("Moins-values reportables", "carriedLosses", h.carriedLosses)}
      <label className="check left">
        <input type="checkbox" checked={h.isCouple} onChange={(e) => set("isCouple")(e.target.checked ? "1" : "0")} />
        Couple soumis à imposition commune
      </label>
      <hr />
      {amount("Réductions d'impôt (dons…)", "taxReductions", h.taxReductions)}
      {amount("Crédits d'impôt (garde d'enfants…)", "taxCredits", h.taxCredits)}
      {amount("Prélèvement à la source payé", "withholdingPaid", h.withholding)}
      <p className="small foot">
        Revenu du foyer sans les ventes d'actions (salaires après abattement de 10 %, autres revenus). Pour une année
        passée, il figure sur l'avis d'imposition, comme les réductions, les crédits et le prélèvement à la source.
      </p>
    </>
  );
}

function Bases({ data, format }: CardProps) {
  const b = data.bases;
  return (
    <>
      <Line label="Gain d'acquisition" value={format.eur(b.acquisitionGainGross)} note="valeur au vesting" />
      {b.losses && <Line label="Moins-values imputées" value={format.eur(b.losses)} kind="deduction" />}
      <Line label="Gain d'acquisition imposable" value={format.eur(b.acquisitionGain)} kind="subtotal" />
      <Line label={`jusqu'à ${publicEur(b.threshold)}`} value={format.eur(b.underThreshold)} kind="detail" />
      <Line label={`abattement de ${pct(b.allowancePercent)}`} value={format.eur(b.allowance)} kind="deduction" />
      {b.overThreshold && <Line label="au-delà, imposé comme un salaire" value={format.eur(b.overThreshold)} kind="detail" />}
      <hr />
      <Line label="Plus-value de cession" value={format.eur(b.capitalGainGross)} />
      {b.carriedLosses && <Line label="Moins-values reportées" value={format.eur(b.carriedLosses)} kind="deduction" />}
      <Line label="Plus-value imposable" value={format.eur(b.capitalGain)} kind="subtotal" />
      <p className="small foot">RFR estimé avec les ventes : {format.eur(b.referenceIncome)}</p>
    </>
  );
}

function Taxes({ data, format }: CardProps) {
  const t = data.taxes;
  return (
    <>
      <Line label="Impôt sur le revenu au barème" value={format.eur(t.progressive)} note={`tranche marginale de ${pct(t.marginalPercent)}`} />
      <Line label="Impôt sur la plus-value" value={format.eur(t.flat)} note={`taux forfaitaire de ${pct(t.flatPercent)}`} />
      <Line label="Impôt sur le revenu" value={format.eur(t.income)} kind="subtotal" />
      <hr />
      <Line label="Prélèvements sociaux (patrimoine)" value={format.eur(t.socialPatrimony)} kind="detail" />
      {t.socialActivity && <Line label="Prélèvements sociaux (activité)" value={format.eur(t.socialActivity)} kind="detail" />}
      {t.salaryContribution && <Line label="Contribution salariale" value={format.eur(t.salaryContribution)} kind="detail" />}
      <Line label="Prélèvements sociaux" value={format.eur(t.social)} kind="subtotal" />
      {(t.cehr || t.cdhr) && <hr />}
      {t.cehr && <Line label="CEHR" value={format.eur(t.cehr)} note="contribution exceptionnelle" />}
      {t.cdhr && <Line label="CDHR (estimation)" value={format.eur(t.cdhr)} note="contribution différentielle" />}
      <hr />
      <Line label="Total" value={<span className="down">{format.eur(t.total)}</span>} kind="total" />
      <p className="small foot">
        Impôt sur le revenu calculé par différence, avec et sans les ventes. Non pris en compte : CSG déductible l'année
        suivante, lissage de la CEHR, option pour le barème sur la plus-value.
      </p>
    </>
  );
}

function NoticeCard({ data, format }: CardProps) {
  const n = data.notice;
  return (
    <>
      <Line label="Impôt au barème" value={format.eur(n.progressiveTax)} note={`revenu imposable de ${format.eur(n.taxableIncome)}, ventes comprises`} />
      {n.reductions && <Line label="Réductions d'impôt" value={format.eur(n.reductions)} kind="deduction" note={n.reductionsCapped ? "limitées à l'impôt au barème" : undefined} />}
      <Line label="Impôt proportionnel (12,8 %)" value={format.eur(n.flatTax)} note="plus-value et autres revenus de capitaux" />
      {n.credits && <Line label="Crédits d'impôt" value={format.eur(n.credits)} kind="deduction" />}
      {n.highIncome && <Line label="CEHR et CDHR" value={format.eur(n.highIncome)} />}
      <Line label="Impôt sur le revenu net" value={format.eur(n.netIncomeTax)} kind="subtotal" />
      <Line label="Prélèvements sociaux" value={format.eur(n.socialCharges)} />
      <Line label="Prélèvement à la source déjà payé" value={format.eur(n.withholding)} kind="deduction" />
      {n.advances && <Line label="Avances perçues sur les crédits" value={format.eur(n.advances)} note="rajoutées au solde" />}
      <hr />
      <Line label={n.refund ? "Remboursement" : "Solde à payer"} value={<span className={n.refund ? "up" : "down"}>{format.eur(n.balance)}</span>} kind="total" />
      <p className="small">
        {n.realDue !== null
          ? `Avis réel : ${format.eur(n.realDue)} restant à payer (écart ${format.eur(n.gap)})`
          : `prélevé à partir de septembre ${data.year + 1}`}
      </p>
      <p className="small foot">
        Calcul à partir des cases saisies dans Revenus du foyer. Non pris en compte : décote, acomptes, réductions
        réintégrées dans la CDHR.
      </p>
    </>
  );
}

function SalesCard({ data, format }: CardProps) {
  if (data.sales.length === 0) return <p className="muted">Aucune vente cette année : le calcul est vide.</p>;
  return (
    <>
      {data.sales.map((sale, index) => (
        <div key={index} className="amount-line">
          <span>
            {date(sale.date)}
            {sale.gross === null ? (
              <small className="warning-cell">{format.qty(sale.quantity)} actions · cours ou taux à compléter</small>
            ) : (
              <small>{format.qty(sale.quantity)} actions à {usd(sale.priceUsd)} · {plain(sale.eurPerUsd)} € / $</small>
            )}
          </span>
          {sale.gross !== null && <span className="amount">{format.eur(sale.gross)}</span>}
        </div>
      ))}
    </>
  );
}

function ToDeclare({ data, format }: CardProps) {
  const t = data.taxes;
  const row = (code: string, label: string, value: string) => (
    <div className="box-row">
      <span className="box-code">{code}</span>
      <span className="box-label">{label}</span>
      <strong className="amount selectable">{format.eur(value)}</strong>
    </div>
  );
  return (
    <>
      {row("1TZ", "Gain d'acquisition après abattement", t.gainAfterAllowance)}
      {row("1WZ", "Abattement", t.allowance)}
      {t.overThreshold && row("Salaires", "Fraction au-delà de 300 000 €", t.overThreshold)}
      {row("3VG", "Plus-value de cession", t.capitalGain)}
      <p className="small foot">Déclaration 2042-C : vérifie les numéros de case dans la notice de l'année.</p>
    </>
  );
}

function QuotientCard({ data, format, masked, run }: CardProps & { masked: boolean; run: Run }) {
  const q = data.quotient!;
  const condition = (met: boolean | null, title: string, detail: string) => (
    <div className="condition">
      {met === true ? <CircleCheck size={16} className="up" /> : met === false ? <CircleX size={16} className="down" /> : <CircleHelp size={16} className="ask" />}
      <span>{title}<small>{detail}</small></span>
    </div>
  );
  const fields = ["priorIncome1", "priorIncome2", "priorIncome3"] as const;
  return (
    <div className="columns">
      <div>
        <strong>Revenus nets imposables des 3 années précédentes</strong>
        {fields.map((field, i) => (
          <NumberField
            key={field}
            label={`Revenu ${data.year - i - 1}`}
            value={q.priorIncomes[i]}
            unit="€"
            masked={masked}
            onCommit={(value) => void run({ kind: "setProfile", year: data.year, field, value })}
          />
        ))}
        <p className="small">Le « revenu net imposable » de chaque avis d'imposition, ventes comprises.</p>
      </div>
      <div>
        <strong>Conditions</strong>
        {condition(
          q.exceeds,
          "Gain supérieur à la moyenne des 3 années",
          q.average !== null ? `${format.eur(q.exceptional)} pour une moyenne de ${format.eur(q.average)}` : "Saisis les 3 revenus pour vérifier.",
        )}
        {condition(
          null,
          "Revenu non susceptible d'être perçu chaque année",
          "À apprécier. Le tribunal administratif de Paris l'a admis pour un plan ponctuel (30 mai 2023). Des attributions ou des ventes régulières jouent contre, et l'administration le refuse souvent : c'est une réclamation à argumenter.",
        )}
      </div>
      <div>
        <strong>Impôt au barème sur le gain d'acquisition</strong>
        <Line label="Sans le quotient" value={format.eur(q.without)} />
        <Line label="Avec le quotient" value={format.eur(q.with)} />
        <hr />
        <Line label="Économie possible" value={<span className="up">{format.eur(q.savings)}</span>} kind="total" />
        <p className="small">
          Non incluse dans les totaux ci-dessus. Les prélèvements sociaux, la CEHR et la CDHR ne changent pas.
        </p>
      </div>
    </div>
  );
}

function Parameters({ rules, onEdit }: { rules: Rules; onEdit: () => void }) {
  const item = (title: string, value: string) => (
    <div>
      <small>{title}</small>
      <span>{value}</span>
    </div>
  );
  return (
    <div className="parameters">
      {item("Barème", rules.brackets.map((b) => pct(b.percent)).join(" · "))}
      {item("Quotient familial", `${publicEur(rules.quotientCap)} / demi-part`)}
      {item("Prélèvements sociaux", `${pct(rules.socialPatrimonyPercent)} patrimoine · ${pct(rules.socialActivityPercent)} activité`)}
      {item("Plus-value", `${pct(rules.flatTaxPercent)} + prélèvements`)}
      {item("CDHR", rules.cdhrPercent !== null ? pct(rules.cdhrPercent) : "non applicable")}
      <div className="parameters-end">
        <button className="button" onClick={onEdit}><SlidersHorizontal size={14} /> Modifier…</button>
        {rules.provisional ? (
          <span className="warning small"><Clock size={12} /> Provisoires : reprises de l'année précédente</span>
        ) : (
          rules.updated && <span className="small">Modifiés le {date(rules.updated)}</span>
        )}
      </div>
    </div>
  );
}

interface Draft {
  key: number;
  upTo: string;
  percent: string;
}

let nextKey = 0;
const drafts = (brackets: Rules["brackets"]): Draft[] =>
  brackets.map((b) => ({ key: nextKey++, upTo: shown(b.upTo), percent: shown(b.percent) }));

const AMOUNTS = ["quotientCap", "threshold", "allowancePercent", "socialPatrimonyPercent", "socialActivityPercent", "salaryContributionPercent", "flatTaxPercent"] as const;

function RulesForm({ year, initial, defaults, error, busy, onCancel, onSave }: {
  year: number;
  initial: Rules;
  defaults: Rules;
  error: string;
  busy: boolean;
  onCancel: () => void;
  onSave: (rules: RulesInput) => void;
}) {
  const fields = (rules: Rules) =>
    Object.fromEntries(AMOUNTS.map((key) => [key, shown(rules[key])])) as Record<(typeof AMOUNTS)[number], string>;
  const [brackets, setBrackets] = useState(() => drafts(initial.brackets));
  const [values, setValues] = useState(() => fields(initial));
  const [cdhr, setCdhr] = useState(initial.cdhrPercent !== null);
  const [cdhrPercent, setCdhrPercent] = useState(shown(initial.cdhrPercent ?? "20"));
  const [official, setOfficial] = useState<{ year: number; brackets: Rules["brackets"] } | null>(null);
  const [message, setMessage] = useState("");
  const [checking, setChecking] = useState(false);

  const input = (): RulesInput | null => {
    const parsed = brackets.map((b, i) => ({
      upTo: i === brackets.length - 1 ? null : decimal(b.upTo),
      percent: decimal(b.percent),
    }));
    if (parsed.some((b, i) => b.percent === null || (i < parsed.length - 1 && b.upTo === null))) return null;
    if (parsed.some((b, i) => i > 0 && i < parsed.length - 1 && Number(b.upTo) <= Number(parsed[i - 1].upTo))) return null;
    const numbers = AMOUNTS.map((key) => [key, decimal(values[key])] as const);
    const rate = decimal(cdhrPercent);
    if (numbers.some(([, v]) => v === null) || (cdhr && rate === null)) return null;
    return {
      ...(Object.fromEntries(numbers) as Record<(typeof AMOUNTS)[number], string>),
      brackets: parsed as RulesInput["brackets"],
      cdhrPercent: cdhr ? rate : null,
    };
  };
  const ready = input();

  const matches = (list: Rules["brackets"]) =>
    list.length === brackets.length &&
    list.every((b, i) =>
      (i === list.length - 1 || Number(b.upTo) === Number(decimal(brackets[i].upTo))) &&
      Number(b.percent) === Number(decimal(brackets[i].percent)));

  const check = async () => {
    setChecking(true);
    try {
      const result = await taxApi.officialBareme();
      setOfficial(result);
      const summary = result.brackets
        .map((b) => (b.upTo !== null ? `${pct(b.percent)} jusqu'à ${publicEur(b.upTo)}` : `${pct(b.percent)} au-delà`))
        .join(" · ");
      setMessage(
        result.year !== year ? `La page donne le barème des revenus ${result.year}, pas celui de ${year} : ${summary}.`
          : matches(result.brackets) ? `Le barème saisi est identique au barème officiel des revenus ${year}.`
          : `Barème officiel des revenus ${year} : ${summary}.`,
      );
    } catch (e) {
      setMessage(String(e));
    } finally {
      setChecking(false);
    }
  };

  const field = (label: string, key: (typeof AMOUNTS)[number]) => (
    <Field label={label} type="decimal" value={values[key]} onChange={(v) => setValues({ ...values, [key]: v })} />
  );
  const change = (key: number, part: Partial<Draft>) =>
    setBrackets(brackets.map((b) => (b.key === key ? { ...b, ...part } : b)));

  return (
    <Modal title={`Paramètres fiscaux ${year}`} large error={error} canSave={ready !== null && !busy} onCancel={onCancel} onSave={() => ready && onSave(ready)}>
      <h3>Barème officiel</h3>
      <div className="imports">
        <button type="button" className="button" disabled={checking} onClick={() => void check()}>Vérifier sur service-public.gouv.fr</button>
        {official?.year === year && !matches(official.brackets) && (
          <button type="button" className="button primary" onClick={() => { setBrackets(drafts(official.brackets)); setMessage("Barème officiel repris : pense à enregistrer."); }}>
            Reprendre ce barème
          </button>
        )}
      </div>
      {message && <p className="muted">{message}</p>}

      <h3>Barème de l'impôt sur le revenu (par part)</h3>
      {brackets.map((bracket, i) => (
        <div key={bracket.key} className="bracket">
          {i === brackets.length - 1 ? <span>Au-delà</span> : (
            <>
              <input className="field" aria-label="Jusqu'à" placeholder="plafond" inputMode="decimal" value={bracket.upTo} onChange={(e) => change(bracket.key, { upTo: e.target.value })} />
              <span className="muted">€</span>
            </>
          )}
          <input className="field rate" aria-label="Taux" placeholder="taux" inputMode="decimal" value={bracket.percent} onChange={(e) => change(bracket.key, { percent: e.target.value })} />
          <span className="muted">%</span>
          <button type="button" className="icon-button" title="Supprimer la tranche" disabled={brackets.length <= 1} onClick={() => setBrackets(brackets.filter((b) => b.key !== bracket.key))}>−</button>
        </div>
      ))}
      <button
        type="button"
        className="button plain"
        onClick={() => setBrackets([...brackets.slice(0, -1), { key: nextKey++, upTo: "", percent: "" }, ...brackets.slice(-1)])}
      >
        Ajouter une tranche
      </button>
      {field("Plafond du quotient familial (€ / ½ part)", "quotientCap")}

      <h3>Gain d'acquisition</h3>
      <div className="pair">
        {field("Seuil annuel (€)", "threshold")}
        {field("Abattement sous le seuil (%)", "allowancePercent")}
        {field("Contribution salariale au-delà (%)", "salaryContributionPercent")}
      </div>

      <h3>Taux</h3>
      <div className="pair">
        {field("Prélèvements sociaux, patrimoine (%)", "socialPatrimonyPercent")}
        {field("Prélèvements sociaux, activité (%)", "socialActivityPercent")}
        {field("Impôt forfaitaire sur la plus-value (%)", "flatTaxPercent")}
      </div>
      <label className="check left">
        <input type="checkbox" checked={cdhr} onChange={(e) => setCdhr(e.target.checked)} />
        Contribution différentielle (CDHR)
      </label>
      {cdhr && <Field label="Taux minimal d'imposition (%)" type="decimal" value={cdhrPercent} onChange={setCdhrPercent} />}

      <button
        type="button"
        className="button plain"
        onClick={() => {
          setBrackets(drafts(defaults.brackets));
          setValues(fields(defaults));
          setCdhr(defaults.cdhrPercent !== null);
          setCdhrPercent(shown(defaults.cdhrPercent ?? "20"));
        }}
      >
        Revenir aux valeurs par défaut
      </button>
      <p className="small">
        Les seuils de la CEHR (250 000 € / 500 000 € pour une personne seule, le double pour un couple) ne sont pas
        modifiables ici.
      </p>
    </Modal>
  );
}
