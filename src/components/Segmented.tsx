interface Props<T extends string> {
  label: string;
  value: T;
  options: readonly (readonly [T, string])[];
  onChange: (value: T) => void;
}

/** Choix exclusif entre quelques boutons : le sélecteur `.segmented` d'aervorn-ui, comme dans Glypho. */
export default function Segmented<T extends string>({ label, value, options, onChange }: Props<T>) {
  return (
    <div className="segmented" role="group" aria-label={label}>
      {options.map(([option, text]) => (
        <button key={option} type="button" aria-pressed={option === value} className={option === value ? "selected" : undefined} onClick={() => onChange(option)}>
          {text}
        </button>
      ))}
    </div>
  );
}
