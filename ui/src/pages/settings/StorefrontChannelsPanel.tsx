import { useState } from 'react';
import { confirmAction, ErrorBanner, LoadingSpinner, VenueSelector } from '../../components/shared';
import { useApi } from '../../hooks/useApi';
import { useAuth } from '../../hooks/useAuth';
import {
  storefrontChannelSyncApi,
  type StorefrontChannelInboundOrderDto,
  type StorefrontChannelProviderDto,
  type StorefrontChannelReviewDto,
} from '../../lib/services';

type ChannelProductSnapshot = {
  name?: string;
  category?: string | null;
  price?: number;
  isAvailable?: boolean;
};

function readSnapshot(json: string): ChannelProductSnapshot | null {
  try {
    const snapshot: unknown = JSON.parse(json);
    if (typeof snapshot !== 'object' || snapshot === null) return null;
    return snapshot as ChannelProductSnapshot;
  } catch {
    return null;
  }
}

export function StorefrontChannelsPanel() {
  const { user } = useAuth();
  const oauthQuery = new URLSearchParams(window.location.search);
  const [venueId, setVenueId] = useState(oauthQuery.get('uberEatsVenueId') ?? '');
  const [uberSessionId, setUberSessionId] = useState(oauthQuery.get('uberEatsSessionId'));
  const [uberStoreId, setUberStoreId] = useState('');
  const [credentials, setCredentials] = useState<Record<string, {
    accountId: string;
    accessToken: string;
    whatsappBusinessAccountId: string;
    catalogId: string;
    whatsappVerifyToken: string;
    whatsappAppSecret: string;
    jumiaClientId: string;
    jumiaBrandCode: string;
    jumiaBrandName: string;
    jumiaCategoryCode: string;
    jumiaCategoryName: string;
    jumiaBusinessClientCodes: string;
    boltIntegratorId: string;
    boltRegionId: string;
  }>>({});
  const [busyKey, setBusyKey] = useState('');
  const [actionError, setActionError] = useState('');
  const [message, setMessage] = useState('');
  const [webhookSetup, setWebhookSetup] = useState<{ provider: string; path: string; secret: string } | null>(null);
  const oauthError = oauthQuery.get('uberEatsError');
  const uberOAuthError = oauthError
    ? oauthError === 'authorization_denied'
      ? 'Uber Eats authorization was cancelled.'
      : 'Uber Eats authorization could not be completed. Start the connection again.'
    : '';
  const {
    data: uberStores,
    loading: uberStoresLoading,
    error: uberStoresError,
    refresh: refreshUberStores,
  } = useApi(
    () => storefrontChannelSyncApi.uberEatsStores(uberSessionId!),
    [uberSessionId],
    !!uberSessionId,
  );
  const { data: channels, loading, error, refresh } = useApi(
    () => storefrontChannelSyncApi.channels(venueId),
    [venueId],
    !!venueId,
  );
  const {
    data: reviews,
    loading: reviewsLoading,
    error: reviewsError,
    refresh: refreshReviews,
  } = useApi(
    () => storefrontChannelSyncApi.reviews(venueId),
    [venueId],
    !!venueId,
  );
  const {
    data: inboundOrders,
    loading: inboundOrdersLoading,
    error: inboundOrdersError,
    refresh: refreshInboundOrders,
  } = useApi(
    () => storefrontChannelSyncApi.inboundOrders(venueId),
    [venueId],
    !!venueId,
  );

  const refreshAll = async () => {
    await Promise.all([refresh(), refreshReviews(), refreshInboundOrders()]);
  };

  const startUberEatsOAuth = async () => {
    if (!venueId) {
      setActionError('Choose a venue before connecting Uber Eats.');
      return;
    }
    setBusyKey('uber_eats');
    setActionError('');
    try {
      const result = await storefrontChannelSyncApi.startUberEatsOAuth(venueId);
      window.location.assign(result.authorizeUrl);
    } catch (err) {
      setActionError(err instanceof Error ? err.message : 'Could not start Uber Eats authorization.');
      setBusyKey('');
    }
  };

  const activateUberEatsStore = async () => {
    if (!uberSessionId || !uberStoreId) return;
    setBusyKey('uber_eats');
    setActionError('');
    setMessage('');
    try {
      await storefrontChannelSyncApi.activateUberEatsStore(uberSessionId, uberStoreId);
      setUberSessionId(null);
      setUberStoreId('');
      window.history.replaceState(null, '', `${window.location.pathname}${window.location.hash}`);
      setMessage('Uber Eats store connected. Existing menu items are queued for review before publishing.');
      await refreshAll();
    } catch (err) {
      setActionError(err instanceof Error ? err.message : 'Could not activate this Uber Eats store.');
      await refreshUberStores();
    } finally {
      setBusyKey('');
    }
  };

  const connect = async (provider: StorefrontChannelProviderDto) => {
    const form = credentials[provider.provider] ?? {
      accountId: '',
      accessToken: '',
      whatsappBusinessAccountId: '',
      catalogId: '',
      whatsappVerifyToken: '',
      whatsappAppSecret: '',
      jumiaClientId: '',
      jumiaBrandCode: '',
      jumiaBrandName: '',
      jumiaCategoryCode: '',
      jumiaCategoryName: '',
      jumiaBusinessClientCodes: '',
      boltIntegratorId: '',
      boltRegionId: '',
    };
    const accountId = form.accountId.trim() || provider.connection?.externalAccountId || '';
    if (provider.provider === 'jumia'
      && !provider.connection
      && (!form.jumiaClientId.trim()
        || !form.jumiaBrandCode.trim()
        || Number(form.jumiaBrandCode) <= 0
        || !form.jumiaBrandName.trim()
        || !form.jumiaCategoryCode.trim()
        || Number(form.jumiaCategoryCode) <= 0
        || !form.jumiaCategoryName.trim())) {
      setActionError('Enter this tenant’s Jumia client ID, brand, and category details.');
      return;
    }
    if (provider.provider === 'bolt_food'
      && !provider.connection
      && (!form.boltIntegratorId.trim() || !form.boltRegionId.trim())) {
      setActionError('Enter the Bolt Food Integrator ID and Bolt Stores Region ID.');
      return;
    }
    if (provider.provider === 'whatsapp'
      && !provider.connection
      && (!form.whatsappBusinessAccountId.trim()
        || !form.catalogId.trim()
        || !form.whatsappVerifyToken.trim()
        || !form.whatsappAppSecret.trim())) {
      setActionError('Enter this tenant’s WhatsApp Business Account ID, catalog ID, verify token, and Meta app secret.');
      return;
    }
    if (!venueId || !accountId || (!provider.connection && !form.accessToken.trim())) {
      setActionError('Choose a venue and enter the channel account ID and access token.');
      return;
    }

    setBusyKey(provider.provider);
    setActionError('');
    setMessage('');
    try {
      await storefrontChannelSyncApi.configure({
        venueId,
        provider: provider.provider,
        externalAccountId: accountId,
        accessToken: form.accessToken.trim(),
        whatsappBusinessAccountId: form.whatsappBusinessAccountId.trim(),
        catalogId: form.catalogId.trim(),
        whatsappVerifyToken: form.whatsappVerifyToken.trim(),
        whatsappAppSecret: form.whatsappAppSecret.trim(),
        jumiaClientId: form.jumiaClientId.trim(),
        jumiaBrandCode: form.jumiaBrandCode.trim() ? Number(form.jumiaBrandCode) : undefined,
        jumiaBrandName: form.jumiaBrandName.trim(),
        jumiaCategoryCode: form.jumiaCategoryCode.trim() ? Number(form.jumiaCategoryCode) : undefined,
        jumiaCategoryName: form.jumiaCategoryName.trim(),
        jumiaBusinessClientCodes: form.jumiaBusinessClientCodes.trim(),
        boltIntegratorId: form.boltIntegratorId.trim(),
        boltRegionId: form.boltRegionId.trim() ? Number(form.boltRegionId) : undefined,
      });
      setCredentials(current => ({
        ...current,
        [provider.provider]: {
          accountId: '',
          accessToken: '',
          whatsappBusinessAccountId: '',
          catalogId: '',
          whatsappVerifyToken: '',
          whatsappAppSecret: '',
          jumiaClientId: '',
          jumiaBrandCode: '',
          jumiaBrandName: '',
          jumiaCategoryCode: '',
          jumiaCategoryName: '',
          jumiaBusinessClientCodes: '',
          boltIntegratorId: '',
          boltRegionId: '',
        },
      }));
      setMessage(provider.connection
        ? `${provider.name} credentials updated for this venue.`
        : `${provider.name} credentials saved for this venue. Existing active menu items are now awaiting review.`);
      await refreshAll();
    } catch (err) {
      setActionError(err instanceof Error ? err.message : `Could not connect ${provider.name}.`);
    } finally {
      setBusyKey('');
    }
  };

  const disconnect = async (provider: StorefrontChannelProviderDto) => {
    if (!provider.connection || !await confirmAction(`Disconnect ${provider.name}? Pending reviews will be removed and the stored token erased. Existing listings remain on the external channel; local product mappings are retained for reconnecting the same account.`)) return;
    setBusyKey(provider.provider);
    setActionError('');
    setMessage('');
    try {
      await storefrontChannelSyncApi.disconnect(provider.connection.id);
      setMessage(`${provider.name} disconnected.`);
      await refreshAll();
    } catch (err) {
      setActionError(err instanceof Error ? err.message : `Could not disconnect ${provider.name}.`);
    } finally {
      setBusyKey('');
    }
  };

  const generateWebhookSecret = async (provider: StorefrontChannelProviderDto) => {
    if (!provider.connection) return;
    setBusyKey(provider.provider);
    setActionError('');
    setWebhookSetup(null);
    try {
      const result = await storefrontChannelSyncApi.rotateWebhookSecret(provider.connection.id);
      setWebhookSetup({ provider: provider.name, path: result.webhookPath, secret: result.webhookSecret });
    } catch (err) {
      setActionError(err instanceof Error ? err.message : 'Could not generate the webhook secret.');
    } finally {
      setBusyKey('');
    }
  };

  const retryInboundOrder = async (order: StorefrontChannelInboundOrderDto) => {
    setBusyKey(order.id);
    setActionError('');
    try {
      await storefrontChannelSyncApi.retryInboundOrder(order.id);
      setMessage(`Order ${order.externalOrderId} queued for import.`);
      await refreshInboundOrders();
    } catch (err) {
      setActionError(err instanceof Error ? err.message : 'Could not retry the channel order.');
      await refreshInboundOrders();
    } finally {
      setBusyKey('');
    }
  };

  const actOnReview = async (review: StorefrontChannelReviewDto, action: 'approve' | 'reject' | 'retry') => {
    setBusyKey(review.id);
    setActionError('');
    setMessage('');
    try {
      if (action === 'approve') await storefrontChannelSyncApi.approve(review.id);
      else if (action === 'retry') await storefrontChannelSyncApi.retry(review.id);
      else await storefrontChannelSyncApi.reject(review.id);
      setMessage(action === 'reject'
        ? 'Change rejected.'
        : 'Change queued. Channel sync will run in the background.');
      await refreshReviews();
    } catch (err) {
      setActionError(err instanceof Error ? err.message : 'Channel update failed.');
      await refreshReviews();
    } finally {
      setBusyKey('');
    }
  };

  if (!venueId) {
    return (
      <section className="space-y-5">
        <div>
          <h3 className="text-lg font-semibold text-gray-900">Storefront sales channels</h3>
          <p className="mt-1 text-sm text-gray-600">Connect approved channels and review catalog changes before they are published.</p>
        </div>
        <div className="card p-5">
          <label className="block text-sm font-medium text-gray-700">Venue</label>
          <VenueSelector value={venueId} onChange={setVenueId} />
          <p className="mt-2 text-xs text-gray-500">Channel connections and review queues are managed per venue.</p>
        </div>
      </section>
    );
  }

  if (loading) return <LoadingSpinner message="Loading sales channels..." />;

  return (
    <section className="space-y-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h3 className="text-lg font-semibold text-gray-900">Storefront sales channels</h3>
          <p className="mt-1 text-sm text-gray-600">Menu changes are queued for review. Only approved changes are sent to a connected channel.</p>
        </div>
        <div className="min-w-56">
          <label className="block text-xs font-medium text-gray-600">Venue</label>
          <VenueSelector value={venueId} onChange={setVenueId} />
        </div>
      </div>

      {error && <ErrorBanner error={error} onRetry={refresh} />}
      {(actionError || uberOAuthError) && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{actionError || uberOAuthError}</p>}
      {message && <p role="status" className="rounded-lg bg-green-50 p-3 text-sm text-green-800">{message}</p>}

      {uberSessionId && (
        <div className="card space-y-3 p-5">
          <div>
            <h4 className="font-semibold text-gray-900">Choose an Uber Eats store</h4>
            <p className="mt-1 text-sm text-gray-600">Select the location to connect to this venue. Uber Eats access is used only to list and provision your stores.</p>
          </div>
          {uberStoresError ? <ErrorBanner error={uberStoresError} onRetry={refreshUberStores} />
            : uberStoresLoading ? <LoadingSpinner message="Loading Uber Eats stores..." />
              : (
                <>
                  {!uberStores?.length
                    ? <p className="text-sm text-gray-500">No Uber Eats stores were returned for this account.</p>
                    : (
                      <label className="block text-sm font-medium text-gray-700">
                        Store
                        <select className="input-field mt-1" value={uberStoreId} onChange={event => setUberStoreId(event.target.value)}>
                          <option value="">Select a store</option>
                          {uberStores.map(store => (
                            <option key={store.storeId} value={store.storeId}>
                              {store.name}{store.address ? ` — ${store.address}` : ''}
                            </option>
                          ))}
                        </select>
                      </label>
                    )}
                  <button type="button" className="btn-primary" disabled={!uberStoreId || busyKey === 'uber_eats'} onClick={() => void activateUberEatsStore()}>
                    {busyKey === 'uber_eats' ? 'Connecting…' : 'Connect selected store'}
                  </button>
                </>
              )}
        </div>
      )}

      <div className="grid gap-4 lg:grid-cols-2">
        {(channels ?? []).map(provider => {
          const form = credentials[provider.provider] ?? {
            accountId: '',
            accessToken: '',
            whatsappBusinessAccountId: '',
            catalogId: '',
            whatsappVerifyToken: '',
            whatsappAppSecret: '',
            jumiaClientId: '',
            jumiaBrandCode: '',
            jumiaBrandName: '',
            jumiaCategoryCode: '',
            jumiaCategoryName: '',
            jumiaBusinessClientCodes: '',
            boltIntegratorId: '',
            boltRegionId: '',
          };
          const isOwner = user?.role === 'Owner';
          return (
            <article key={provider.provider} className="card space-y-4 p-5">
              <div className="flex items-start justify-between gap-3">
                <div>
                  <h4 className="font-semibold text-gray-900">{provider.name}</h4>
                  <p className="mt-1 text-xs text-gray-500">
                    {provider.connection
                      ? `Credentials saved for account ${provider.connection.externalAccountId}`
                      : 'Configure this venue’s provider account'}
                  </p>
                </div>
                <span className={`rounded-full px-2.5 py-1 text-xs font-medium ${provider.connection ? 'bg-blue-50 text-blue-700' : 'bg-gray-100 text-gray-600'}`}>
                  {provider.connection ? 'Configured' : 'Not configured'}
                </span>
              </div>

              {!provider.endpointConfigured && (
                <p className="rounded-md bg-amber-50 p-3 text-xs text-amber-900">
                  {provider.configurationMessage} This venue’s credentials can still be saved here; channel syncing will be available after shared platform setup is complete.
                </p>
              )}

              {provider.connection && (
                <>
                  {provider.provider === 'whatsapp' && (
                    <p className="rounded-md bg-gray-50 p-3 text-xs text-gray-600">
                      Set this tenant’s Meta webhook callback URL to{' '}
                      <code>/api/v1/webhooks/storefront-channels/{provider.connection.id}/whatsapp</code>{' '}
                      and use the verify token saved above. Incoming webhook signatures are checked with this tenant’s Meta app secret.
                    </p>
                  )}
                  <div className="flex items-center justify-between gap-3 rounded-md bg-gray-50 p-3 text-xs text-gray-600">
                    <span>{provider.provider === 'uber_eats' ? 'Connected through secure Uber OAuth authorization.' : 'Access token is encrypted and never displayed.'}</span>
                    {isOwner && (
                      <div className="flex gap-2">
                        {provider.provider !== 'uber_eats' && (
                          <button type="button" className="btn-secondary" disabled={busyKey === provider.provider} onClick={() => void generateWebhookSecret(provider)}>
                            Generate order webhook secret
                          </button>
                        )}
                        <button type="button" className="btn-secondary" disabled={busyKey === provider.provider} onClick={() => void disconnect(provider)}>
                          Disconnect
                        </button>
                      </div>
                    )}
                  </div>
                  {provider.provider === 'uber_eats' && (
                    <p className="rounded-md bg-gray-50 p-3 text-xs text-gray-600">
                      Set your Uber Developer Dashboard primary webhook URL to <code>/api/v1/webhooks/uber-eats/orders</code>. Order events are verified with your app client secret.
                    </p>
                  )}
                </>
              )}

              {provider.provider === 'uber_eats' && isOwner && provider.endpointConfigured && (
                <div className="space-y-3">
                  <p className="text-sm text-gray-600">
                    {provider.connection
                      ? 'Reauthorize your Uber account or select its provisioned store for this venue.'
                      : 'Authorize your Uber account, then choose which provisioned store belongs to this venue.'}
                  </p>
                  <button type="button" className="btn-primary" disabled={busyKey === provider.provider} onClick={() => void startUberEatsOAuth()}>
                    {busyKey === provider.provider ? 'Redirecting…' : provider.connection ? 'Reconnect with Uber Eats' : 'Connect with Uber Eats'}
                  </button>
                </div>
              )}

              {provider.provider !== 'uber_eats' && isOwner && (
                <div className="space-y-3">
                  {provider.provider === 'jumia' && (
                    <label className="block text-sm font-medium text-gray-700">
                      Jumia Vendor Client ID
                      <input
                        className="input-field mt-1"
                        maxLength={200}
                        value={form.jumiaClientId}
                        placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                        onChange={event => setCredentials(current => ({
                          ...current,
                          [provider.provider]: { ...form, jumiaClientId: event.target.value },
                        }))}
                      />
                    </label>
                  )}
                  {provider.provider === 'jumia' && (
                    <>
                      <label className="block text-sm font-medium text-gray-700">
                        Jumia brand code
                        <input
                          className="input-field mt-1"
                          type="number"
                          min="1"
                          value={form.jumiaBrandCode}
                          placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, jumiaBrandCode: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Jumia brand name
                        <input
                          className="input-field mt-1"
                          maxLength={200}
                          value={form.jumiaBrandName}
                          placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, jumiaBrandName: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Jumia category code
                        <input
                          className="input-field mt-1"
                          type="number"
                          min="1"
                          value={form.jumiaCategoryCode}
                          placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, jumiaCategoryCode: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Jumia category name
                        <input
                          className="input-field mt-1"
                          maxLength={200}
                          value={form.jumiaCategoryName}
                          placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, jumiaCategoryName: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Jumia business client codes
                        <input
                          className="input-field mt-1"
                          maxLength={1000}
                          value={form.jumiaBusinessClientCodes}
                          placeholder={provider.connection ? 'Comma-separated; leave blank to keep current values' : 'Comma-separated'}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, jumiaBusinessClientCodes: event.target.value },
                          }))}
                        />
                      </label>
                    </>
                  )}
                  {provider.provider === 'bolt_food' && (
                    <>
                      <label className="block text-sm font-medium text-gray-700">
                        Bolt Food Integrator ID
                        <input
                          className="input-field mt-1"
                          maxLength={200}
                          value={form.boltIntegratorId ?? ''}
                          placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, boltIntegratorId: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Bolt Stores Region ID
                        <input
                          className="input-field mt-1"
                          type="number"
                          min="1"
                          value={form.boltRegionId ?? ''}
                          placeholder={provider.connection ? 'Leave blank to keep the current value' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, boltRegionId: event.target.value },
                          }))}
                        />
                      </label>
                    </>
                  )}
                  <label className="block text-sm font-medium text-gray-700">
                    {provider.provider === 'meta'
                      ? 'Meta product catalog ID'
                      : provider.provider === 'whatsapp'
                        ? 'WhatsApp Phone Number ID'
                        : 'Channel account / shop ID'}
                    <input
                      className="input-field mt-1"
                      maxLength={200}
                      disabled={!!provider.connection}
                      value={form.accountId || provider.connection?.externalAccountId || ''}
                      onChange={event => setCredentials(current => ({
                        ...current,
                        [provider.provider]: { ...form, accountId: event.target.value },
                      }))}
                    />
                  </label>
                  {provider.provider === 'whatsapp' && (
                    <>
                      <label className="block text-sm font-medium text-gray-700">
                        WhatsApp Business Account ID
                        <input
                          className="input-field mt-1"
                          maxLength={200}
                          value={form.whatsappBusinessAccountId}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, whatsappBusinessAccountId: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Meta Product Catalog ID
                        <input
                          className="input-field mt-1"
                          maxLength={200}
                          value={form.catalogId}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, catalogId: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        WhatsApp webhook verify token
                        <input
                          className="input-field mt-1"
                          type="password"
                          autoComplete="new-password"
                          maxLength={8192}
                          value={form.whatsappVerifyToken}
                          placeholder={provider.connection ? 'Leave blank to keep the saved token' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, whatsappVerifyToken: event.target.value },
                          }))}
                        />
                      </label>
                      <label className="block text-sm font-medium text-gray-700">
                        Meta app secret
                        <input
                          className="input-field mt-1"
                          type="password"
                          autoComplete="new-password"
                          maxLength={8192}
                          value={form.whatsappAppSecret}
                          placeholder={provider.connection ? 'Leave blank to keep the saved secret' : ''}
                          onChange={event => setCredentials(current => ({
                            ...current,
                            [provider.provider]: { ...form, whatsappAppSecret: event.target.value },
                          }))}
                        />
                      </label>
                      <p className="text-xs text-gray-500">Webhook secrets are encrypted and never shown after saving.</p>
                    </>
                  )}
                  <label className="block text-sm font-medium text-gray-700">
                    {provider.provider === 'jumia' ? 'Jumia refresh token' : 'Access token'}
                    <input
                      className="input-field mt-1"
                      type="password"
                      autoComplete="new-password"
                      maxLength={8192}
                      value={form.accessToken}
                      placeholder={provider.connection ? 'Leave blank to keep the current token' : ''}
                      onChange={event => setCredentials(current => ({
                        ...current,
                        [provider.provider]: { ...form, accessToken: event.target.value },
                      }))}
                    />
                  </label>
                  <button type="button" className="btn-primary" disabled={busyKey === provider.provider} onClick={() => void connect(provider)}>
                    {busyKey === provider.provider ? 'Saving…' : provider.connection ? 'Update tenant credentials' : 'Save tenant credentials'}
                  </button>
                </div>
              )}
              {!isOwner && !provider.connection && (
                <p className="text-xs text-gray-500">An Owner must configure channel credentials.</p>
              )}
            </article>
          );
        })}
      </div>

      {webhookSetup && (
        <div className="rounded-lg border border-amber-300 bg-amber-50 p-4 text-sm text-amber-950">
          <p className="font-semibold">{webhookSetup.provider} normalized-order webhook</p>
          <p className="mt-1">Copy this secret now; it is shown only once. Send it in the <code>X-Storefront-Webhook-Secret</code> header.</p>
          <p className="mt-2 break-all"><span className="font-medium">Path:</span> <code>{webhookSetup.path}</code></p>
          <p className="mt-1 break-all"><span className="font-medium">Secret:</span> <code>{webhookSetup.secret}</code></p>
          <p className="mt-2 text-xs">This endpoint accepts the normalized order format. A provider-specific webhook adapter must verify and translate native provider payloads before they are connected.</p>
        </div>
      )}

      <div className="card overflow-hidden">
        <div className="border-b border-gray-200 px-5 py-4">
          <h4 className="font-semibold text-gray-900">Catalog changes for review</h4>
          <p className="mt-1 text-xs text-gray-500">New and updated menu items, prices, availability, and photos appear here before channel sync.</p>
        </div>
        {reviewsError ? <ErrorBanner error={reviewsError} onRetry={refreshReviews} />
          : reviewsLoading ? <LoadingSpinner message="Loading review queue..." />
            : !reviews?.length ? <p className="p-5 text-sm text-gray-500">No catalog changes for this venue.</p>
              : (
                <div className="divide-y divide-gray-100">
                  {reviews.map(review => {
                    const snapshot = readSnapshot(review.snapshotJson);
                    return (
                      <div key={review.id} className="flex flex-wrap items-center justify-between gap-4 p-5">
                        <div className="min-w-56 flex-1">
                          <div className="flex flex-wrap items-center gap-2">
                            <span className="font-medium text-gray-900">{snapshot?.name ?? 'Menu item'}</span>
                            <span className="rounded bg-gray-100 px-2 py-0.5 text-xs text-gray-600">{review.providerName}</span>
                            <span className="rounded bg-blue-50 px-2 py-0.5 text-xs text-blue-700">{review.operation === 'delete' ? 'Remove' : review.status.replace('_', ' ')}</span>
                          </div>
                          <p className="mt-1 text-sm text-gray-600">
                            {snapshot?.category || 'Uncategorized'} · {typeof snapshot?.price === 'number' ? snapshot.price.toFixed(2) : 'Price unavailable'}
                            {snapshot?.isAvailable === false ? ' · Unavailable' : ''}
                          </p>
                          {review.lastError && <p role="alert" className="mt-1 text-xs text-red-700">{review.lastError}</p>}
                        </div>
                        <div className="flex gap-2">
                          {review.status === 'pending_review' && (
                            <>
                              <button type="button" className="btn-secondary" disabled={busyKey === review.id} onClick={() => void actOnReview(review, 'reject')}>Reject</button>
                              <button type="button" className="btn-primary" disabled={busyKey === review.id} onClick={() => void actOnReview(review, 'approve')}>{busyKey === review.id ? 'Syncing…' : 'Approve & sync'}</button>
                            </>
                          )}
                          {review.status === 'failed' && (
                            <button type="button" className="btn-primary" disabled={busyKey === review.id} onClick={() => void actOnReview(review, 'retry')}>{busyKey === review.id ? 'Retrying…' : 'Retry sync'}</button>
                          )}
                          {review.status === 'synced' && <span className="text-xs text-green-700">Synced {review.syncedAt ? new Date(review.syncedAt).toLocaleString() : ''}</span>}
                          {review.status === 'syncing' && <span className="text-xs text-amber-700">Sync in progress</span>}
                          {review.status === 'queued' && <span className="text-xs text-amber-700">Queued for background sync</span>}
                          {review.status === 'rejected' && <span className="text-xs text-gray-500">Rejected</span>}
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
      </div>

      <div className="card overflow-hidden">
        <div className="border-b border-gray-200 px-5 py-4">
          <h4 className="font-semibold text-gray-900">Incoming channel orders</h4>
          <p className="mt-1 text-xs text-gray-500">Accepted normalized orders are imported through the local order and inventory transaction.</p>
        </div>
        {inboundOrdersError ? <ErrorBanner error={inboundOrdersError} onRetry={refreshInboundOrders} />
          : inboundOrdersLoading ? <LoadingSpinner message="Loading incoming orders..." />
            : !inboundOrders?.length ? <p className="p-5 text-sm text-gray-500">No incoming channel orders.</p>
              : (
                <div className="divide-y divide-gray-100">
                  {inboundOrders.map(order => (
                    <div key={order.id} className="flex flex-wrap items-center justify-between gap-4 p-5">
                      <div className="min-w-56 flex-1">
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="font-medium text-gray-900">Order {order.externalOrderId}</span>
                          <span className="rounded bg-gray-100 px-2 py-0.5 text-xs text-gray-600">{order.provider}</span>
                          <span className={`rounded px-2 py-0.5 text-xs ${order.status === 'imported' ? 'bg-green-50 text-green-700' : order.status === 'failed' ? 'bg-red-50 text-red-700' : 'bg-amber-50 text-amber-700'}`}>{order.status}</span>
                        </div>
                        {order.localOrderId && <p className="mt-1 text-xs text-gray-500">Local order: {order.localOrderId}</p>}
                        {order.lastError && <p role="alert" className="mt-1 text-xs text-red-700">{order.lastError}</p>}
                      </div>
                      {order.status === 'failed' && (
                        <button type="button" className="btn-primary" disabled={busyKey === order.id} onClick={() => void retryInboundOrder(order)}>
                          {busyKey === order.id ? 'Queuing…' : 'Retry import'}
                        </button>
                      )}
                    </div>
                  ))}
                </div>
              )}
      </div>
    </section>
  );
}
