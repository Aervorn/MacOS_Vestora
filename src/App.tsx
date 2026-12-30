import { useCallback, useEffect, useMemo, useState } from "react";
import { listen } from "@tauri-apps/api/event";
import { save } from "@tauri-apps/plugin-dialog";
import { errorText, showToast, Toaster, UpdateDialog } from "aervorn-ui";
import { api, type Edited, type Registers, type View } from "./api";
import { formatter } from "./format";
import Welcome from "./components/Welcome";
import Sidebar, { type Screen } from "./components/Sidebar";
import Simulator from "./components/Simulator";
import Dashboard from "./components/Dashboard";
import Timeline from "./components/Timeline";
import Lots from "./components/Lots";
import Sales from "./components/Sales";
import Tax from "./components/Tax";
import Income from "./components/Income";
import Frise from "./components/Frise";
import News from "./components/News";
import Settings from "./components/Settings";
import { updater } from "./updater";
import Toolbar from "./components/Toolbar";
import About from "./components/About";

const TITLES: Record<Screen, string> = {
  dashboard: "Tableau de bord",
  frise: "Frise",
  simulator: "Simulateur",
  lots: "Lots",
  sales: "Ventes",
  tax: "Fiscalité",
  income: "Revenus du foyer",
  news: "Actualités",
  settings: "Réglages",
};

