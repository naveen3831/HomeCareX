import { useCallback, useEffect, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import {
  getExistingWebPushToken,
  getNotificationPermission,
  isFirebaseWebConfigured,
  isWebPushSupported,
  requestPermissionAndGetWebPushToken,
  subscribeForegroundPushMessages,
} from "@/lib/firebase";
import {
  PUSH_TOKEN_CHANGED_EVENT,
  getStoredWebPushToken,
  registerWebPushToken,
  unregisterWebPushToken,
} from "@/services/pushNotificationApi";

export const PUSH_NOTIFICATION_EVENT = "hcx:push-notification";

export interface ForegroundPushToast {
  id: string;
  title: string;
  body: string;
  link?: string;
  urgent: boolean;
}

export function usePushRegistration(isAuthenticated: boolean, userId?: string) {
  const queryClient = useQueryClient();
  const [toasts, setToasts] = useState<ForegroundPushToast[]>([]);

  const dismissToast = useCallback((id: string) => {
    setToasts((cur) => cur.filter((t) => t.id !== id));
  }, []);

  // Sync FCM token automatically whenever an authenticated user has already granted permission.
  useEffect(() => {
    if (!isAuthenticated || !userId) return;
    if (!isFirebaseWebConfigured() || !isWebPushSupported()) return;
    if (getNotificationPermission() !== "granted") return;

    let cancelled = false;
    void getExistingWebPushToken()
      .then(async (token) => {
        if (cancelled || !token) return;
        await registerWebPushToken(token);
      })
      .catch((err) => {
        console.warn("[push] Failed to sync web FCM token:", err);
      });

    return () => {
      cancelled = true;
    };
  }, [isAuthenticated, userId]);

  // Listen to foreground FCM messages and refresh notification queries + show toast.
  useEffect(() => {
    if (!isAuthenticated) return;
    if (!isFirebaseWebConfigured() || !isWebPushSupported()) return;

    let unsubscribe: () => void = () => {};
    let cancelled = false;

    void subscribeForegroundPushMessages((payload) => {
      const data = payload.data ?? {};
      const title = payload.notification?.title ?? data.title ?? "HomeCareX";
      const body = payload.notification?.body ?? data.body ?? "You have a new update.";
      const link = typeof data.link === "string" && data.link.startsWith("/") ? data.link : undefined;
      const urgent = data.priority === "high" || data.type === "sos.alert";
      const id = data.notificationId || `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;

      void queryClient.invalidateQueries({ queryKey: ["customer-notifications"] });
      void queryClient.invalidateQueries({ queryKey: ["partner", "notifications"] });
      window.dispatchEvent(new CustomEvent(PUSH_NOTIFICATION_EVENT, { detail: payload }));

      setToasts((cur) => [{ id, title, body, link, urgent }, ...cur].slice(0, 3));

      if (!urgent) {
        window.setTimeout(() => {
          setToasts((cur) => cur.filter((t) => t.id !== id));
        }, 6500);
      }
    }).then((unsub) => {
      if (cancelled) unsub();
      else unsubscribe = unsub;
    });

    return () => {
      cancelled = true;
      unsubscribe();
    };
  }, [isAuthenticated, queryClient]);

  return { toasts, dismissToast };
}

export function usePushPermissionState() {
  const configured = isFirebaseWebConfigured();
  const supported = isWebPushSupported();
  const [permission, setPermission] = useState<NotificationPermission | "unsupported">(() =>
    getNotificationPermission(),
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [registered, setRegistered] = useState(() => Boolean(getStoredWebPushToken()));

  useEffect(() => {
    const syncStoredState = () => {
      setPermission(getNotificationPermission());
      setRegistered(Boolean(getStoredWebPushToken()));
    };
    window.addEventListener(PUSH_TOKEN_CHANGED_EVENT, syncStoredState);
    return () => {
      window.removeEventListener(PUSH_TOKEN_CHANGED_EVENT, syncStoredState);
    };
  }, []);

  const enablePush = useCallback(async () => {
    setBusy(true);
    setError(null);
    try {
      const res = await requestPermissionAndGetWebPushToken();
      setPermission(res.permission);
      if (res.permission === "granted" && res.token) {
        await registerWebPushToken(res.token);
        setRegistered(true);
      } else if (res.permission === "granted" && !res.token) {
        setError("Could not obtain a Firebase push token. Verify your VAPID key and Firebase Web config.");
      }
    } catch {
      setError("Failed to enable push notifications. Please try again.");
    } finally {
      setBusy(false);
    }
  }, []);

  const disablePush = useCallback(async () => {
    setBusy(true);
    setError(null);
    try {
      await unregisterWebPushToken();
      setRegistered(false);
    } catch {
      setError("Could not unregister this device.");
    } finally {
      setBusy(false);
    }
  }, []);

  return {
    configured,
    supported,
    permission,
    registered,
    busy,
    error,
    enablePush,
    disablePush,
  };
}
