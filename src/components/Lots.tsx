import { useState, type CSSProperties } from "react";
import { confirm, open as openFile } from "@tauri-apps/plugin-dialog";
import {
  ArrowUpDown, ChevronDown, ChevronRight, ChevronsDownUp, ChevronsUpDown, Eye, EyeOff, Pencil, Plus, ShieldCheck, Trash2, TriangleAlert,
} from "lucide-react";
import type { Edited, Figures, GrantRow, LotRow, Registers } from "../api";
import * as show from "../format";
import { useEditor } from "./useEditor";
import { CalendarImportModal, PriceImportModal } from "./Imports";
import Verify from "./Verify";
import { GrantForm, LotForm, ScheduleForm, VestEntryForm } from "./LotForms";

const STATUS: Record<LotRow["status"], string> = {
  sold: "Vendu", upcoming: "À venir", holding: "En conservation", sellable: "Cessible",
};

type Open =
  | { form: "grant"; grant?: GrantRow }
  | { form: "lot"; grant: GrantRow; lot?: LotRow }
  | { form: "schedule"; grant: GrantRow }
  | { form: "vest" }
  | { form: "verify" }
  | { form: "calendar"; path: string }
  | { form: "prices"; path: string };

const SHARE = new Intl.NumberFormat("fr-FR", { style: "percent", maximumFractionDigits: 0 });
const VALUE_LABEL: Partial<Record<LotRow["status"], string>> = {
  sellable: "cessibles", holding: "en conservation", upcoming: "à venir",
};

/* Préférences d'affichage : un confort, sans conséquence si le stockage est indisponible. */
function stored<T>(key: string, fallback: T): T {
  try {
    const value = localStorage.getItem(key);
    return value === null ? fallback : (JSON.parse(value) as T);
  } catch {
    return fallback;
  }
}
function store(key: string, value: unknown) {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* rien */
  }
}

/** Valeur actuelle de toutes les actions, au cours et au taux du moment. */
function Summary({ figures, format }: { figures: Figures; format: show.Format }) {
  const tiles = [
    ["Actions détenues", figures.ownedEur, figures.ownedShares, "tile tile-main"],
    ["Cessibles", figures.sellableEur, figures.sellableShares, "tile tile-sellable"],
    ["En conservation", figures.holdingEur, figures.holdingShares, "tile tile-holding"],
    ["À venir", figures.upcomingEur, figures.upcomingShares, "tile"],
  ] as const;
  return (
    <div className="summary">
      {tiles.map(([title, value, shares, kind]) => (
        <div key={title} className={kind} title="Valeur brute, avant impôts">
          <div className="tile-title">{title}</div>
          <div className="tile-value">{format.eur(value)}</div>
          <div className="small">{format.qty(shares)} actions</div>
        </div>
      ))}
    </div>
  );
}

function GrantSummary({ grant, format }: { grant: GrantRow; format: show.Format }) {
  const parts = grant.breakdown?.parts ?? [];
  const values = parts.flatMap((part) => {
    const label = VALUE_LABEL[part.status];
    return label && part.value_eur ? [`${label} ${format.eur(part.value_eur)}`] : [];
  });
  return (
    <>
      <strong>Attribution du {show.date(grant.date)}</strong>
      {grant.number && <span>Attribution n° {grant.number}</span>}
      <span>{format.qty(grant.shares)} actions attribuées</span>
      {grant.mismatch && (
        <span className="warning"><TriangleAlert size={13} /> Les lots totalisent {format.qty(grant.lotsTotal)} actions</span>
      )}
      {grant.note && <span>{grant.note}</span>}
      {parts.length > 0 && (
        <>
          <span className="breakdown">
            {parts.map((part) => (
              <span
                key={part.status}
                className={`fill-${part.status}`}
                style={{ flexGrow: Number(part.ratio) }}
                title={`${STATUS[part.status]} : ${format.qty(part.shares)} actions`}
              />
            ))}
          </span>
          <span className="breakdown-legend">
            {parts.map((part) => (
              <span key={part.status} className={`key key-${part.status}`} title={`${format.qty(part.shares)} actions`}>
                {STATUS[part.status]} {SHARE.format(Number(part.ratio))}
              </span>
            ))}
          </span>
        </>
      )}
      {values.length > 0 && <span className="amount">Valeur actuelle brute : {values.join(" · ")}</span>}
    </>
  );
}

