import { Check, ChevronDown } from 'lucide-react';

export type MultiSelectOption = { value: string; label: string; disabled?: boolean };

export function MultiSelectDropdown({
  label,
  options,
  selected,
  onChange,
  disabled = false,
  emptyLabel = 'Choose options',
  maxHeightClass = 'max-h-56',
}: {
  label: string;
  options: MultiSelectOption[];
  selected: string[];
  onChange: (selected: string[]) => void;
  disabled?: boolean;
  emptyLabel?: string;
  maxHeightClass?: string;
}) {
  const selectedLabels = options.filter(option => selected.includes(option.value)).map(option => option.label);
  const summary = selectedLabels.length === 0
    ? emptyLabel
    : selectedLabels.length < 3
      ? selectedLabels.join(', ')
      : `${selectedLabels.length} selected`;

  const toggle = (value: string) => onChange(selected.includes(value)
    ? selected.filter(item => item !== value)
    : [...selected, value]);

  return (
    <details className="group relative min-w-0">
      <summary
        aria-label={label}
        aria-disabled={disabled}
        onClick={event => { if (disabled) event.preventDefault(); }}
        className={`flex min-h-10 cursor-pointer list-none items-center justify-between gap-3 rounded-md border border-gray-300 bg-white px-3 py-2 text-sm text-gray-800 shadow-sm outline-none hover:border-gray-400 focus-visible:ring-2 focus-visible:ring-brand-500 ${disabled ? 'cursor-not-allowed opacity-60' : ''}`}
      >
        <span className="min-w-0 truncate">{label}: <span className="text-gray-600">{summary}</span></span>
        <ChevronDown size={16} className="shrink-0 text-gray-500 transition-transform group-open:rotate-180" />
      </summary>
      <div className={`absolute left-0 top-full z-30 mt-1 w-full min-w-64 overflow-y-auto rounded-lg border border-gray-200 bg-white p-2 shadow-lg ${maxHeightClass}`}>
        {options.length === 0 ? <p className="px-2 py-3 text-sm text-gray-500">No options available.</p> : options.map(option => (
          <label key={option.value} className={`flex cursor-pointer items-start gap-2 rounded-md px-2 py-2 text-sm hover:bg-gray-50 ${option.disabled ? 'cursor-not-allowed opacity-50' : ''}`}>
            <input type="checkbox" checked={selected.includes(option.value)} disabled={disabled || option.disabled}
              onChange={() => toggle(option.value)} className="mt-0.5 rounded border-gray-300 text-brand-600 focus:ring-brand-500" />
            <span className="min-w-0 flex-1 break-words">{option.label}</span>
            {selected.includes(option.value) && <Check size={14} className="mt-0.5 shrink-0 text-brand-700" aria-hidden="true" />}
          </label>
        ))}
      </div>
    </details>
  );
}
