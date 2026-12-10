import { useEffect, useState } from 'react';
import { Check, Copy, Download, X } from 'lucide-react';

export function OneTimeSecretModal({
  title,
  description,
  secret,
  filename,
  downloadData,
  onClose,
}: {
  title: string;
  description: string;
  secret: string;
  filename: string;
  downloadData: Record<string, unknown>;
  onClose: () => void;
}) {
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState('');

  useEffect(() => {
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', closeOnEscape);
    return () => window.removeEventListener('keydown', closeOnEscape);
  }, [onClose]);

  const copySecret = async () => {
    setCopyError('');
    try {
      await navigator.clipboard.writeText(secret);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      setCopyError('Clipboard access is unavailable. Select and copy the value manually.');
    }
  };

  const download = () => {
    const blob = new Blob([JSON.stringify(downloadData, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = filename;
    link.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center overflow-y-auto bg-gray-950/60 p-3 sm:p-6"
      onMouseDown={event => { if (event.target === event.currentTarget) onClose(); }}>
      <section role="dialog" aria-modal="true" aria-labelledby="one-time-secret-title"
        className="my-auto max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-2xl bg-white shadow-2xl">
        <header className="flex items-start justify-between gap-4 border-b border-gray-100 px-5 py-4 sm:px-6">
          <div>
            <p className="text-xs font-semibold uppercase tracking-wide text-brand-700">Shown once</p>
            <h2 id="one-time-secret-title" className="mt-1 text-xl font-semibold text-gray-900">{title}</h2>
            <p className="mt-1 text-sm text-gray-600">{description}</p>
          </div>
          <button type="button" aria-label="Close and discard secret" className="rounded-md p-2 text-gray-500 hover:bg-gray-100" onClick={onClose}><X size={18} /></button>
        </header>
        <div className="space-y-4 p-5 sm:p-6">
          <div className="rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900">
            Save or download this value now. Closing this dialog clears it from the page, and it cannot be retrieved later.
          </div>
          <div>
            <label htmlFor="one-time-secret-value" className="mb-1.5 block text-sm font-medium text-gray-800">Secret</label>
            <div className="flex min-w-0 items-stretch gap-2">
              <textarea id="one-time-secret-value" readOnly value={secret} rows={3} onFocus={event => event.currentTarget.select()}
                className="min-h-24 max-h-40 min-w-0 flex-1 resize-none break-all rounded-md border border-gray-300 bg-gray-50 p-3 font-mono text-sm text-gray-900 focus:outline-none focus:ring-2 focus:ring-brand-500" />
              <button type="button" onClick={() => void copySecret()} className="btn-secondary flex shrink-0 flex-col items-center justify-center gap-1 px-3 text-xs">
                {copied ? <Check size={16} /> : <Copy size={16} />}{copied ? 'Copied' : 'Copy'}
              </button>
            </div>
            {copyError && <p role="alert" className="mt-2 text-xs text-amber-800">{copyError}</p>}
          </div>
          <div className="flex flex-wrap justify-between gap-2 border-t border-gray-100 pt-4">
            <button type="button" onClick={download} className="btn-secondary"><Download size={15} className="mr-2" />Download JSON</button>
            <button type="button" onClick={onClose} className="btn-primary">Close and discard</button>
          </div>
        </div>
      </section>
    </div>
  );
}
