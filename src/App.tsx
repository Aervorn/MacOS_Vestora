import { useCallback, useEffect, useMemo, useState } from "react";
import { api, type View } from "./api";
import { formatter } from "./format";
import Welcome from "./components/Welcome";
import Sidebar, { type Screen } from "./components/Sidebar";
import Simulator from "./components/Simulator";
import Dashboard from "./components/Dashboard";
import Timeline from "./components/Timeline";

const REFRESH_MINUTES = 5;

export default function App() {
  const [view, setView] = useState<View | null>(null);
  const [masked, setMasked] = useState(false);
  const [screen, setScreen] = useState<Screen>("dashboard");
  const [refreshing, setRefreshing] = useState(false);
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

  if (!view) return <Welcome onOpen={setView} />;

  const close = () => {
    void api.close();
    setView(null);
    setScreen("dashboard");
  };

  return (
    <div className={screen === "dashboard" ? "layout" : "layout wide"}>
      <Sidebar demo={view.demo} screen={screen} onScreen={setScreen} onClose={close} />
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
      ) : (
        <Simulator data={view.dashboard} format={format} masked={masked} onMask={() => setMasked(!masked)} />
      )}
    </div>
  );
}
