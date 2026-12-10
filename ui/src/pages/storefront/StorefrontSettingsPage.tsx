import { useEffect, useState } from 'react';
import { api } from '../../lib/api';
import { LoadingSpinner } from '../../components/shared';
import {
  createDefaultPageBuilder,
  StorefrontPageBuilderEditor,
  type StorefrontPageBuilder,
} from './StorefrontPageBuilderEditor';

interface Settings {
  storefrontSlug: string | null; tagline: string | null; description: string | null;
  headerContent: string | null; footerContent: string | null; bannerImageUrl: string | null;
  logoUrl: string | null; primaryColor: string | null;
  wallpaperUrl: string | null; productHoverEffect: 'none' | 'lift' | 'reveal' | 'scale' | 'glow';
  productTransition: 'none' | 'fast' | 'smooth' | 'slow';
  contactPhone: string | null; contactEmail: string | null; address: string | null; openingHours: string | null;
  minOrderAmount: number; orderingPaused: boolean; pausedMessage: string | null;
  shopName: string | null; termsAndConditions: string | null; privacyPolicy: string | null;
  pageBuilder: StorefrontPageBuilder | null;
}

/** Tenant-admin editor for what customers see on the storefront (StorefrontSettingsController, Owner/Manager). */
export function StorefrontSettingsPage() {
  const [form, setForm] = useState<Settings | null>(null);
  const [saving, setSaving] = useState(false);
  const [uploadingLogo, setUploadingLogo] = useState(false);
  const [uploadingWallpaper, setUploadingWallpaper] = useState(false);
  const [uploadingBanner, setUploadingBanner] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  useEffect(() => {
    api.get<Settings>('/storefront/settings')
      .then(settings => {
        const pageBuilder = settings.pageBuilder ?? createDefaultPageBuilder();
        setForm({
          ...settings,
          pageBuilder: {
            ...pageBuilder,
            theme: {
              ...pageBuilder.theme,
              primaryColor: settings.primaryColor ?? pageBuilder.theme?.primaryColor ?? '#2563eb',
              backgroundImageUrl: settings.wallpaperUrl ?? pageBuilder.theme?.backgroundImageUrl ?? null,
            },
          },
        });
      })
      .catch((e) => setMsg({ ok: false, text: e instanceof Error ? e.message : 'Could not load settings.' }));
  }, []);

  if (!form) return msg ? <p className="text-red-600 text-sm">{msg.text}</p> : <LoadingSpinner message="Loading…" />;

  const text = (k: keyof Settings) => (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
    setForm({ ...form, [k]: e.target.value });

  async function save(e: React.FormEvent) {
    e.preventDefault();
    setSaving(true); setMsg(null);
    try {
      await api.put('/storefront/settings', { ...form, minOrderAmount: Number(form!.minOrderAmount) || 0 });
      setMsg({ ok: true, text: 'Saved and published. Changes appear on your customer storefront immediately.' });
    } catch (err) {
      setMsg({ ok: false, text: err instanceof Error ? err.message : 'Could not save.' });
    } finally { setSaving(false); }
  }

  async function uploadLogo(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setUploadingLogo(true);
    setMsg(null);
    try {
      const body = new FormData();
      body.append('file', file);
      const result = await api.postFormData<{ logoUrl: string }>('/storefront/settings/logo', body);
      setForm(current => current ? { ...current, logoUrl: result.logoUrl } : current);
      setMsg({ ok: true, text: 'Logo uploaded and saved.' });
    } catch (err) {
      setMsg({ ok: false, text: err instanceof Error ? err.message : 'Could not upload logo.' });
    } finally {
      setUploadingLogo(false);
      e.target.value = '';
    }
  }

  async function uploadWallpaper(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setUploadingWallpaper(true);
    setMsg(null);
    try {
      const body = new FormData();
      body.append('file', file);
      const result = await api.postFormData<{ wallpaperUrl: string }>('/storefront/settings/wallpaper', body);
      setForm(current => current ? {
        ...current,
        wallpaperUrl: result.wallpaperUrl,
        pageBuilder: current.pageBuilder ? { ...current.pageBuilder, theme: { ...current.pageBuilder.theme, backgroundImageUrl: result.wallpaperUrl } } : current.pageBuilder,
      } : current);
      setMsg({ ok: true, text: 'Wallpaper uploaded and saved.' });
    } catch (err) {
      setMsg({ ok: false, text: err instanceof Error ? err.message : 'Could not upload wallpaper.' });
    } finally {
      setUploadingWallpaper(false);
      e.target.value = '';
    }
  }

  async function uploadBanner(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setUploadingBanner(true);
    setMsg(null);
    try {
      const body = new FormData();
      body.append('file', file);
      const result = await api.postFormData<{ bannerImageUrl: string }>('/storefront/settings/banner', body);
      setForm(current => current ? { ...current, bannerImageUrl: result.bannerImageUrl } : current);
      setMsg({ ok: true, text: 'Banner image uploaded and saved.' });
    } catch (err) {
      setMsg({ ok: false, text: err instanceof Error ? err.message : 'Could not upload banner image.' });
    } finally {
      setUploadingBanner(false);
      e.target.value = '';
    }
  }

  const input = 'w-full border rounded-lg px-3 py-2 text-sm';
  const label = 'block text-sm font-medium text-gray-700 mb-1';
  const hostname = window.location.hostname;
  const subdomain = localStorage.getItem('tenant_subdomain');
  const storefrontHostname = (hostname === 'localhost' || hostname === '127.0.0.1') && subdomain
    ? `${subdomain}.localhost`
    : hostname;
  const storefrontPath = form.storefrontSlug ? `/shop/${form.storefrontSlug}` : '/shop/';
  const tenantQuery = hostname.endsWith('.up.railway.app') && subdomain
    ? `?tenant=${encodeURIComponent(subdomain)}`
    : '';
  const storefrontUrl = `${window.location.protocol}//${storefrontHostname}${window.location.port ? `:${window.location.port}` : ''}${storefrontPath}${tenantQuery}`;

  return (
    <form onSubmit={save} className="max-w-6xl space-y-6 pb-24">
      <div>
        <h1 className="text-2xl font-bold text-gray-900">Storefront setup</h1>
        <p className="text-sm text-gray-500 mt-1">How your customer storefront looks and whether it accepts orders.</p>
        <a href={storefrontUrl} target="_blank" rel="noreferrer" className="control-link mt-2 text-sm font-medium text-indigo-600 hover:text-indigo-700">
          Preview customer storefront
        </a>
        <p className="mt-1 text-xs text-gray-500">The storefront is public on this tenant URL; saving settings publishes changes immediately.</p>
        <p className="mt-1 text-xs text-gray-500">Update product names, prices, availability, and photos in <a className="font-medium text-indigo-600 underline" href="/menu">Menu items</a>.</p>
      </div>

      {form.pageBuilder && (
        <StorefrontPageBuilderEditor
          value={form.pageBuilder}
          shopName={form.shopName}
          tagline={form.tagline}
          logoUrl={form.logoUrl}
          bannerImageUrl={form.bannerImageUrl}
          primaryColor={form.primaryColor}
          wallpaperUrl={form.wallpaperUrl}
          onChange={(pageBuilder: StorefrontPageBuilder) => setForm(current => current ? {
            ...current,
            pageBuilder,
            primaryColor: pageBuilder.theme?.primaryColor !== undefined ? pageBuilder.theme.primaryColor : current.primaryColor,
            wallpaperUrl: pageBuilder.theme?.backgroundImageUrl !== undefined ? pageBuilder.theme.backgroundImageUrl : current.wallpaperUrl,
          } : current)}
        />
      )}

      <section className="space-y-4">
        <div>
          <label className={label}>Storefront slug</label>
          <div className="flex items-center gap-2">
            <span className="shrink-0 text-sm text-gray-500">/shop/</span>
            <input className={input} maxLength={80} pattern="[a-z0-9]+(-[a-z0-9]+)*" title="Use lowercase letters, numbers, and single hyphens." value={form.storefrontSlug ?? ''} onChange={text('storefrontSlug')} placeholder="your-store" />
          </div>
          <p className="mt-1 text-xs text-gray-500">Use lowercase letters, numbers, and single hyphens. Leave blank to keep the existing /shop/ address.</p>
        </div>
        <div><label className={label}>Shop name<input className={input} maxLength={120} value={form.shopName ?? ''} onChange={text('shopName')} placeholder="Shown instead of your tenant name" /></label></div>
        <div><label className={label}>Tagline / motto / slogan<input className={input} maxLength={160} value={form.tagline ?? ''} onChange={text('tagline')} /></label></div>
        <div><label className={label}>Header content<textarea className={input} rows={2} maxLength={1000} value={form.headerContent ?? ''} onChange={text('headerContent')} placeholder="A short message shown beneath your shop name" /></label></div>
        <div><label className={label}>About<textarea className={input} rows={3} maxLength={2000} value={form.description ?? ''} onChange={text('description')} /></label></div>
        <div>
          <label className={label}>Logo image
          <input type="file" accept="image/jpeg,image/png,image/webp,image/gif" className={input} onChange={uploadLogo} disabled={uploadingLogo} /></label>
          {uploadingLogo && <p className="mt-1 text-xs text-gray-500">Uploading logo…</p>}
          {form.logoUrl && <img src={form.logoUrl} alt="Current storefront logo" className="mt-2 h-16 w-16 rounded-lg border object-cover" />}
          <label className={`${label} mt-3`}>Or provide an HTTPS image link or same-site upload path
          <input className={input} maxLength={500} value={form.logoUrl ?? ''} onChange={text('logoUrl')} /></label>
        </div>
        <div>
          <label className={label}>Brand colour</label>
          <div className="flex items-center gap-3">
            <input type="color" value={form.primaryColor ?? '#2563eb'} onChange={text('primaryColor')} className="h-10 w-14 border rounded-sm" aria-label="Brand colour picker" />
            <input className={input} placeholder="#2563eb" maxLength={7} value={form.primaryColor ?? ''} onChange={text('primaryColor')} aria-label="Brand colour hex value" />
          </div>
        </div>
        <div>
          <label className={label}>Banner image
          <input type="file" accept="image/jpeg,image/png,image/webp,image/gif" className={input} onChange={uploadBanner} disabled={uploadingBanner} /></label>
          {uploadingBanner && <p className="mt-1 text-xs text-gray-500">Uploading banner…</p>}
          {form.bannerImageUrl && <img src={form.bannerImageUrl} alt="Current storefront banner" className="mt-2 h-36 w-full rounded-lg border object-cover" />}
          <label className={`${label} mt-3`}>Or provide an HTTPS image link or same-site upload path
          <input type="text" className={input} maxLength={500} value={form.bannerImageUrl ?? ''} onChange={text('bannerImageUrl')} placeholder="https://…" /></label>
        </div>
        <div>
          <label className={label}>Storefront wallpaper
          <input type="file" accept="image/jpeg,image/png,image/webp,image/gif" className={input} onChange={uploadWallpaper} disabled={uploadingWallpaper} /></label>
          {uploadingWallpaper && <p className="mt-1 text-xs text-gray-500">Uploading wallpaper…</p>}
          {form.wallpaperUrl && <img src={form.wallpaperUrl} alt="Current storefront wallpaper" className="mt-2 h-28 w-full rounded-lg border object-cover" />}
          <label className={`${label} mt-3`}>Or provide an HTTPS image link or same-site upload path
          <input type="text" className={input} maxLength={500} value={form.wallpaperUrl ?? ''} onChange={text('wallpaperUrl')} placeholder="https://…" /></label>
        </div>
        <div>
          <label className={label}>Product hover effect
          <select className={input} value={form.productHoverEffect ?? 'lift'} onChange={event => setForm({ ...form, productHoverEffect: event.target.value as Settings['productHoverEffect'] })}>
            <option value="none">No hover effect</option>
            <option value="lift">Lift and highlight</option>
            <option value="reveal">Reveal product description</option>
            <option value="scale">Scale product card</option>
            <option value="glow">Highlight product card</option>
          </select></label>
        </div>
        <div>
          <label className={label}>Product transition
          <select className={input} value={form.productTransition ?? 'smooth'} onChange={event => setForm({ ...form, productTransition: event.target.value as Settings['productTransition'] })}>
            <option value="none">No transition</option>
            <option value="fast">Fast</option>
            <option value="smooth">Smooth</option>
            <option value="slow">Relaxed</option>
          </select></label>
        </div>
      </section>

      <section className="space-y-4">
        <h2 className="text-sm font-semibold uppercase tracking-wide text-gray-500">Customer policies</h2>
        <div><label className={label}>Footer content<textarea className={input} rows={3} maxLength={4000} value={form.footerContent ?? ''} onChange={text('footerContent')} placeholder="A closing message or additional customer information" /></label></div>
        <div>
          <label className={label}>Terms and conditions
          <textarea className={input} rows={6} maxLength={12000} value={form.termsAndConditions ?? ''} onChange={text('termsAndConditions')} /></label>
        </div>
        <div>
          <label className={label}>Privacy policy
          <textarea className={input} rows={6} maxLength={12000} value={form.privacyPolicy ?? ''} onChange={text('privacyPolicy')} /></label>
        </div>
        <p className="text-xs text-gray-500">Customers can view these as text pages from the storefront footer.</p>
      </section>

      <section className="space-y-4">
        <h2 className="text-sm font-semibold uppercase tracking-wide text-gray-500">Contact</h2>
        <div className="grid sm:grid-cols-2 gap-4">
          <div><label className={label}>Phone<input className={input} maxLength={32} value={form.contactPhone ?? ''} onChange={text('contactPhone')} /></label></div>
          <div><label className={label}>Email<input type="email" className={input} maxLength={254} value={form.contactEmail ?? ''} onChange={text('contactEmail')} /></label></div>
        </div>
        <div><label className={label}>Address<input className={input} maxLength={300} value={form.address ?? ''} onChange={text('address')} /></label></div>
        <div><label className={label}>Opening hours<input className={input} maxLength={500} placeholder="Mon–Fri 8am–9pm, Sat 10am–6pm" value={form.openingHours ?? ''} onChange={text('openingHours')} /></label></div>
      </section>

      <section className="space-y-4">
        <h2 className="text-sm font-semibold uppercase tracking-wide text-gray-500">Ordering</h2>
        <div><label className={label}>Minimum order amount
          <input type="number" min={0} step="0.01" className={input} value={form.minOrderAmount} onChange={(e) => setForm({ ...form, minOrderAmount: Number(e.target.value) })} /></label></div>
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={form.orderingPaused} onChange={(e) => setForm({ ...form, orderingPaused: e.target.checked })} />
          Pause online ordering (customers can still browse)
        </label>
        {form.orderingPaused && (
          <div><label className={label}>Message shown to customers<input className={input} maxLength={300} value={form.pausedMessage ?? ''} onChange={text('pausedMessage')} /></label></div>
        )}
      </section>

      <div className="sticky bottom-0 z-20 -mx-4 flex flex-wrap items-center justify-between gap-3 border-t border-gray-200 bg-white/95 px-4 py-3 shadow-[0_-4px_16px_rgba(15,23,42,0.06)] backdrop-blur sm:-mx-6 sm:px-6 lg:-mx-8 lg:px-8">
        <div aria-live="polite" className="min-w-0 flex-1">
          {msg ? <p role={msg.ok ? 'status' : 'alert'} className={`text-sm ${msg.ok ? 'text-green-700' : 'text-red-600'}`}>{msg.text}</p> : <p className="text-xs text-gray-500">Your storefront updates when you save.</p>}
        </div>
        <button disabled={saving} className="inline-flex min-h-11 items-center justify-center rounded-lg bg-brand-600 px-5 py-2 text-sm font-semibold text-white hover:bg-brand-700 disabled:cursor-not-allowed disabled:opacity-50">
          {saving ? 'Saving…' : 'Save and publish'}
        </button>
      </div>
    </form>
  );
}
