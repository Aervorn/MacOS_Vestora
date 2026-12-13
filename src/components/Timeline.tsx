import { useEffect, useRef, useState } from "react";
import { ArrowDownNarrowWide, ArrowUpNarrowWide } from "lucide-react";
import type { Dashboard, TimelineEvent } from "../api";
import * as show from "../format";

const FILTERS = [["all", "Tout"], ["vest", "Vestings"], ["sale", "Ventes"]] as const;
type Filter = (typeof FILTERS)[number][0];

const ORDER = "timeline.newestFirst";

function savedOrder() {
  try {
    return localStorage.getItem(ORDER) === "true";
  } catch {
    return false;
  }
}

export default function Timeline({ data, format }: { data: Dashboard; format: show.Format }) {
  const [filter, setFilter] = useState<Filter>("all");
  const [newestFirst, setNewestFirst] = useState(savedOrder);
  const todayRef = useRef<HTMLLIElement>(null);
  const listRef = useRef<HTMLOListElement>(null);

  // La frise s'ouvre sur « aujourd'hui », avec un peu de passé au-dessus.
  useEffect(() => {
    const list = listRef.current;
    const mark = todayRef.current;
    if (list && mark) list.scrollTop = mark.offsetTop - list.offsetTop - 130;
  }, [filter, newestFirst]);

  const reverse = () => {
    setNewestFirst(!newestFirst);
    try {
      localStorage.setItem(ORDER, String(!newestFirst));
    } catch {
      /* Le choix ne sera pas retenu. */
    }
  };

  const events = data.timeline.filter(
    (e) => filter === "all" || (filter === "sale" ? e.kind === "sale" : e.kind !== "sale"),
  );
  const past = events.filter((e) => e.date <= data.today);
  const next = events.filter((e) => e.date > data.today);

  const item = (event: TimelineEvent) => {
    const done = event.date <= data.today;
    const grants = event.grants.length ? `N° ${event.grants.join(" et ")}` : "";
    const wait = show.daysBetween(data.today, event.date);
    let title: string;
    let detail: string[];
    if (event.kind === "sale") {
      title = `Vente de ${format.qty(event.shares)} actions`;
      detail = [event.valueEur ? `${format.eur(event.valueEur)} brut` : "à compléter"];
    } else if (event.kind === "becomesSellable") {
      title = `${format.qty(event.shares)} actions deviennent cessibles`;
      detail = [grants, "fin des 2 ans de conservation"];
    } else {
      title = `Vesting de ${format.qty(event.shares)} actions`;
      detail = done
        ? [grants, event.locked ? "en conservation" : "cessibles"]
        : [grants, event.valueEur ? format.eur(event.valueEur) : "", event.locked ? "à conserver" : "cessibles aussitôt"];
    }
    return (
      <li key={`${event.kind}-${event.date}`} className={`event kind-${event.kind} ${done ? "done" : "ahead"}`}>
        <span className="mark" />
        <div>
          <div className="when">
            {show.date(event.date)}
            {!done && wait <= 60 && ` · dans ${wait} jour${wait > 1 ? "s" : ""}`}
          </div>
          <strong>{title}</strong>
          <div className="small">{detail.filter(Boolean).join(" · ")}</div>
        </div>
      </li>
    );
  };

  const today = (
    <li key="today" ref={todayRef} className="event today">
          <span className="mark" />
          <div>
            <div className="when">{show.date(data.today)}</div>
            <strong>Aujourd'hui</strong>
            <div className="small">{format.qty(data.figures.sellableShares)} actions cessibles</div>
          </div>
        </li>
  );
  const rows = [...past.map(item), today, ...next.map(item)];
  if (newestFirst) rows.reverse();

  return (
    <aside className="timeline" aria-label="Frise">
      <div className="titlebar" data-tauri-drag-region />
      <div className="timeline-head">
        <h2>Ma frise</h2>
        <button className="icon-button" onClick={reverse} title={newestFirst ? "Du plus récent au plus ancien : afficher dans l'ordre chronologique" : "Ordre chronologique : afficher le plus récent en haut"} aria-label="Inverser l'ordre de la frise">
          {newestFirst ? <ArrowUpNarrowWide size={15} /> : <ArrowDownNarrowWide size={15} />}
        </button>
      </div>
      <div className="filters">
        {FILTERS.map(([id, label]) => (
          <button key={id} className="chip" aria-pressed={filter === id} onClick={() => setFilter(id)}>
            {label}
          </button>
        ))}
      </div>
      <ol ref={listRef}>
        {rows}
      </ol>
    </aside>
  );
}
