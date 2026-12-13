import { Eye, EyeOff, HardDriveDownload, Lock } from "lucide-react";

interface Props {
  title: string;
  demo: boolean;
  masked: boolean;
  onMask: () => void;
  onExport: () => void;
  onClose: () => void;
}

/** En-tête dans la barre de titre (la fenêtre n'en a pas), comme Flux, Nuvora et Glypho. */
export default function Toolbar({ title, demo, masked, onMask, onExport, onClose }: Props) {
  const mask = masked ? "Afficher les montants" : "Masquer les montants";
  return (
    <header className="toolbar" data-tauri-drag-region>
      <h1 data-tauri-drag-region>{title}</h1>
      <button className="icon-button" onClick={onMask} title={`${mask} (⇧⌘H)`} aria-label={mask}>
        {masked ? <EyeOff size={16} /> : <Eye size={16} />}
      </button>
      {!demo && (
        <button className="button" onClick={onExport} title="Exporter une sauvegarde chiffrée">
          <HardDriveDownload size={14} /> Exporter
        </button>
      )}
      <button className="button" onClick={onClose}>
        <Lock size={14} /> {demo ? "Quitter la démonstration" : "Verrouiller"}
      </button>
    </header>
  );
}
