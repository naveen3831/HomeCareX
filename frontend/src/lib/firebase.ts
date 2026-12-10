import { getApps, initializeApp, type FirebaseApp } from "firebase/app";
import {
  getMessaging,
  getToken,
  isSupported,
  onMessage,
  type MessagePayload,
  type Messaging,
} from "firebase/messaging";

export interface FirebaseWebConfig {
  apiKey: string;
  authDomain: string;
  projectId: string;
  storageBucket?: string;
  messagingSenderId: string;
  appId: string;
  measurementId?: string;
}

const clean = (value: unknown): string =>
  typeof value === "string" ? value.trim() : "";

export function getFirebaseWebConfig(): FirebaseWebConfig | null {
  const apiKey = clean(import.meta.env.VITE_FIREBASE_API_KEY);
  const authDomain = clean(import.meta.env.VITE_FIREBASE_AUTH_DOMAIN);
  const projectId = clean(import.meta.env.VITE_FIREBASE_PROJECT_ID);
  const storageBucket = clean(import.meta.env.VITE_FIREBASE_STORAGE_BUCKET);
  const messagingSenderId = clean(import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID);
  const appId = clean(import.meta.env.VITE_FIREBASE_APP_ID);
  const measurementId = clean(import.meta.env.VITE_FIREBASE_MEASUREMENT_ID);

  if (!apiKey || !projectId || !messagingSenderId || !appId) {
    return null;
  }

  return {
    apiKey,
    authDomain: authDomain || `${projectId}.firebaseapp.com`,
    projectId,
    ...(storageBucket ? { storageBucket } : {}),
    messagingSenderId,
    appId,
    ...(measurementId ? { measurementId } : {}),
  };
}

export function getFirebaseVapidKey(): string | undefined {
  const key = clean(import.meta.env.VITE_FIREBASE_VAPID_KEY);
  return key || undefined;
}

export function isFirebaseWebConfigured(): boolean {
  return getFirebaseWebConfig() !== null && Boolean(getFirebaseVapidKey());
}

export function isWebPushSupported(): boolean {
  return (
    typeof window !== "undefined" &&
    typeof Notification !== "undefined" &&
    "serviceWorker" in navigator &&
    "PushManager" in window
  );
}

export function getNotificationPermission(): NotificationPermission | "unsupported" {
  if (!isWebPushSupported()) return "unsupported";
  return Notification.permission;
}

let cachedApp: FirebaseApp | null = null;

export function getFirebaseWebApp(): FirebaseApp | null {
  if (cachedApp) return cachedApp;
  const config = getFirebaseWebConfig();
  if (!config) return null;

  const existing = getApps()[0];
  cachedApp = existing ?? initializeApp(config);
  return cachedApp;
}

export async function getFirebaseWebMessaging(): Promise<Messaging | null> {
  if (!isWebPushSupported() || !isFirebaseWebConfigured()) {
    return null;
  }
  const supported = await isSupported().catch(() => false);
  if (!supported) return null;

  const app = getFirebaseWebApp();
  if (!app) return null;
  return getMessaging(app);
}

let swRegistrationPromise: Promise<ServiceWorkerRegistration | null> | null = null;

export async function registerFirebaseServiceWorker(): Promise<ServiceWorkerRegistration | null> {
  if (!isWebPushSupported()) return null;
  const config = getFirebaseWebConfig();
  if (!config) return null;

  if (!swRegistrationPromise) {
    const swUrl = `/firebase-messaging-sw.js?config=${encodeURIComponent(JSON.stringify(config))}`;
    swRegistrationPromise = navigator.serviceWorker
      .register(swUrl, { scope: "/" })
      .then(async (reg) => {
        await navigator.serviceWorker.ready.catch(() => undefined);
        return reg;
      })
      .catch((err) => {
        console.warn("[firebase] Service worker registration failed:", err);
        swRegistrationPromise = null;
        return null;
      });
  }

  return swRegistrationPromise;
}

export async function getExistingWebPushToken(): Promise<string | null> {
  if (!isWebPushSupported() || Notification.permission !== "granted") {
    return null;
  }
  const messaging = await getFirebaseWebMessaging();
  if (!messaging) return null;

  const registration = await registerFirebaseServiceWorker();
  if (!registration) return null;

  const vapidKey = getFirebaseVapidKey();
  try {
    const token = await getToken(messaging, {
      ...(vapidKey ? { vapidKey } : {}),
      serviceWorkerRegistration: registration,
    });
    return token || null;
  } catch (err) {
    console.warn("[firebase] getToken failed:", err);
    return null;
  }
}

export async function requestPermissionAndGetWebPushToken(): Promise<{
  permission: NotificationPermission | "unsupported";
  token: string | null;
}> {
  if (!isWebPushSupported()) {
    return { permission: "unsupported", token: null };
  }

  let permission: NotificationPermission = Notification.permission;
  if (permission === "default") {
    permission = await Notification.requestPermission();
  }

  if (permission !== "granted") {
    return { permission, token: null };
  }

  const token = await getExistingWebPushToken();
  return { permission, token };
}

export async function subscribeForegroundPushMessages(
  listener: (payload: MessagePayload) => void,
): Promise<() => void> {
  const messaging = await getFirebaseWebMessaging();
  if (!messaging) return () => undefined;
  return onMessage(messaging, listener);
}
