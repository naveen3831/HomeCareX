/* eslint-disable no-undef */
/* Firebase Cloud Messaging Service Worker for HomeCareX Flutter Web */
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js");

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
    // Ignore malformed query string
  }
  return null;
}

const config = parseConfigFromLocation();
if (config) {
  firebase.initializeApp(config);
  const messaging = firebase.messaging();
  messaging.onBackgroundMessage((payload) => {
    if (payload && payload.notification) return;
    const data = (payload && payload.data) || {};
    self.registration.showNotification(data.title || "HomeCareX", {
      body: data.body || "You have a new update.",
      icon: "/icons/Icon-192.png",
      data,
    });
  });
}
