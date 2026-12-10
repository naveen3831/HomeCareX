import { useCallback, useEffect, useRef, useState } from 'react';
import { getSocket } from '@/services/bookingSocket';
import { PUSH_NOTIFICATION_EVENT } from '@/hooks/usePushNotifications';
import {
  fetchRecent,
  markAllRead,
  markRead,
  NOTIFICATION_SOCKET_EVENT,
  type AdminNotification,
} from '@/services/adminNotificationApi';

/** Recent admin notifications + unread count, kept live by the `notification:new` socket event. */
export function useAdminNotifications(limit = 10) {
  const [items, setItems] = useState<AdminNotification[]>([]);
  const [unread, setUnread] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  // Latest list for the socket / click handlers, so they can tell "already have it" and "already read".
  const itemsRef = useRef<AdminNotification[]>([]);
  itemsRef.current = items;

  const refresh = useCallback(async () => {
    try {
      const r = await fetchRecent(limit);
      setItems(r.items);
      setUnread(r.unread);
      setError(false);
    } catch {
      setError(true); // keep what we have; the poll, focus or reconnect refreshes
    } finally {
      setLoading(false);
    }
  }, [limit]);

  useEffect(() => {
    void refresh();
    const socket = getSocket();
    // A pushed row is added at once; a refetch (also on reconnect) keeps the count exact.
    const onNew = (n: AdminNotification) => {
      // A redelivered row (reconnect) must not be counted twice.
      if (!itemsRef.current.some((x) => x.id === n.id)) {
        setItems((cur) => (cur.some((x) => x.id === n.id) ? cur : [n, ...cur].slice(0, limit)));
        if (!n.readAt) setUnread((u) => u + 1);
      }
      void refresh();
    };
    socket.on(NOTIFICATION_SOCKET_EVENT, onNew);
    socket.on('connect', refresh);
    // A server-side handshake rejection (token not ready yet) is not retried by socket.io: retry it ourselves.
    const onConnectError = () => { window.setTimeout(() => { if (!socket.connected) socket.connect(); }, 5_000); };
    socket.on('connect_error', onConnectError);
    // Safety net when the socket is down: poll, and refresh when the tab regains focus.
    const poll = window.setInterval(() => void refresh(), 60_000);
    const onVisible = () => { if (document.visibilityState === 'visible') void refresh(); };
    const onPush = () => void refresh();
    document.addEventListener('visibilitychange', onVisible);
    window.addEventListener(PUSH_NOTIFICATION_EVENT, onPush);
    return () => {
      socket.off(NOTIFICATION_SOCKET_EVENT, onNew);
      socket.off('connect', refresh);
      socket.off('connect_error', onConnectError);
      window.clearInterval(poll);
      document.removeEventListener('visibilitychange', onVisible);
      window.removeEventListener(PUSH_NOTIFICATION_EVENT, onPush);
    };
  }, [refresh, limit]);

  const read = useCallback(async (id: string) => {
    // Opening one that is already read changes nothing (no second decrement, no request).
    const target = itemsRef.current.find((n) => n.id === id);
    if (target?.readAt) return;
    setItems((cur) => cur.map((n) => (n.id === id && !n.readAt ? { ...n, readAt: new Date().toISOString() } : n)));
    setUnread((u) => Math.max(0, u - 1));
    try { await markRead(id); } catch { void refresh(); }
  }, [refresh]);

  const readAll = useCallback(async () => {
    setItems((cur) => cur.map((n) => ({ ...n, readAt: n.readAt ?? new Date().toISOString() })));
    setUnread(0);
    try { await markAllRead(); } catch { void refresh(); }
  }, [refresh]);

  return { items, unread, loading, error, refresh, read, readAll };
}
