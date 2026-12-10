import { useCallback, useEffect, useId, useState, type FormEvent } from 'react';
import { api } from '../../lib/api';

interface ProviderSettings {
  values: Record<string, string>;
  configuredSecrets: string[];
  storedSecrets: string[];
  providerReady: Record<string, boolean>;
  updatedAt: string | null;
}

interface SettingField {
  key: string;
  label: string;
  type?: 'text' | 'url' | 'password';
}

const SECRET_KEYS = [
  'StorefrontChannels:UberEats:ClientSecret',
  'Oauth:Google:ClientSecret',
];

const PROVIDERS: Array<{
  key: string;
  name: string;
  description: string;
  enabledKey?: string;
  fields: SettingField[];
}> = [
  {
    key: 'google_oauth',
    name: 'Google Sign-in',
    description: 'Shared OAuth client for tenant staff sign-in. Register https://<app-domain>/auth/callback/google and https://<app-domain>/auth/link-callback/google as authorized redirect URIs in Google Cloud Console.',
    fields: [
      { key: 'Oauth:Google:ClientId', label: 'Google OAuth client ID' },
      { key: 'Oauth:Google:ClientSecret', label: 'Google OAuth client secret', type: 'password' },
    ],
  },
  {
    key: 'whatsapp',
    name: 'WhatsApp Business',
    description: 'Shared Meta Graph API version. Tenants enter their own account and webhook credentials.',
    fields: [
      { key: 'WhatsApp:ApiVersion', label: 'Meta Graph API version' },
    ],
  },
  {
    key: 'jumia',
    name: 'Jumia Eats',
    description: 'Approved vendor API endpoint and product feed paths.',
    enabledKey: 'StorefrontChannels:Providers:jumia:Enabled',
    fields: [
      { key: 'StorefrontChannels:Providers:jumia:BaseUrl', label: 'HTTPS base URL', type: 'url' },
      { key: 'StorefrontChannels:Providers:jumia:CreatePath', label: 'Create product path' },
      { key: 'StorefrontChannels:Providers:jumia:UpdatePath', label: 'Update product path' },
      { key: 'StorefrontChannels:Providers:jumia:DeletePath', label: 'Delete product path' },
      { key: 'StorefrontChannels:Providers:jumia:TokenPath', label: 'Token path' },
      { key: 'StorefrontChannels:Providers:jumia:CreateMethod', label: 'Create HTTP method' },
      { key: 'StorefrontChannels:Providers:jumia:UpdateMethod', label: 'Update HTTP method' },
      { key: 'StorefrontChannels:Providers:jumia:DeleteMethod', label: 'Delete HTTP method' },
      { key: 'StorefrontChannels:Providers:jumia:AuthHeaderName', label: 'Auth header name' },
      { key: 'StorefrontChannels:Providers:jumia:AuthScheme', label: 'Auth scheme' },
      { key: 'StorefrontChannels:Providers:jumia:RemoteProductIdJsonPath', label: 'Remote product ID JSON path' },
    ],
  },
  {
    key: 'bolt_food',
    name: 'Bolt Food',
    description: 'Approved delivery-provider API endpoint and product paths.',
    enabledKey: 'StorefrontChannels:Providers:bolt_food:Enabled',
    fields: [
      { key: 'StorefrontChannels:Providers:bolt_food:BaseUrl', label: 'HTTPS base URL', type: 'url' },
      { key: 'StorefrontChannels:Providers:bolt_food:CreatePath', label: 'Create product path' },
      { key: 'StorefrontChannels:Providers:bolt_food:UpdatePath', label: 'Update product path' },
      { key: 'StorefrontChannels:Providers:bolt_food:DeletePath', label: 'Delete product path' },
      { key: 'StorefrontChannels:Providers:bolt_food:CreateMethod', label: 'Create HTTP method' },
      { key: 'StorefrontChannels:Providers:bolt_food:UpdateMethod', label: 'Update HTTP method' },
      { key: 'StorefrontChannels:Providers:bolt_food:DeleteMethod', label: 'Delete HTTP method' },
      { key: 'StorefrontChannels:Providers:bolt_food:AuthHeaderName', label: 'Auth header name' },
      { key: 'StorefrontChannels:Providers:bolt_food:AuthScheme', label: 'Auth scheme' },
      { key: 'StorefrontChannels:Providers:bolt_food:RemoteProductIdJsonPath', label: 'Remote product ID JSON path' },
    ],
  },
  {
    key: 'uber_eats',
    name: 'Uber Eats',
    description: 'Marketplace OAuth application and callback URLs.',
    fields: [
      { key: 'StorefrontChannels:UberEats:ClientId', label: 'OAuth client ID' },
      { key: 'StorefrontChannels:UberEats:ClientSecret', label: 'OAuth client secret', type: 'password' },
      { key: 'StorefrontChannels:UberEats:RedirectUri', label: 'HTTPS callback URL', type: 'url' },
      { key: 'StorefrontChannels:UberEats:FrontendUrl', label: 'HTTPS dashboard URL', type: 'url' },
      { key: 'StorefrontChannels:UberEats:ApiBaseUrl', label: 'HTTPS API base URL', type: 'url' },
      { key: 'StorefrontChannels:UberEats:AuthBaseUrl', label: 'HTTPS OAuth base URL', type: 'url' },
      { key: 'StorefrontChannels:UberEats:Scopes', label: 'OAuth scopes' },
    ],
  },
];

