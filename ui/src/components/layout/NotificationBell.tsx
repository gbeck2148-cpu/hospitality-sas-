import { useEffect, useRef, useState } from 'react';
import { Bell, Check, CheckCheck } from 'lucide-react';
import { notificationsApi, type InAppNotificationDto } from '../../lib/services';

/**
 * Polling-based, not SignalR-based, despite the backend already
 * pushing "notification:new" live over TenantEventsHub (see
 * UserNotificationRealtimeSender) — this codebase's frontend has no
 * @microsoft/signalr dependency yet anywhere (checked: no other page
 * opens a HubConnection), and adding one is a bigger, separate change
 * (connection lifecycle, auth token handoff to the WS handshake,
 * reconnect/backoff) than this component should silently take on.
 * 30s polling is a deliberate, honest placeholder: correct behavior
 * today, with the real-time upgrade path already built server-side
 * and ready whenever someone wires up a HubConnection here.
 */
const POLL_INTERVAL_MS = 30_000;

export function NotificationBell() {
  const [open, setOpen] = useState(false);
  const [items, setItems] = useState<InAppNotificationDto[]>([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const [loading, setLoading] = useState(true);
  const [markingAllRead, setMarkingAllRead] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const containerRef = useRef<HTMLDivElement>(null);

  const load = async (showLoading = false) => {
    if (showLoading) setLoading(true);
    setError(null);
    try {
      const page = await notificationsApi.inbox({ take: 10 });
      setItems(page.items);
      setUnreadCount(page.unreadCount);
    } catch {
      setError('Notifications could not be loaded. Retry to check for updates.');
    } finally {
      if (showLoading) setLoading(false);
    }
  };

  useEffect(() => {
    void load(true);
    const interval = setInterval(() => void load(), POLL_INTERVAL_MS);
    return () => clearInterval(interval);
  }, []);

  useEffect(() => {
    function handleClickOutside(e: MouseEvent) {
      if (containerRef.current && !containerRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    }
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  const handleOpen = () => {
    setOpen(o => !o);
    if (!open) void load(true);
  };

  const handleMarkRead = async (id: string) => {
    setItems(prev => prev.map(n => n.id === id ? { ...n, isRead: true, readAt: new Date().toISOString() } : n));
    setUnreadCount(c => Math.max(0, c - 1));
    try {
      await notificationsApi.markRead(id);
    } catch {
      void load(true);
    }
  };

  const handleMarkAllRead = async () => {
    setMarkingAllRead(true);
    setError(null);
    try {
      await notificationsApi.markAllRead();
      setItems(prev => prev.map(n => ({ ...n, isRead: true })));
      setUnreadCount(0);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'Could not mark notifications as read. Try again.');
    } finally {
      setMarkingAllRead(false);
    }
  };

  return (
    <div className="relative" ref={containerRef}>
      <button
        type="button"
        onClick={handleOpen}
        className="relative inline-flex h-11 w-11 items-center justify-center rounded-lg text-gray-500 hover:bg-gray-100 hover:text-gray-800"
        aria-label={unreadCount > 0 ? `Notifications, ${unreadCount} unread` : 'Notifications'}
        aria-expanded={open}
        aria-controls="notification-inbox"
      >
        <Bell size={20} />
        {unreadCount > 0 && (
          <span className="absolute top-0.5 right-0.5 min-w-[16px] h-4 px-1 flex items-center justify-center rounded-full bg-red-500 text-white text-[10px] font-semibold leading-none">
            {unreadCount > 9 ? '9+' : unreadCount}
          </span>
        )}
      </button>

      {open && (
        <section id="notification-inbox" aria-label="Notifications" className="absolute right-0 z-50 mt-2 max-h-[min(24rem,calc(100dvh-5rem))] w-[min(20rem,calc(100vw-1.5rem))] overflow-y-auto rounded-lg border border-gray-200 bg-white shadow-lg">
          <div className="flex items-center justify-between px-4 py-3 border-b border-gray-100">
            <span className="font-semibold text-sm text-gray-900">Notifications</span>
            {unreadCount > 0 && (
              <button
                type="button"
                onClick={handleMarkAllRead}
                disabled={markingAllRead}
                className="inline-flex min-h-11 items-center gap-1 rounded px-2 text-xs font-medium text-brand-600 hover:bg-brand-50 hover:text-brand-700 disabled:cursor-not-allowed disabled:opacity-50"
              >
                <CheckCheck size={13} /> {markingAllRead ? 'Marking…' : 'Mark all read'}
              </button>
            )}
          </div>

          {error && (
            <div role="alert" className="flex items-start justify-between gap-3 border-b border-red-200 bg-red-50 px-4 py-3 text-sm text-red-800">
              <p className="min-w-0 flex-1">{error}</p>
              <button type="button" onClick={() => void load(true)} className="min-h-11 shrink-0 rounded px-2 font-semibold underline underline-offset-2">
                Retry
              </button>
            </div>
          )}

          {loading && items.length === 0 ? (
            <div role="status" aria-label="Loading notifications" className="space-y-3 p-4">
              <span className="sr-only">Loading notifications</span>
              <div className="h-10 animate-pulse rounded-md bg-gray-100" />
              <div className="h-10 animate-pulse rounded-md bg-gray-100" />
            </div>
          ) : items.length === 0 && !error ? (
            <p role="status" className="px-4 py-8 text-center text-sm text-gray-500">No notifications yet.</p>
          ) : items.length > 0 ? (
            <ul className="divide-y divide-gray-100">
              {items.map(n => (
                <li key={n.id} className={`px-4 py-3 flex gap-3 ${n.isRead ? '' : 'bg-brand-50/40'}`}>
                  <div className="flex-1 min-w-0">
                    <p className="text-sm font-medium text-gray-900 truncate">{n.title}</p>
                    <p className="text-xs text-gray-500 mt-0.5 line-clamp-2">{n.body}</p>
                    <p className="text-[11px] text-gray-400 mt-1">{new Date(n.createdAt).toLocaleString()}</p>
                  </div>
                  {!n.isRead && (
                    <button
                      type="button"
                      onClick={() => handleMarkRead(n.id)}
                      title="Mark as read"
                      aria-label={`Mark ${n.title} as read`}
                      className="mt-0.5 inline-flex min-h-11 min-w-11 shrink-0 items-center justify-center self-start rounded-lg text-gray-500 hover:bg-brand-50 hover:text-brand-600"
                    >
                      <Check size={16} />
                    </button>
                  )}
                </li>
              ))}
            </ul>
          ) : null}

          <a href="/settings/notifications" className="flex min-h-11 items-center justify-center border-t border-gray-100 px-3 py-2 text-center text-xs font-medium text-brand-600 hover:bg-brand-50 hover:text-brand-700">
            Notification preferences
          </a>
        </section>
      )}
    </div>
  );
}