export default function App() {
  const [view, setView] = useState<View | null>(null);
  /* Masqués au lancement et après chaque verrouillage. */
  const [masked, setMasked] = useState(true);
  const [screen, setScreen] = useState<Screen>("dashboard");
  const [about, setAbout] = useState(false);
  const [refreshing, setRefreshing] = useState(false);
  const [registers, setRegisters] = useState<Registers | null>(null);
  /* Touch ID n'est proposé de lui-même qu'au lancement, pas après un verrouillage. */
  const [launched, setLaunched] = useState(false);
  const format = useMemo(() => formatter(masked), [masked]);
  const [newsMaxAge, setNewsMaxAge] = useState(30);

  useEffect(() => void api.setMasked(masked), [masked]);
  useEffect(() => updater.start(), []);
  // Menu de macOS. Verrouillée, les réglages attendent le déverrouillage : l'écran d'accueil reste.
  useEffect(() => {
    const listening = [
      listen("menu-about", () => setAbout(true)),
      listen("menu-update", () => void updater.check("request")),
      // Fenêtre fermée, macOS suspend les minuteries de la page : Rust la réveille.
      listen("update-due", () => updater.checkIfDue()),
      listen("menu-settings", () => setScreen("settings")),
    ];
    return () => listening.forEach((l) => void l.then((stop) => stop()));
  }, []);
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.metaKey && e.key === ",") {
        e.preventDefault();
        setScreen("settings");
      }
      if (e.metaKey && e.shiftKey && e.key.toLowerCase() === "h") {
        e.preventDefault();
        setMasked((m) => !m);
      }
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, []);

  /* Une réponse arrivée après le verrouillage ne rouvre pas l'écran. */
  const update = useCallback((next: View) => setView((current) => current && next), []);

  const refresh = useCallback(async () => {
    setRefreshing(true);
    try {
      update(await api.refresh());
    } catch (error) {
      setView((current) => current && { ...current, errors: [errorText(error)] });
    } finally {
      setRefreshing(false);
    }
  }, [update]);

  const open = view !== null;
  const demo = view?.demo ?? false;
  useEffect(() => {
    if (!open || demo) return;
    void refresh();
  }, [open, demo, refresh]);

  // Les lectures suivantes sont faites par Rust, même fenêtre fermée.
  useEffect(() => {
    const listening = listen<View>("market", (event) => setView((current) => current && event.payload));
    return () => void listening.then((stop) => stop());
  }, []);

  useEffect(() => {
    if (open && screen === "news") api.preferences().then((p) => setNewsMaxAge(p.newsMaxAgeDays)).catch(() => undefined);
  }, [open, screen]);

  const forget = useCallback(() => {
    setView(null);
    setRegisters(null);
    setScreen("dashboard");
  }, []);

  // Mise en veille ou écran verrouillé : Rust a déjà oublié la session.
  useEffect(() => {
    const listening = listen("locked", () => {
      forget();
      setMasked(true);
    });
    return () => void listening.then((stop) => stop());
  }, [forget]);

  // Les tableaux sont relus à chaque ouverture d'un de leurs écrans.
  const table = screen === "lots" || screen === "sales";
  useEffect(() => {
    if (open && table) api.registers().then(setRegisters).catch(() => undefined);
  }, [open, table, view?.dashboard.priceUsd, view?.dashboard.usdPerEur]);

  const edited = useCallback((result: Edited) => {
    // Les erreurs de cours déjà affichées restent.
    setView((current) => current && { ...result.view, errors: current.errors });
    setRegisters(result.registers);
  }, []);

  /* Affichés aussi sur l'écran d'accueil, app verrouillée. */
  const dialogs = (
    <>
      {about && <About onClose={() => setAbout(false)} />}
      <UpdateDialog updater={updater} />
      <Toaster />
    </>
  );

  if (!view) {
    return (
      <>
        <Welcome auto={!launched} onOpen={(next) => { setLaunched(true); setView(next); if (next.demo) setMasked(false); }} />
        {dialogs}
      </>
    );
  }

  const close = () => {
    setLaunched(true);
    void api.close();
    forget();
  };

  const exportArchive = async () => {
    const path = await save({
      defaultPath: `Vestora ${view.dashboard.today}.vestora`,
      filters: [{ name: "Sauvegarde Vestora", extensions: ["vestora"] }],
    });
    if (!path) return;
    try {
      await api.exportArchive(path);
      showToast("Sauvegarde exportée, avec le même mot de passe.");
    } catch (e) {
      showToast(errorText(e));
    }
  };

  const tableProps = registers && {
    registers, format, today: view.dashboard.today, onEdited: edited,
  };

  const screenProps = { today: view.dashboard.today, format, masked, onEdited: edited };

  return (
    <div className="layout">
      <Sidebar demo={view.demo} grants={view.dashboard.grants.length} lots={view.dashboard.lots} screen={screen} onScreen={setScreen} />
      <div className="content">
      <Toolbar
        title={TITLES[screen]}
        demo={view.demo}
        masked={masked}
        onMask={() => setMasked(!masked)}
        onExport={() => void exportArchive()}
        onClose={close}
      />
      <div className={screen === "dashboard" ? "body with-timeline" : "body"}>
      {screen === "dashboard" ? (
        <>
          <Dashboard
            view={view}
            format={format}
            refreshing={refreshing}
            onRefresh={refresh}
          />
          <Timeline data={view.dashboard} format={format} />
        </>
      ) : screen === "frise" ? (
        <Frise data={view.dashboard} format={format} onSimulate={() => setScreen("simulator")} />
      ) : screen === "news" ? (
        <News
          maxAge={newsMaxAge}
          onMaxAge={(days) => {
            setNewsMaxAge(days);
            void api.edit({ kind: "setSetting", key: "news.maxAgeDays", value: { int: days } }).then(edited).catch((e) => showToast(errorText(e)));
          }}
        />
      ) : screen === "settings" ? (
        <Settings view={view} onEdited={edited} onView={(next) => { setRegisters(null); update(next); }} />
      ) : screen === "tax" ? (
        <Tax {...screenProps} />
      ) : screen === "income" ? (
        <Income {...screenProps} />
      ) : screen === "simulator" ? (
        <Simulator data={view.dashboard} format={format} masked={masked} />
      ) : tableProps && screen === "lots" ? (
        <Lots {...tableProps} figures={view.dashboard.figures} />
      ) : tableProps ? (
        <Sales {...tableProps} />
      ) : null}
      </div>
      </div>
      {dialogs}
    </div>
  );
}
