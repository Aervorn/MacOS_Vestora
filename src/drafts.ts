import { useEffect } from "react";

const drafts = new Set<symbol>();

/** Signale une saisie qui n'est pas encore enregistrée, tant que `active` est vrai. */
export function useDraft(active: boolean) {
  useEffect(() => {
    if (!active) return;
    const draft = Symbol();
    drafts.add(draft);
    return () => void drafts.delete(draft);
  }, [active]);
}

export const hasDraft = () => drafts.size > 0;
