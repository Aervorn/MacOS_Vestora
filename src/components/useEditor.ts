import { useCallback, useState } from "react";
import { api, type Change, type Edited } from "../api";
import { errorText } from "aervorn-ui";

/** Envoie un changement à Rust ; le formulaire ne se ferme que s'il a été enregistré. */
export function useEditor(onEdited: (edited: Edited) => void) {
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const run = useCallback(
    async (change: Change, done?: () => void) => {
      setBusy(true);
      setError("");
      try {
        onEdited(await api.edit(change));
        done?.();
      } catch (e) {
        setError(errorText(e));
      } finally {
        setBusy(false);
      }
    },
    [onEdited],
  );
  return { run, error, busy, clear: useCallback(() => setError(""), []) };
}
