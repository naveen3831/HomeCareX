import http, { type ApiResponse } from "@/lib/http";

const STORED_FCM_TOKEN_KEY = "hcx_web_fcm_token";
export const PUSH_TOKEN_CHANGED_EVENT = "hcx:push-token-changed";

export function getStoredWebPushToken(): string | null {
  try {
    return window.localStorage.getItem(STORED_FCM_TOKEN_KEY);
  } catch {
    return null;
  }
}

function setStoredWebPushToken(token: string | null): void {
  try {
    if (token) window.localStorage.setItem(STORED_FCM_TOKEN_KEY, token);
    else window.localStorage.removeItem(STORED_FCM_TOKEN_KEY);
    window.dispatchEvent(new Event(PUSH_TOKEN_CHANGED_EVENT));
  } catch {
    /* ignore storage errors */
  }
}

export async function registerWebPushToken(token: string): Promise<void> {
  const deviceName =
    typeof navigator !== "undefined" ? navigator.userAgent.slice(0, 120) : "Web Browser";
  await http.post<ApiResponse<{ id: string }>>("/notifications/push-token", {
    token,
    platform: "web",
    deviceName,
  });
  setStoredWebPushToken(token);
}

export async function unregisterWebPushToken(tokenOverride?: string | null): Promise<void> {
  const token = tokenOverride ?? getStoredWebPushToken();
  if (!token) return;
  try {
    await http.delete("/notifications/push-token", { data: { token } });
  } finally {
    setStoredWebPushToken(null);
  }
}

export async function fetchServerPushStatus(): Promise<boolean> {
  try {
    const { data } = await http.get<ApiResponse<{ enabled: boolean }>>(
      "/notifications/push-status",
    );
    return Boolean(data?.data?.enabled);
  } catch {
    return false;
  }
}