export function PlatformStorefrontChannelsPanel() {
  const [settings, setSettings] = useState<ProviderSettings | null>(null);
  const [secretInputs, setSecretInputs] = useState<Record<string, string>>({});
  const [clearSecrets, setClearSecrets] = useState<string[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');

  const loadSettings = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      setSettings(await api.get<ProviderSettings>('/platform-admin/integrations/storefront-channels'));
    } catch (loadError) {
      setError(loadError instanceof Error ? loadError.message : 'Could not load storefront provider settings.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => { void loadSettings(); }, [loadSettings]);

  const updateValue = (key: string, value: string) => {
    setSettings(current => current
      ? { ...current, values: { ...current.values, [key]: value } }
      : current);
  };

  const updateSecret = (key: string, value: string) => {
    setSecretInputs(current => ({ ...current, [key]: value }));
    setClearSecrets(current => current.filter(secretKey => secretKey !== key));
  };

  const toggleClearSecret = (key: string) => {
    setSecretInputs(current => ({ ...current, [key]: '' }));
    setClearSecrets(current => current.includes(key)
      ? current.filter(secretKey => secretKey !== key)
      : [...current, key]);
  };

  const saveSettings = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!settings) return;
    setSaving(true);
    setError('');
    setMessage('');
    try {
      const values = { ...settings.values };
      for (const key of SECRET_KEYS) values[key] = secretInputs[key] ?? '';
      const updated = await api.put<ProviderSettings>('/platform-admin/integrations/storefront-channels', {
        values,
        clearSecrets,
      });
      setSettings(updated);
      setSecretInputs({});
      setClearSecrets([]);
      setMessage('Shared provider and OAuth settings saved.');
    } catch (saveError) {
      setError(saveError instanceof Error ? saveError.message : 'Could not save storefront provider settings.');
    } finally {
      setSaving(false);
    }
  };

  return (
    <section className="overflow-hidden rounded-2xl border border-slate-200/60 bg-white shadow-xs">
      <header className="border-b border-slate-100 px-6 py-5">
        <h2 className="text-base font-semibold text-slate-800">Shared provider settings</h2>
        <p className="mt-1 max-w-3xl text-sm text-slate-500">
          Configure the shared Google sign-in and Uber Eats OAuth apps, plus shared provider endpoints. Tenant merchant credentials remain tenant-scoped.
        </p>
      </header>

      {error && (
        <div className="mx-6 mt-5 rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-sm text-red-700" role="alert">
          {error}
          <button type="button" className="ml-3 font-semibold underline" onClick={() => void loadSettings()}>Retry</button>
        </div>
      )}
      {message && <p className="mx-6 mt-5 text-sm text-emerald-700" role="status">{message}</p>}
      {loading ? (
        <p className="px-6 py-8 text-sm text-slate-500" role="status">Loading platform provider settings…</p>
      ) : settings ? (
        <form onSubmit={event => void saveSettings(event)}>
          <div className="divide-y divide-slate-100 px-6">
            {PROVIDERS.map(provider => (
              <fieldset key={provider.key} className="py-6">
                <legend className="mb-1 text-sm font-semibold text-slate-800">{provider.name}</legend>
                <div className="mb-4 flex flex-wrap items-start justify-between gap-3">
                  <p className="text-sm text-slate-500">{provider.description}</p>
                  <span className={`rounded-full px-2.5 py-1 text-xs font-semibold ${
                    settings.providerReady[provider.key]
                      ? 'bg-emerald-50 text-emerald-700'
                      : 'bg-amber-50 text-amber-800'
                  }`}>
                    {settings.providerReady[provider.key] ? 'Ready' : 'Setup required'}
                  </span>
                </div>

                {provider.enabledKey && (
                  <label className="mb-4 inline-flex items-center gap-2 text-sm font-medium text-slate-700">
                    <input
                      type="checkbox"
                      checked={settings.values[provider.enabledKey] === 'true'}
                      onChange={event => updateValue(provider.enabledKey!, String(event.target.checked))}
                      className="size-4 rounded border-slate-300 text-indigo-600 focus:ring-indigo-500"
                    />
                    Enable this provider for tenant connections
                  </label>
                )}

                <div className="grid gap-4 md:grid-cols-2">
                  {provider.fields.map(field => (
                    <SettingsField
                      key={field.key}
                      field={field}
                      value={settings.values[field.key] ?? ''}
                      secretValue={secretInputs[field.key] ?? ''}
                      secretConfigured={settings.configuredSecrets.includes(field.key)}
                      secretStored={settings.storedSecrets.includes(field.key)}
                      clearPending={clearSecrets.includes(field.key)}
                      onChange={value => field.type === 'password'
                        ? updateSecret(field.key, value)
                        : updateValue(field.key, value)}
                      onClear={() => toggleClearSecret(field.key)}
                    />
                  ))}
                </div>
              </fieldset>
            ))}
          </div>

          <footer className="flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 bg-slate-50/70 px-6 py-4">
            <p className="text-xs text-slate-500">
              Shared OAuth app credentials and provider endpoints apply across tenants. Merchant accounts and tenant provider credentials remain tenant-scoped.
            </p>
            <button
              type="submit"
              disabled={saving}
              className="rounded-xl bg-indigo-600 px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-indigo-700 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-indigo-500 focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50"
            >
              {saving ? 'Saving…' : 'Save shared settings'}
            </button>
          </footer>
        </form>
      ) : null}
    </section>
  );
}

