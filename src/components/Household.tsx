/* Éléments communs aux écrans Revenus du foyer et Fiscalité. */
import { useCallback, useEffect, useState, type ReactNode } from "react";
import { Eye, EyeOff } from "lucide-react";
import type { Change, Edited } from "../api";
import { useEditor } from "./useEditor";
import { decimal, shown } from "./Form";
import type { Format } from "../format";

export interface ScreenProps {
  today: string;
  format: Format;
  masked: boolean;
  onMask: () => void;
  onEdited: (edited: Edited) => void;
}

/** Les données d'un écran, relues après chaque modification et au changement d'année. */
export function useScreen<T extends { year: number }>(
  load: (year: number | null) => Promise<T>,
  onEdited: (edited: Edited) => void,
) {
  const [year, setYear] = useState<number | null>(null);
  const [data, setData] = useState<T | null>(null);
  const [version, setVersion] = useState(0);
  const [failure, setFailure] = useState("");
  const edited = useCallback(
    (result: Edited) => {
      onEdited(result);
      setVersion((v) => v + 1);
    },
    [onEdited],
  );
  const editor = useEditor(edited);
  useEffect(() => {
    let current = true;
    load(year)
      .then((next) => {
        if (current) {
          setData(next);
          setFailure("");
        }
      })
      .catch((e) => current && setFailure(String(e)));
    return () => {
      current = false;
    };
  }, [load, year, version]);
  return { data, setYear, failure, editor };
}

export function PageHead({ title, masked, onMask, years, year, onYear }: {
  title: string;
  masked: boolean;
  onMask: () => void;
  years: number[];
  year: number;
  onYear: (year: number) => void;
}) {
  return (
    <div className="page-head">
      <h1 className="page-title">{title}</h1>
      <button className="icon-button" onClick={onMask} title={masked ? "Afficher les montants" : "Masquer les montants"}>
        {masked ? <EyeOff size={16} /> : <Eye size={16} />}
      </button>
      <div className="years" role="group" aria-label="Année">
        {years.map((y) => (
          <button key={y} className="chip" aria-pressed={y === year} onClick={() => onYear(y)}>{y}</button>
        ))}
      </div>
    </div>
  );
}

export function Panel({ title, icon, tone, children }: {
  title: string;
  icon: ReactNode;
  tone?: "input" | "result" | "settings";
  children: ReactNode;
}) {
  return (
    <section className={`card panel ${tone ? `panel-${tone}` : ""}`}>
      <h2>{icon} {title}</h2>
      {children}
    </section>
  );
}

/** Ligne « libellé … montant ». */
export function Line({ label, value, note, kind }: {
  label: string;
  value: ReactNode;
  note?: string;
  kind?: "deduction" | "subtotal" | "detail" | "total";
}) {
  return (
    <div className={`amount-line ${kind ?? ""}`}>
      <span>
        {label}
        {note && <small>{note}</small>}
      </span>
      <span className="amount">{kind === "deduction" ? "− " : ""}{value}</span>
    </div>
  );
}

/** Un montant saisi, enregistré à la sortie du champ ou avec Entrée. */
export function NumberField({ label, name, value, unit, masked, placeholder, onCommit }: {
  label: string;
  /** Nom du champ quand aucun libellé n'est affiché. */
  name?: string;
  value: string | null;
  unit?: string;
  /** Montant personnel : ni affiché ni modifiable en mode masqué. */
  masked?: boolean;
  placeholder?: string;
  onCommit: (value: string | null) => void;
}) {
  const initial = value === "0" ? "" : shown(value);
  const [text, setText] = useState(initial);
  useEffect(() => setText(initial), [initial]);
  const commit = () => {
    if (text === initial) return;
    const next = text.trim() === "" ? null : decimal(text);
    if (next === null && text.trim() !== "") setText(initial);
    else onCommit(next);
  };
  return (
    <label className="number-field">
      <span>{label}</span>
      <input
        className="field"
        inputMode="decimal"
        aria-label={label || name}
        value={masked ? "••••" : text}
        disabled={masked}
        placeholder={placeholder ?? "0"}
        onChange={(e) => setText(e.target.value)}
        onBlur={commit}
        onKeyDown={(e) => e.key === "Enter" && e.currentTarget.blur()}
      />
      <span className="unit">{unit}</span>
    </label>
  );
}

export type Run = (change: Change, done?: () => void) => Promise<void>;
