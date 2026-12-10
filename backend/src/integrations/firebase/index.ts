import fs from 'fs';
import path from 'path';
import {
  cert,
  getApps,
  initializeApp,
  type App,
  type ServiceAccount,
} from 'firebase-admin/app';
import {
  getMessaging,
  type Messaging,
  type SendResponse,
} from 'firebase-admin/messaging';

export interface FirebasePushPayload {
  title: string;
  body: string;
  data?: Record<string, string>;
  link?: string;
  channelId?: string;
  priority?: 'high' | 'normal';
  tag?: string;
}

export interface PushDispatchResult {
  configured: boolean;
  sent: number;
  failed: number;
  invalidTokens: string[];
}

interface ServiceAccountShape {
  project_id?: string;
  projectId?: string;
  client_email?: string;
  clientEmail?: string;
  private_key?: string;
  privateKey?: string;
}

const INVALID_TOKEN_CODES = new Set<string>([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/mismatched-credential',
]);

let cachedApp: App | null = null;
let initAttempted = false;
let warnedUnconfigured = false;

function parseServiceAccountJson(raw: string): ServiceAccount | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;

  const tryDecode = (candidate: string): ServiceAccountShape | null => {
    try {
      const parsed = JSON.parse(candidate) as unknown;
      return parsed && typeof parsed === 'object' ? (parsed as ServiceAccountShape) : null;
    } catch {
      return null;
    }
  };

  let parsed = tryDecode(trimmed);
  if (!parsed && !trimmed.startsWith('{')) {
    try {
      const decoded = Buffer.from(trimmed, 'base64').toString('utf8');
      parsed = tryDecode(decoded);
    } catch {
      parsed = null;
    }
  }
  if (!parsed) return null;

  const projectId = parsed.project_id ?? parsed.projectId;
  const clientEmail = parsed.client_email ?? parsed.clientEmail;
  const privateKey = (parsed.private_key ?? parsed.privateKey)?.replace(/\\n/g, '\n');

  if (!projectId || !clientEmail || !privateKey) {
    return null;
  }

  return {
    projectId,
    clientEmail,
    privateKey,
  };
}

function resolveServiceAccountPath(filePath: string): string | null {
  const candidates = path.isAbsolute(filePath)
    ? [filePath]
    : [
        path.resolve(process.cwd(), filePath),
        path.resolve(__dirname, '../../../', filePath),
      ];

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }
  return null;
}

function loadServiceAccountFromEnv(): ServiceAccount | null {
  const rawJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (rawJson && rawJson.trim()) {
    const parsed = parseServiceAccountJson(rawJson);
    if (parsed) return parsed;
    console.warn('[firebase] FIREBASE_SERVICE_ACCOUNT_JSON is set but could not be parsed.');
  }

  const filePath =
    process.env.FIREBASE_SERVICE_ACCOUNT_PATH?.trim() ||
    process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim();

  if (filePath) {
    const resolved = resolveServiceAccountPath(filePath);
    if (resolved) {
      try {
        const content = fs.readFileSync(resolved, 'utf8');
        const parsed = parseServiceAccountJson(content);
        if (parsed) return parsed;
        console.warn(`[firebase] Service account JSON at ${resolved} is invalid.`);
      } catch (err) {
        console.warn(`[firebase] Failed reading service account file ${resolved}:`, err);
      }
    } else if (process.env.FIREBASE_SERVICE_ACCOUNT_PATH?.trim() && !warnedUnconfigured && process.env.NODE_ENV !== 'test') {
      console.warn(`[firebase] Service account file not found at ${path.resolve(process.cwd(), filePath)}`);
    }
  }

  const projectId = process.env.FIREBASE_PROJECT_ID?.trim();
  const clientEmail = process.env.FIREBASE_CLIENT_EMAIL?.trim();
  const privateKey = process.env.FIREBASE_PRIVATE_KEY?.replace(/\\n/g, '\n').trim();

  if (projectId && clientEmail && privateKey) {
    return { projectId, clientEmail, privateKey };
  }

  return null;
}

export function initFirebase(): App | null {
  if (cachedApp) return cachedApp;

  const existing = getApps().find((a) => a.name === '[DEFAULT]');
  if (existing) {
    cachedApp = existing;
    return cachedApp;
  }

  if (initAttempted) return null;

  const serviceAccount = loadServiceAccountFromEnv();
  if (!serviceAccount) {
    if (!warnedUnconfigured && process.env.NODE_ENV !== 'test') {
      warnedUnconfigured = true;
      console.info(
        '[firebase] Push notifications inactive: configure FIREBASE_SERVICE_ACCOUNT_PATH, FIREBASE_SERVICE_ACCOUNT_JSON, or FIREBASE_PROJECT_ID/FIREBASE_CLIENT_EMAIL/FIREBASE_PRIVATE_KEY to enable FCM.',
      );
    }
    return null;
  }

  initAttempted = true;
  try {
    cachedApp = initializeApp({
      credential: cert(serviceAccount),
    });
    console.info('[firebase] Firebase Admin SDK initialized for push notifications.');
    return cachedApp;
  } catch (err) {
    console.error('[firebase] Failed to initialize Firebase Admin SDK:', err);
    return null;
  }
}