interface Props {
  figures: Figures;
  registers: Registers;
  today: string;
  format: show.Format;
  masked: boolean;
  onMask: () => void;
  onEdited: (edited: Edited) => void;
}

export default function Lots({ figures, registers, today, format, masked, onMask, onEdited }: Props) {
  const [open, setOpen] = useState<Open | null>(null);
  const [folded, setFolded] = useState<string[]>(() => stored("lots.repliees", []));
  const [oldestFirst, setOldestFirst] = useState(() => stored("lots.anciennes", false));
  const { run, error, busy, clear } = useEditor(onEdited);
  const show_ = (next: Open | null) => {
    clear();
    setOpen(next);
  };
  const form = { error, busy, onCancel: () => show_(null), onSubmit: (change: Parameters<typeof run>[0]) => void run(change, () => setOpen(null)) };
  const fold = (ids: string[]) => {
    setFolded(ids);
    store("lots.repliees", ids);
  };
  const toggle = (id: string) => fold(folded.includes(id) ? folded.filter((other) => other !== id) : [...folded, id]);
  const reverse = () => {
    store("lots.anciennes", !oldestFirst);
    setOldestFirst(!oldestFirst);
  };
  const allFolded = registers.grants.every((grant) => folded.includes(grant.id));
  const grants = oldestFirst ? [...registers.grants].reverse() : registers.grants;
  const remove = async (message: string, change: Parameters<typeof run>[0]) => {
    if (await confirm(message, { title: "Vestora", kind: "warning", okLabel: "Supprimer", cancelLabel: "Annuler" })) await run(change);
  };

  const importFile = async (form: "calendar" | "prices") => {
    const path = await openFile({ filters: [{ name: "Fichier CSV", extensions: ["csv", "txt"] }] });
    if (path) show_({ form, path });
  };

  return (
    <main className="main">
      <div className="titlebar" data-tauri-drag-region />
      <div className="page-head">
        <h1 className="page-title">Lots</h1>
        <button className="icon-button" onClick={onMask} title={masked ? "Afficher les montants" : "Masquer les montants"}>
          {masked ? <EyeOff size={16} /> : <Eye size={16} />}
        </button>
        <button className="button plain" onClick={reverse} disabled={!registers.grants.length}>
          <ArrowUpDown size={14} /> {oldestFirst ? "Plus anciennes d'abord" : "Plus récentes d'abord"}
        </button>
        <button
          className="icon-button"
          title={allFolded ? "Tout déplier" : "Tout replier"}
          disabled={!registers.grants.length}
          onClick={() => fold(allFolded ? [] : registers.grants.map((grant) => grant.id))}
        >
          {allFolded ? <ChevronsUpDown size={16} /> : <ChevronsDownUp size={16} />}
        </button>
        <button className="button" onClick={() => show_({ form: "vest" })} disabled={!registers.grants.length}>Saisir un vesting</button>
        <button className="button" onClick={() => show_({ form: "verify" })} disabled={!registers.grants.length}>
          <ShieldCheck size={14} /> Vérifier les cours et taux
        </button>
        <select
          className="button"
          aria-label="Importer"
          value=""
          onChange={(e) => void importFile(e.target.value as "calendar" | "prices")}
        >
          <option value="" disabled>Importer…</option>
          <option value="calendar">Calendrier de vesting (CSV)…</option>
          <option value="prices" disabled={!registers.grants.length}>Cours de vesting (CSV)…</option>
        </select>
        <button className="button primary" onClick={() => show_({ form: "grant" })}><Plus size={14} /> Nouvelle attribution</button>
      </div>
      {error && !open && <p className="notice" role="alert">{error}</p>}
      {!registers.grants.length && <p className="muted">Aucune attribution pour l'instant.</p>}
      {registers.grants.length > 0 && <Summary figures={figures} format={format} />}
      {grants.map((grant) => {
        const closed = folded.includes(grant.id);
        return (
          <section key={grant.id} className="grant-block">
            <div
              className="grant-card"
              style={{ "--tint": `var(--${grant.breakdown?.dominant ?? "upcoming"})` } as CSSProperties}
              onClick={() => toggle(grant.id)}
            >
              <button className="icon-button" aria-expanded={!closed} aria-label={closed ? "Déplier" : "Replier"}>
                {closed ? <ChevronRight size={15} /> : <ChevronDown size={15} />}
              </button>
              <div className="grant-info">
                <GrantSummary grant={grant} format={format} />
              </div>
              <div className="grant-actions" onClick={(e) => e.stopPropagation()}>
                {closed && <span className="small">{grant.lots.length} lots</span>}
                <button className="button plain" onClick={() => show_({ form: "lot", grant })}><Plus size={14} /> Lot</button>
                <button className="button plain" onClick={() => show_({ form: "schedule", grant })}>Calendrier…</button>
                <button className="icon-button" title="Modifier l'attribution" onClick={() => show_({ form: "grant", grant })}><Pencil size={14} /></button>
                <button
                  className="icon-button"
                  title={grant.hasSales ? "Des actions ont été vendues : supprime d'abord les ventes" : "Supprimer l'attribution"}
                  disabled={grant.hasSales || busy}
                  onClick={() => void remove("Supprimer cette attribution et tous ses lots ?", { kind: "deleteGrant", id: grant.id })}
                >
                  <Trash2 size={14} />
                </button>
              </div>
            </div>
            {!closed && grant.lots.length === 0 && <p className="small">Aucun vesting pour cette attribution.</p>}
            {!closed && grant.lots.length > 0 && (
              <table className="lots">
                <thead>
                  <tr>
                    <th>Vesting</th><th>Statut</th><th className="number">Quantité</th><th className="number">Cours</th>
                    <th className="number">€ pour 1 $</th><th className="number">Valeur / action</th>
                    <th className="number">Restant</th><th className="number">Valeur restante</th><th />
                  </tr>
                </thead>
                <tbody>
                  {grant.lots.map((lot) => (
                    <tr key={lot.id} className={lot.remaining !== null && Number(lot.remaining) > 0 ? undefined : "spent"}>
                      <td>{show.date(lot.date)}</td>
                      <td>
                        <span
                          className={`tag tag-${lot.status}`}
                          title={lot.status === "holding" ? `Cessible à partir du ${show.date(lot.sellableFrom)}` : undefined}
                        >
                          {STATUS[lot.status]}
                        </span>
                      </td>
                      <td className="number">
                        {format.qty(lot.quantity)}
                        {lot.currentQuantity && ` → ${format.qty(lot.currentQuantity)}`}
                      </td>
                      <td className="number">{show.usd(lot.fmvUsd)}</td>
                      <td className="number">{lot.eurPerUsd ? show.plain(lot.eurPerUsd) : "—"}</td>
                      <td className="number">{show.publicEur(lot.shareValueEur)}</td>
                      <td className="number">{lot.remaining === null ? "—" : format.qty(lot.remaining)}</td>
                      <td className="number">{format.eur(lot.remainingValueEur)}</td>
                      <td className="actions">
                        <button className="icon-button" title="Modifier le lot" onClick={() => show_({ form: "lot", grant, lot })}><Pencil size={14} /></button>
                        <button
                          className="icon-button"
                          title={lot.hasSales ? "Lot vendu : supprime d'abord la vente" : "Supprimer le lot"}
                          disabled={lot.hasSales || busy}
                          onClick={() => void remove(`Supprimer le lot du ${show.date(lot.date)} ?`, { kind: "deleteLot", id: lot.id })}
                        >
                          <Trash2 size={14} />
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </section>
        );
      })}
      {open?.form === "verify" && <Verify onEdited={onEdited} onClose={() => setOpen(null)} />}
      {open?.form === "calendar" && <CalendarImportModal path={open.path} format={format} onEdited={onEdited} onClose={() => setOpen(null)} />}
      {open?.form === "prices" && <PriceImportModal path={open.path} onEdited={onEdited} onClose={() => setOpen(null)} />}
      {open?.form === "grant" && <GrantForm {...form} grant={open.grant} today={today} />}
      {open?.form === "lot" && <LotForm {...form} grant={open.grant} lot={open.lot} today={today} />}
      {open?.form === "schedule" && <ScheduleForm {...form} grant={open.grant} />}
      {open?.form === "vest" && <VestEntryForm {...form} grants={registers.grants} today={today} format={format} />}
    </main>
  );
}
