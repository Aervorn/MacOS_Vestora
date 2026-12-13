import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// "dist/" sert à scripts/make-dmg.sh : le front compilé va dans "web-dist/".
export default defineConfig({
  plugins: [react()],
  clearScreen: false,
  build: { outDir: "web-dist", emptyOutDir: true },
  server: { port: 1420, strictPort: true, watch: { ignored: ["**/src-tauri/**", "**/crates/**", "**/target/**"] } },
});