function SettingsField({
  field,
  value,
  secretValue,
  secretConfigured,
  secretStored,
  clearPending,
  onChange,
  onClear,
}: {
  field: SettingField;
  value: string;
  secretValue: string;
  secretConfigured: boolean;
  secretStored: boolean;
  clearPending: boolean;
  onChange: (value: string) => void;
  onClear: () => void;
}) {
  const id = useId();
  const isSecret = field.type === 'password';
  return (
    <div>
      <label htmlFor={id} className="mb-1.5 block text-xs font-semibold text-slate-600">{field.label}</label>
      <input
        id={id}
        type={field.type ?? 'text'}
        value={isSecret ? secretValue : value}
        onChange={event => onChange(event.target.value)}
        autoComplete={isSecret ? 'new-password' : undefined}
        placeholder={isSecret && secretConfigured ? 'Saved; enter a new value to rotate' : ''}
        className="w-full rounded-xl border border-slate-300 bg-white px-3 py-2.5 text-sm text-slate-800 outline-none transition placeholder:text-slate-500 focus-visible:border-indigo-500 focus-visible:ring-2 focus-visible:ring-indigo-500/30"
      />
      {isSecret && (
        <div className="mt-1.5 flex flex-wrap items-center justify-between gap-2">
          <p className="text-xs text-slate-500">
            {secretConfigured ? 'A secret is configured; it is hidden.' : 'No secret is configured.'}
            {secretStored ? ' Stored securely by the dashboard.' : ''}
          </p>
          {secretStored && (
            <button type="button" onClick={onClear} className="text-xs font-semibold text-red-700 underline underline-offset-2">
              {clearPending ? 'Undo removal' : 'Remove saved secret'}
            </button>
          )}
        </div>
      )}
    </div>
  );
}
