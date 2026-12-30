import { useEffect, type FormEvent, type ReactNode } from "react";
import { useDraft } from "../drafts";

/** « 1 234,5 » devient « 1234.5 » ; null si ce n'est pas un nombre positif. */
export function decimal(text: string): string | null {
  const clean = text.replace(/\s/g, "").replace(",", ".");
  return /^\d+(\.\d+)?$|^\d+\.$|^\.\d+$/.test(clean) ? clean.replace(/\.$/, "").replace(/^\./, "0.") : null;
}

/** Valeur reprise dans un champ, avec une virgule. */
export const shown = (value: string | null | undefined) => value?.replace(".", ",") ?? "";

interface FieldProps {
  label: string;
  value: string;
  onChange: (value: string) => void;
  type?: "text" | "date" | "decimal";
  placeholder?: string;
  autoFocus?: boolean;
  children?: ReactNode;
}

export function Field({ label, value, onChange, type = "text", placeholder, autoFocus, children }: FieldProps) {
  return (
    <label className="input">
      <span>{label}</span>
      <span className="with-button">
        <input
          className="field"
          type={type === "date" ? "date" : "text"}
          inputMode={type === "decimal" ? "decimal" : undefined}
          value={value}
          placeholder={placeholder}
          autoFocus={autoFocus}
          onChange={(e) => onChange(e.target.value)}
        />
        {children}
      </span>
    </label>
  );
}

interface ModalProps {
  title: string;
  large?: boolean | "full";
  error: string;
  canSave: boolean;
  /** Sans action, seul le bouton de fermeture est montré. */
  onSave?: () => void;
  saveLabel?: string;
  onCancel: () => void;
  children: ReactNode;
}

export function Modal({ title, large, error, canSave, onSave, saveLabel = "Enregistrer", onCancel, children }: ModalProps) {
  useDraft(!!onSave);
  useEffect(() => {
    const key = (e: KeyboardEvent) => e.key === "Escape" && onCancel();
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [onCancel]);
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (canSave) onSave?.();
  };
  return (
    <div className="overlay">
      <form className={large === "full" ? "modal full" : large ? "modal large" : "modal"} role="dialog" aria-label={title} onSubmit={submit}>
        <h2>{title}</h2>
        {children}
        {error && <p className="error" role="alert">{error}</p>}
        <div className="modal-foot">
          <button type="button" className="button" onClick={onCancel}>{onSave ? "Annuler" : "Fermer"}</button>
          {onSave && <button className="button primary" disabled={!canSave}>{saveLabel}</button>}
        </div>
      </form>
    </div>
  );
}
