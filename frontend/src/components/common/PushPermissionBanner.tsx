import { Bell, BellOff, BellRing, CheckCircle2 } from "lucide-react";
import { usePushPermissionState } from "@/hooks/usePushNotifications";

interface PushPermissionBannerProps {
  /** Hide when Firebase Web env vars are not configured yet (keeps compact pages clean). */
  hideWhenUnconfigured?: boolean;
  className?: string;
}

/**
 * Lets customers, partners, and admins enable Firebase Web Push alerts on the current browser.
 */
export default function PushPermissionBanner({
  hideWhenUnconfigured = false,
  className = "",
}: PushPermissionBannerProps) {
  const {
    configured,
    supported,
    permission,
    registered,
    busy,
    error,
    enablePush,
    disablePush,
  } = usePushPermissionState();

  if (!configured && hideWhenUnconfigured) {
    return null;
  }

  if (!supported && hideWhenUnconfigured) {
    return null;
  }

  if (!configured) {
    return (
      <div
        className={`flex items-start gap-3 rounded-2xl border border-slate-200 bg-slate-50 p-4 text-xs text-slate-600 ${className}`}
      >
        <Bell className="mt-0.5 h-4 w-4 shrink-0 text-slate-400" aria-hidden="true" />
        <div>
          <p className="font-semibold text-slate-800">Browser push alerts not configured yet</p>
          <p className="mt-0.5">
            Add your Firebase Web App keys and VAPID key in <code>frontend/.env</code> to enable background push notifications.
          </p>
        </div>
      </div>
    );
  }

  if (!supported) {
    return (
      <div
        className={`flex items-start gap-3 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-xs text-amber-900 ${className}`}
      >
        <BellOff className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
        <p>This browser does not support Web Push notifications (HTTPS or localhost is required).</p>
      </div>
    );
  }

  if (permission === "denied") {
    return (
      <div
        className={`flex items-start gap-3 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-xs text-amber-900 ${className}`}
      >
        <BellOff className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
        <div>
          <p className="font-semibold">Browser notifications are blocked</p>
          <p className="mt-0.5">
            Allow notifications for this site in your browser&apos;s address bar settings to receive real-time alerts.
          </p>
        </div>
      </div>
    );
  }

  if (permission === "granted" && registered) {
    return (
      <div
        className={`flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-emerald-200 bg-emerald-50/70 p-4 ${className}`}
      >
        <div className="flex items-center gap-3">
          <CheckCircle2 className="h-5 w-5 shrink-0 text-emerald-600" aria-hidden="true" />
          <div>
            <p className="text-sm font-semibold text-emerald-950">Push notifications active on this browser</p>
            <p className="text-xs text-emerald-800">You will receive alerts even when this tab is in the background.</p>
          </div>
        </div>
        <button
          type="button"
          onClick={() => void disablePush()}
          disabled={busy}
          className="rounded-xl border border-emerald-300 bg-white px-3 py-1.5 text-xs font-semibold text-emerald-900 transition hover:bg-emerald-50 disabled:opacity-50"
        >
          {busy ? "Updating..." : "Pause on this browser"}
        </button>
      </div>
    );
  }

  return (
    <div
      className={`flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-indigo-200 bg-indigo-50/60 p-4 ${className}`}
    >
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-white text-indigo-700 shadow-sm">
          <BellRing className="h-5 w-5" aria-hidden="true" />
        </span>
        <div>
          <p className="text-sm font-semibold text-slate-900">Turn on push alerts on this browser</p>
          <p className="text-xs text-slate-600">
            Get instant alerts for bookings, payments, support replies, and urgent updates.
          </p>
          {error && <p className="mt-1 text-xs font-medium text-red-600">{error}</p>}
        </div>
      </div>
      <button
        type="button"
        onClick={() => void enablePush()}
        disabled={busy}
        className="rounded-xl bg-[#4338ca] px-4 py-2 text-xs font-semibold text-white shadow-sm transition hover:bg-[#3730a3] disabled:opacity-50"
      >
        {busy ? "Enabling..." : "Enable push alerts"}
      </button>
    </div>
  );
}