export function isFirebaseConfigured(): boolean {
  return Boolean(initFirebase());
}

export function getFirebaseMessaging(): Messaging | null {
  const app = initFirebase();
  return app ? getMessaging(app) : null;
}

export function resetFirebaseForTests(): void {
  cachedApp = null;
  initAttempted = false;
  warnedUnconfigured = false;
}

/**
 * Resolves `webpush.fcmOptions.link` only when an absolute `https://` URL is available.
 * FCM HTTP v1 rejects relative paths or `http://` URLs in `fcm_options.link` with INVALID_ARGUMENT;
 * local `http://` dev origins rely on `data.link` handled by `firebase-messaging-sw.js`.
 */
export function resolveWebPushLink(link?: string): string | undefined {
  const cleanLink = link?.trim();
  if (!cleanLink) return undefined;
  if (cleanLink.startsWith('https://')) {
    return cleanLink;
  }
  const frontendOrigin = process.env.FRONTEND_URL?.trim().replace(/\/+$/, '');
  if (frontendOrigin && frontendOrigin.startsWith('https://')) {
    return cleanLink.startsWith('/') ? `${frontendOrigin}${cleanLink}` : `${frontendOrigin}/${cleanLink}`;
  }
  return undefined;
}

/**
 * Sends a Firebase Cloud Messaging multicast notification to up to N device/web tokens.
 * Never throws; returns invalid tokens so callers can remove stale registrations.
 */
export async function sendPushToTokens(
  tokens: string[],
  payload: FirebasePushPayload,
): Promise<PushDispatchResult> {
  const uniqueTokens = [...new Set(tokens.map((t) => t.trim()).filter(Boolean))];
  if (uniqueTokens.length === 0) {
    return { configured: isFirebaseConfigured(), sent: 0, failed: 0, invalidTokens: [] };
  }

  const messaging = getFirebaseMessaging();
  if (!messaging) {
    return { configured: false, sent: 0, failed: 0, invalidTokens: [] };
  }

  const isHigh = payload.priority === 'high';
  const channelId = payload.channelId ?? (isHigh ? 'homecarex_urgent_alerts' : 'homecarex_notifications');
  const dataEntries: Record<string, string> = {};
  for (const [key, value] of Object.entries(payload.data ?? {})) {
    if (value !== undefined && value !== null) {
      dataEntries[key] = String(value);
    }
  }
  if (payload.link && !dataEntries.link) {
    dataEntries.link = payload.link;
  }
  dataEntries.title = payload.title;
  dataEntries.body = payload.body;

  const webPushLink = resolveWebPushLink(payload.link);

  let sent = 0;
  let failed = 0;
  const invalidTokens: string[] = [];

  // FCM sendEachForMulticast supports at most 500 tokens per call.
  for (let i = 0; i < uniqueTokens.length; i += 500) {
    const batch = uniqueTokens.slice(i, i + 500);
    try {
      const response = await messaging.sendEachForMulticast({
        tokens: batch,
        notification: {
          title: payload.title,
          body: payload.body,
        },
        data: dataEntries,
        android: {
          priority: 'high',
          notification: {
            channelId,
            sound: 'default',
            clickAction: 'FLUTTER_NOTIFICATION_CLICK',
            ...(payload.tag ? { tag: payload.tag } : {}),
          },
        },
        apns: {
          headers: {
            'apns-priority': '10',
          },
          payload: {
            aps: {
              sound: 'default',
              badge: 1,
              contentAvailable: true,
            },
          },
        },
        webpush: {
          headers: {
            Urgency: isHigh ? 'high' : 'normal',
          },
          notification: {
            title: payload.title,
            body: payload.body,
            icon: '/favicon-192.png',
            badge: '/favicon-48.png',
            requireInteraction: isHigh,
            ...(payload.tag ? { tag: payload.tag } : {}),
            data: dataEntries,
          },
          ...(webPushLink ? { fcmOptions: { link: webPushLink } } : {}),
        },
      });

      sent += response.successCount;
      failed += response.failureCount;

      response.responses.forEach((resp: SendResponse, idx: number) => {
        if (!resp.success && resp.error?.code && INVALID_TOKEN_CODES.has(resp.error.code)) {
          invalidTokens.push(batch[idx]);
        }
      });
    } catch (err) {
      failed += batch.length;
      console.error('[firebase] sendEachForMulticast failed:', err);
    }
  }

  return {
    configured: true,
    sent,
    failed,
    invalidTokens,
  };
}

export const firebaseClient = {
  init: initFirebase,
  isConfigured: isFirebaseConfigured,
  getMessaging: getFirebaseMessaging,
  sendPushToTokens,
};

export default firebaseClient;
