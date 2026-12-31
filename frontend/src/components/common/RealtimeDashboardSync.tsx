import React, { useEffect } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import { useSocket } from '@/hooks/useSocket';

const REALTIME_EVENTS = [
  'notification',
  'withdrawal:updated',
  'booking:updated',
  'booking:created',
  'booking:status',
  'payment:updated',
  'ticket:updated',
  'partner:updated',
] as const;

/**
 * Listens for global Socket.IO events while authenticated and automatically
 * invalidates active React Query caches so Admin, Partner, and Customer
 * dashboards stay up to date without manual page refreshes.
 */
export const RealtimeDashboardSync: React.FC = () => {
  const { isAuthenticated } = useAuth();
  const { socket } = useSocket();
  const queryClient = useQueryClient();

  useEffect(() => {
    if (!isAuthenticated || !socket) return;

    let timer: number | undefined;
    const triggerRefresh = () => {
      if (timer) return;
      timer = window.setTimeout(() => {
        timer = undefined;
        void queryClient.invalidateQueries();
        window.dispatchEvent(new CustomEvent('hcx:realtime-update'));
      }, 250);
    };

    for (const eventName of REALTIME_EVENTS) {
      socket.on(eventName, triggerRefresh);
    }

    return () => {
      if (timer) window.clearTimeout(timer);
      for (const eventName of REALTIME_EVENTS) {
        socket.off(eventName, triggerRefresh);
      }
    };
  }, [isAuthenticated, socket, queryClient]);

  return null;
};

export default RealtimeDashboardSync;
