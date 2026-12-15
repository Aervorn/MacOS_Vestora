import { useEffect, useState } from "react";
import { getVersion } from "@tauri-apps/api/app";
import { Code2, LaptopMinimalCheck } from "lucide-react";
import { api } from "../api";
import icon from "../../src-tauri/icons/128x128@2x.png";

const REPOSITORY = "https://github.com/Aervorn/MacOS_Vestora";

/** Fenêtre « À propos », sur le modèle de Flux, Nuvora et Glypho, ouverte par le menu de l'app. */
export default function About({ onClose }: { onClose: () => void }) {
  const [version, setVersion] = useState("");
  useEffect(() => void getVersion().then(setVersion), []);
  useEffect(() => {
    const key = (e: KeyboardEvent) => e.key === "Escape" && onClose();
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  }, [onClose]);

  return (
    <div className="about-backdrop" onMouseDown={onClose}>
      <div className="about" role="dialog" aria-label="À propos de Vestora" onMouseDown={(e) => e.stopPropagation()}>
        <img src={icon} alt="" draggable={false} />
        <h2>Vestora</h2>
        <p className="about-version">Version {version}</p>
        <p className="about-pitch">Le suivi de tes RSU : attributions, vestings, ventes, et ce qu'une vente coûterait en impôts en France.</p>
        <div className="about-local">
          <strong><LaptopMinimalCheck size={14} /> Tes données restent sur ton Mac</strong>
          <span>Chiffrées, sans compte ni télémétrie. Seuls les cours et les taux de change sont téléchargés. La sauvegarde, chiffrée aussi, va dans le dossier de ton choix.</span>
        </div>
        <div className="about-credits">
          <span>Créé par Aervorn, avec l'aide de Claude.</span>
          <span>Fait avec Tauri, Rust et React · Cours : Twelve Data · Taux : Frankfurter (BCE)</span>
          <span>Simulations indicatives : pas un conseil fiscal ni financier.</span>
        </div>
        <button className="about-link" onClick={() => void api.open(REPOSITORY)}>
          <Code2 size={13} /> Code source sur GitHub
        </button>
      </div>
    </div>
  );
}
