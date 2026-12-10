import "@testing-library/jest-dom/vitest";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { MemoryRouter, useLocation } from "react-router-dom";

const firebaseMocks = vi.hoisted(() => ({
  isConfigured: true,
  supported: true,
  permission: "default" as NotificationPermission | "unsupported",
  existingToken: null as string | null,
  requestedToken: "web-fcm-token-1234567890" as string | null,
  messageHandler: null as ((payload: unknown) => void) | null,
  registerWebPushToken: vi.fn(),
  unregisterWebPushToken: vi.fn(),
  getStoredWebPushToken: vi.fn(),
}));

vi.mock("@/lib/firebase", () => ({
  isFirebaseWebConfigured: () => firebaseMocks.isConfigured,
  isWebPushSupported: () => firebaseMocks.supported,
  getNotificationPermission: () => firebaseMocks.permission,
  getExistingWebPushToken: vi.fn(async () => firebaseMocks.existingToken),
  requestPermissionAndGetWebPushToken: vi.fn(async () => ({
    permission: "granted" as NotificationPermission,
    token: firebaseMocks.requestedToken,
  })),
  subscribeForegroundPushMessages: vi.fn(async (cb: (p: unknown) => void) => {
    firebaseMocks.messageHandler = cb;
    return () => {
      firebaseMocks.messageHandler = null;
    };
  }),
}));

vi.mock("@/services/pushNotificationApi", () => ({
  PUSH_TOKEN_CHANGED_EVENT: "hcx:push-token-changed",
  registerWebPushToken: (...a: unknown[]) => firebaseMocks.registerWebPushToken(...a),
  unregisterWebPushToken: (...a: unknown[]) => firebaseMocks.unregisterWebPushToken(...a),
  getStoredWebPushToken: () => firebaseMocks.getStoredWebPushToken(),
}));

const authState = vi.hoisted(() => ({
  isAuthenticated: true,
  user: { id: "u-1", role: "customer", name: "Test User", email: "test@example.com" },
}));

vi.mock("@/hooks/useAuth", () => ({
  useAuth: () => authState,
}));

import PushNotificationManager from "@/components/common/PushNotificationManager";
import PushPermissionBanner from "@/components/common/PushPermissionBanner";

const LocationProbe = () => {
  const loc = useLocation();
  return <span data-testid="loc">{loc.pathname}</span>;
};

beforeEach(() => {
  vi.clearAllMocks();
  firebaseMocks.isConfigured = true;
  firebaseMocks.supported = true;
  firebaseMocks.permission = "default";
  firebaseMocks.existingToken = null;
  firebaseMocks.requestedToken = "web-fcm-token-1234567890";
  firebaseMocks.messageHandler = null;
  firebaseMocks.getStoredWebPushToken.mockReturnValue(null);
  firebaseMocks.registerWebPushToken.mockResolvedValue(undefined);
  firebaseMocks.unregisterWebPushToken.mockResolvedValue(undefined);
  authState.isAuthenticated = true;
});

describe("Web Firebase Push Notifications", () => {
  it("registers existing FCM token on login and displays foreground push alerts with deep linking", async () => {
    firebaseMocks.permission = "granted";
    firebaseMocks.existingToken = "granted-fcm-token-abcdef";

    const qc = new QueryClient();
    const invalidateSpy = vi.spyOn(qc, "invalidateQueries");
    const pushEventSpy = vi.fn();
    window.addEventListener("hcx:push-notification", pushEventSpy);

    render(
      <QueryClientProvider client={qc}>
        <MemoryRouter initialEntries={["/customer"]}>
          <PushNotificationManager />
          <LocationProbe />
        </MemoryRouter>
      </QueryClientProvider>,
    );

    await waitFor(() =>
      expect(firebaseMocks.registerWebPushToken).toHaveBeenCalledWith("granted-fcm-token-abcdef"),
    );

    await waitFor(() => expect(firebaseMocks.messageHandler).not.toBeNull());

    act(() => {
      firebaseMocks.messageHandler?.({
        notification: {
          title: "EMERGENCY SOS ALERT",
          body: "Partner Ravi pressed SOS",
        },
        data: {
          type: "sos.alert",
          priority: "high",
          link: "/admin/bookings?booking=b1",
          notificationId: "n-sos-1",
        },
      });
    });

    expect(screen.getByRole("alert")).toHaveTextContent("EMERGENCY SOS ALERT");
    expect(screen.getByText("Partner Ravi pressed SOS")).toBeInTheDocument();
    expect(invalidateSpy).toHaveBeenCalled();
    expect(pushEventSpy).toHaveBeenCalledTimes(1);

    await userEvent.click(screen.getByRole("button", { name: "Open details" }));
    expect(screen.getByTestId("loc")).toHaveTextContent("/admin/bookings");

    window.removeEventListener("hcx:push-notification", pushEventSpy);
  });

  it("PushPermissionBanner requests permission and registers token when clicked", async () => {
    render(<PushPermissionBanner />);

    const btn = screen.getByRole("button", { name: "Enable push alerts" });
    await userEvent.click(btn);

    await waitFor(() =>
      expect(firebaseMocks.registerWebPushToken).toHaveBeenCalledWith("web-fcm-token-1234567890"),
    );
    expect(screen.getByText("Push notifications active on this browser")).toBeInTheDocument();
  });

  it("PushPermissionBanner shows unconfigured guidance when env vars are missing", () => {
    firebaseMocks.isConfigured = false;
    render(<PushPermissionBanner />);
    expect(screen.getByText("Browser push alerts not configured yet")).toBeInTheDocument();
  });
});
