import { useCallback, useEffect, useState } from "react";
import { Lock, RefreshCw } from "lucide-react";
import { api, type NewsData, type NewsItem } from "../api";
import { errorText } from "aervorn-ui";

export const AGES = [
  [3, "3 jours"], [7, "1 semaine"], [14, "2 semaines"], [30, "1 mois"],
  [90, "3 mois"], [180, "6 mois"], [365, "1 an"], [0, "Sans limite"],
] as const;
const LANGUAGES = [["all", "Tout"], ["FR", "Français"], ["EN", "Anglais"]] as const;

const relative = new Intl.RelativeTimeFormat("fr-FR", { numeric: "auto" });
function ago(seconds: number) {
  // Une horloge en avance ne donne pas « dans 3 minutes ».
  const past = Math.min(0, seconds - Date.now() / 1000);
  if (past > -3600) return relative.format(Math.round(past / 60), "minute");
  if (past > -86_400) return relative.format(Math.round(past / 3600), "hour");
  return relative.format(Math.round(past / 86_400), "day");
}
const time = new Intl.DateTimeFormat("fr-FR", { hour: "2-digit", minute: "2-digit" });
const plain = (text: string) => text.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

export default function News({ maxAge, onMaxAge }: { maxAge: number; onMaxAge: (days: number) => void }) {
  const [data, setData] = useState<NewsData | null>(null);
  const [busy, setBusy] = useState(false);
  const [language, setLanguage] = useState<(typeof LANGUAGES)[number][0]>("all");
  const [hidePaywalled, setHidePaywalled] = useState(true);
  const [search, setSearch] = useState("");

  const load = useCallback(async (force: boolean) => {
    setBusy(true);
    try {
      setData(await api.news(force));
    } catch (e) {
      // Les articles déjà lus restent affichés.
      setData((current) => ({ symbol: "", updatedAt: null, items: [], ...current, errors: [errorText(e)] }));
    } finally {
      setBusy(false);
    }
  }, []);
  useEffect(() => void load(false), [load]);

  const oldest = maxAge ? Date.now() / 1000 - maxAge * 86_400 : null;
  const needle = plain(search.trim());
  const items = (data?.items ?? []).filter(
    (item: NewsItem) =>
      (language === "all" || item.language === language) &&
      (!hidePaywalled || !item.paywalled) &&
      (oldest === null || (item.date !== null && item.date >= oldest)) &&
      (!needle || plain(`${item.title} ${item.source} ${item.summary}`).includes(needle)),
  );

  return (
    <main className="main">
      <div className="page-head">
        {data?.symbol && <strong>{data.symbol}</strong>}
        {data?.updatedAt && <span className="muted small">Mis à jour à {time.format(data.updatedAt * 1000)}</span>}
        <button className="button" onClick={() => void load(true)} disabled={busy}>
          <RefreshCw size={14} className={busy ? "spin" : undefined} /> Actualiser
        </button>
      </div>
      <div className="news-filters">
        <div className="years" role="group" aria-label="Langue">
          {LANGUAGES.map(([id, label]) => (
            <button key={id} className="chip" aria-pressed={language === id} onClick={() => setLanguage(id)}>{label}</button>
          ))}
        </div>
        <label className="check">
          <input type="checkbox" checked={hidePaywalled} onChange={(e) => setHidePaywalled(e.target.checked)} />
          Masquer les sources payantes
        </label>
        <label className="check">
          Ancienneté maximale
          <select className="field" value={maxAge} onChange={(e) => onMaxAge(Number(e.target.value))}>
            {AGES.map(([days, label]) => <option key={days} value={days}>{label}</option>)}
          </select>
        </label>
        <input className="field news-search" type="search" placeholder="Rechercher un article" aria-label="Rechercher un article" value={search} onChange={(e) => setSearch(e.target.value)} />
      </div>
      {data?.errors.map((error) => <div key={error} className="notice">{error}</div>)}
      {!items.length && <p className="muted">{busy ? "Lecture des actualités…" : "Aucun article."}</p>}
      <div className="news-list">
        {items.map((item) => (
          <button key={item.link} className="card article" onClick={() => void api.open(item.link)}>
            <span className="article-head small muted">
              <span className={`tag ${item.language === "FR" ? "tag-sold" : "tag-en"}`}>{item.language}</span>
              {item.source}
              {item.paywalled && <><Lock size={11} /> payant</>}
              {item.date !== null && <span>· {ago(item.date)}</span>}
            </span>
            <strong>{item.title}</strong>
            {item.summary && <span className="summary muted">{item.summary}</span>}
          </button>
        ))}
      </div>
      <p className="hint">
        Articles issus de flux publics (Yahoo Finance, Google Actualités, dont Zonebourse). Certaines sources limitent la
        lecture gratuite : un article peut demander un abonnement même s'il n'est pas filtré.
      </p>
    </main>
  );
}
