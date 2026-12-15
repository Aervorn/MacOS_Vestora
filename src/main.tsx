import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import App from "./App";
import { applyAppearance, savedAppearance } from "./appearance";
import { applyFont, applyTheme, savedFont, savedTheme } from "./preferences";
import "./styles/tokens.css";
import "aervorn-ui/base.css";
import "./styles/app.css";

applyAppearance(savedAppearance());
applyTheme(savedTheme());
applyFont(savedFont());

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
