import { useEffect } from "react";
import { useNavigate } from "react-router-dom";
import { AlertTriangle, Bell, X } from "lucide-react";
import { useAuth } from "@/hooks/useAuth";
import { usePushRegistration } from "@/hooks/usePushNotifications";

/**
 * Global Firebase Cloud Messaging listener mounted once inside the authenticated router tree.
 * Registers the browser's FCM token after login, displays foreground push alerts, and
 * navigates when a notification is clicked.
 */
export default function PushNotificationManager() {
  const { isAuthenticated, user } = useAuth();
  const navigate = useNavigate();
  const { toasts, dismissToast } = usePushRegistration(isAuthenticated, user?.id);

  // Navigate when the background Firebase Service Worker forwards a notification click.
  useEffect(() => {
    if (typeof navigator === "undefined" || !("serviceWorker" in navigator)) return;

    const onMessage = (event: MessageEvent) => {
      const data = event.data as { type?: string; link?: string } | null;
      if (data?.type === "hcx:notification-click" && typeof data.link === "string" && data.link.startsWith("/")) {
        navigate(data.link);
      }
    };

    navigator.serviceWorker.addEventListener("message", onMessage);
    return () => {
      navigator.serviceWorker.removeEventListener("message", onMessage);
    };
  }, [navigate]);

  if (toasts.length === 0) return null;

  return (
    <div
      aria-live="polite"
      className="pointer-events-none fixed right-3 top-3 z-[90] flex w-[calc(100%-1.5rem)] max-w-sm flex-col gap-2 sm:right-5 sm:top-5"
    >
      {toasts.map((toast) => (
        <div
          key={toast.id}
          role={toast.urgent ? "alert" : "status"}
          className={`pointer-events-auto flex items-start gap-3 rounded-2xl border p-3.5 shadow-lg backdrop-blur transition-all ${
            toast.urgent
              ? "border-red-300 bg-red-600 text-white"
              : "border-slate-200 bg-white/95 text-slate-900"
          }`}
        >
          <span
            className={`mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-xl ${
              toast.urgent ? "bg-white/20 text-white" : "bg-indigo-50 text-indigo-700"
            }`}
          >
            {toast.urgent ? (
              <AlertTriangle className="h-5 w-5" aria-hidden="true" />
            ) : (
              <Bell className="h-5 w-5" aria-hidden="true" />
            )}
          </span>

          <div className="min-w-0 flex-1">
            <p className="text-sm font-bold leading-snug">{toast.title}</p>
            <p
              className={`mt-0.5 text-xs leading-relaxed ${
                toast.urgent ? "text-red-50" : "text-slate-600"
              }`}
            >
              {toast.body}
            </p>
            {toast.link && (
              <button
                type="button"
                onClick={() => {
                  dismissToast(toast.id);
                  navigate(toast.link as string);
                }}
                className={`mt-2 text-xs font-semibold underline ${
                  toast.urgent ? "text-white" : "text-indigo-700"
                }`}
              >
                Open details
              </button>
            )}
          </div>

          <button
            type="button"
            onClick={() => dismissToast(toast.id)}
            aria-label="Dismiss notification"
            className={`rounded-full p-1 transition ${
              toast.urgent
                ? "text-white/80 hover:bg-white/20 hover:text-white"
                : "text-slate-400 hover:bg-slate-100 hover:text-slate-600"
            }`}
          >
            <X className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>
      ))}
    </div>
  );
}
