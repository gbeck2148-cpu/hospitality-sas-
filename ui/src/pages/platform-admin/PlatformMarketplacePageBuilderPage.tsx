import { useEffect, useState } from 'react';
import { Check, Save } from 'lucide-react';
import { api } from '../../lib/api';
import { ErrorBanner, LoadingSpinner } from '../../components/shared';
import {
  createDefaultMarketplaceBuilder,
  StorefrontPageBuilderEditor,
  type StorefrontPageBuilder,
} from '../storefront/StorefrontPageBuilderEditor';

export function PlatformMarketplacePageBuilderPage() {
  const [page, setPage] = useState<StorefrontPageBuilder | null>(null);
  const [loadingError, setLoadingError] = useState<string | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);

  useEffect(() => {
    api.get<StorefrontPageBuilder | null>('/platform-admin/marketplace/page-builder')
      .then(value => setPage(value ?? createDefaultMarketplaceBuilder()))
      .catch(error => setLoadingError(error instanceof Error ? error.message : 'Could not load marketplace layout.'));
  }, []);

  async function save() {
    if (!page) return;
    setSaving(true);
    setSaveError(null);
    setSaved(false);
    try {
      await api.put('/platform-admin/marketplace/page-builder', page);
      setSaved(true);
    } catch (error) {
      setSaveError(error instanceof Error ? error.message : 'Could not save marketplace layout.');
    } finally {
      setSaving(false);
    }
  }

  if (loadingError) return <ErrorBanner error={loadingError} />;
  if (!page) return <LoadingSpinner message="Loading marketplace page builder…" />;

  return (
    <div className="mx-auto max-w-[1600px] space-y-4 pb-24">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-slate-900">Marketplace page builder</h1>
          <p className="mt-1 max-w-3xl text-sm text-slate-600">Shape the public marketplace directory with flexible content sections and storefront listing cards. Changes are saved as platform-wide defaults.</p>
        </div>
      </header>
      {saveError && <ErrorBanner error={saveError} />}
      <StorefrontPageBuilderEditor
        value={page}
        onChange={setPage}
        mode="marketplace"
        shopName="Hospitality Marketplace"
        tagline="Discover restaurants, stays, and experiences"
        primaryColor="#4f46e5"
      />
      <div className="fixed inset-x-0 bottom-0 z-20 border-t border-slate-200 bg-white/95 px-4 py-3 backdrop-blur sm:px-6 lg:left-72">
        <div className="mx-auto flex max-w-[1600px] items-center justify-end gap-3">
          {saved && <span role="status" className="mr-auto inline-flex items-center gap-1 text-sm font-medium text-green-700"><Check size={16} /> Marketplace page saved</span>}
          <button type="button" onClick={() => void save()} disabled={saving} className="inline-flex min-h-10 items-center gap-2 rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-700 disabled:opacity-60"><Save size={16} />{saving ? 'Saving…' : 'Save changes'}</button>
        </div>
      </div>
    </div>
  );
}
