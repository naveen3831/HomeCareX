/* eslint-disable no-undef */
/* Firebase Cloud Messaging Service Worker for HomeCareX Web */
importScripts("https://www.gstatic.com/firebasejs/13.4.0/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/13.4.0/firebase-messaging-compat.js");

function parseConfigFromLocation() {
  try {
    const url = new URL(self.location.href);
    const encoded = url.searchParams.get("config");
    if (!encoded) return null;
    const parsed = JSON.parse(encoded);
    if (parsed && parsed.apiKey && parsed.projectId && parsed.messagingSenderId && parsed.appId) {
      return parsed;
    }
  } catch {
    // Ignore malformed config param
  }
  return null;
}

self.addEventListener("install", () => {
  self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(self.clients.claim());
});

// Register notificationclick BEFORE firebase.messaging() so Firebase's compat listener
// cannot swallow in-app deep linking when webpush.fcmOptions.link is set.
self.addEventListener("notificationclick", (event) => {
  event.notification.close();

  const rawData = event.notification.data || {};
  const nestedData = (rawData.FCM_MSG && rawData.FCM_MSG.data) || rawData;
  const targetPath =
    (typeof nestedData.link === "string" && nestedData.link.startsWith("/"))
      ? nestedData.link
      : "/";
  const targetUrl = new URL(targetPath, self.location.origin).href;

  if (rawData.FCM_MSG || (nestedData && typeof nestedData.link === "string")) {
    event.stopImmediatePropagation();
  }

  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((windowClients) => {
      for (const client of windowClients) {
        if ("focus" in client) {
          client.postMessage({
            type: "hcx:notification-click",
            link: targetPath,
            data: nestedData,
          });
          return client.focus();
        }
      }
      if (self.clients.openWindow) {
        return self.clients.openWindow(targetUrl);
      }
      return undefined;
    }),
  );
});

const config = parseConfigFromLocation();
if (config) {
  firebase.initializeApp(config);
  const messaging = firebase.messaging();

  // Only show a manual notification for data-only messages; messages containing
  // a `notification` payload are already displayed by FCM's webpush handler.
  messaging.onBackgroundMessage((payload) => {
    if (payload && payload.notification) {
      return;
    }
    const data = (payload && payload.data) || {};
    const title = data.title || "HomeCareX";
    const body = data.body || "You have a new update.";
    const isUrgent = data.priority === "high" || data.type === "sos.alert";

    self.registration.showNotification(title, {
      body,
      icon: "/favicon-192.png",
      badge: "/favicon-48.png",
      tag: data.notificationId || data.type || "homecarex",
      requireInteraction: isUrgent,
      data,
    });
  });
}
