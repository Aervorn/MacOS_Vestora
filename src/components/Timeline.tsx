import { useEffect, useRef, useState } from "react";
import type { Dashboard, TimelineEvent } from "../api";
import * as show from "../format";

const FILTERS = [["all", "Tout"], ["vest", "Vestings"], ["sale", "Ventes"]] as const;
type Filter = (typeof FILTERS)[number][0];

export default function Timeline({ data, format }: { data: Dashboard; format: show.Format }) {
  const [filter, setFilter] = useState<Filter>("all");
  const todayRef = useRef<HTMLLIElement>(null);
  const listRef = useRef<HTMLOListElement>(null);

  // La frise s'ouvre sur « aujourd'hui », avec un peu de passé au-dessus.
  useEffect(() => {
    const list = listRef.current;
    const mark = todayRef.current;
    if (list && mark) list.scrollTop = mark.offsetTop - list.offsetTop - 130;
  }, [filter]);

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

  return (
    <aside className="timeline" aria-label="Frise">
      <div className="titlebar" data-tauri-drag-region />
      <h2>Ma frise</h2>
      <div className="filters">
        {FILTERS.map(([id, label]) => (
          <button key={id} className="chip" aria-pressed={filter === id} onClick={() => setFilter(id)}>
            {label}
          </button>
        ))}
      </div>
      <ol ref={listRef}>
        {past.map(item)}
        <li ref={todayRef} className="event today">
          <span className="mark" />
          <div>
            <div className="when">{show.date(data.today)}</div>
            <strong>Aujourd'hui</strong>
            <div className="small">{format.qty(data.figures.sellableShares)} actions cessibles</div>
          </div>
        </li>
        {next.map(item)}
      </ol>
    </aside>
  );
}
