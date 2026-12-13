import { useCallback, useEffect, useMemo, useState } from "react";
import { listen } from "@tauri-apps/api/event";
import { message, save } from "@tauri-apps/plugin-dialog";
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

const REFRESH_MINUTES = 5;

export default function App() {
  const [view, setView] = useState<View | null>(null);
  const [masked, setMasked] = useState(false);
  const [screen, setScreen] = useState<Screen>("dashboard");
  const [refreshing, setRefreshing] = useState(false);
  const [registers, setRegisters] = useState<Registers | null>(null);
  /* Touch ID n'est proposé de lui-même qu'au lancement, pas après un verrouillage. */
  const [launched, setLaunched] = useState(false);
  const format = useMemo(() => formatter(masked), [masked]);

  const refresh = useCallback(async () => {
    setRefreshing(true);
    try {
      setView(await api.refresh());
    } catch (error) {
      setView((current) => current && { ...current, errors: [String(error)] });
    } finally {
      setRefreshing(false);
    }
  }, []);

  const open = view !== null;
  const demo = view?.demo ?? false;
  useEffect(() => {
    if (!open || demo) return;
    void refresh();
    const timer = setInterval(() => void refresh(), REFRESH_MINUTES * 60_000);
    return () => clearInterval(timer);
  }, [open, demo, refresh]);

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
    setView((current) => ({ ...result.view, errors: current?.errors ?? [] }));
    setRegisters(result.registers);
  }, []);

  if (!view) {
    return <Welcome auto={!launched} onOpen={(next) => { setLaunched(true); setView(next); }} />;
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
      await message("Sauvegarde exportée, avec le même mot de passe.", { title: "Vestora" });
    } catch (e) {
      await message(String(e), { title: "Vestora", kind: "error" });
    }
  };

  const tableProps = registers && {
    registers, format, masked, today: view.dashboard.today, onMask: () => setMasked(!masked), onEdited: edited,
  };

  const screenProps = { today: view.dashboard.today, format, masked, onMask: () => setMasked(!masked), onEdited: edited };

  return (
    <div className={screen === "dashboard" ? "layout" : "layout wide"}>
      <Sidebar demo={view.demo} screen={screen} onScreen={setScreen} onClose={close} onExport={() => void exportArchive()} />
      {screen === "dashboard" ? (
        <>
          <Dashboard
            view={view}
            format={format}
            masked={masked}
            refreshing={refreshing}
            onMask={() => setMasked(!masked)}
            onRefresh={refresh}
          />
          <Timeline data={view.dashboard} format={format} />
        </>
      ) : screen === "tax" ? (
        <Tax {...screenProps} />
      ) : screen === "income" ? (
        <Income {...screenProps} />
      ) : screen === "simulator" ? (
        <Simulator data={view.dashboard} format={format} masked={masked} onMask={() => setMasked(!masked)} />
      ) : tableProps && screen === "lots" ? (
        <Lots {...tableProps} figures={view.dashboard.figures} />
      ) : tableProps ? (
        <Sales {...tableProps} />
      ) : null}
    </div>
  );
}
