import React from "react";
import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter, Route, Routes } from "react-router-dom";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { HelmetProvider } from "react-helmet-async";
import axe from "axe-core";

import Footer from "../components/layout/Footer";
import PublicLayout from "../layouts/PublicLayout";
import DeleteAccountGuidePage from "../pages/public/DeleteAccount";
import { AuthContext } from "../context/AuthContext";
import { ROUTES } from "../constants/routes";
import type { AuthContextValue } from "../types/auth";

function renderWithRouter(
  ui: React.ReactNode,
  {
    initialPath = "/",
    isAuthenticated = false,
    role = "customer" as "customer" | "partner" | "admin",
  } = {},
) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });

  const authValue: AuthContextValue = {
    user: isAuthenticated
      ? {
          id: "cust_1",
          name: "Asha",
          email: "asha@example.com",
          role,
          permissions: [],
          home: "/customer",
        }
      : null,
    status: isAuthenticated ? "authenticated" : "unauthenticated",
    isAuthenticated,
    login: vi.fn(),
    register: vi.fn(),
    logout: vi.fn(),
    updateProfile: vi.fn(),
  };

  return render(
    <HelmetProvider>
      <QueryClientProvider client={queryClient}>
        <AuthContext.Provider value={authValue}>
          <MemoryRouter initialEntries={[initialPath]}>{ui}</MemoryRouter>
        </AuthContext.Provider>
      </QueryClientProvider>
    </HelmetProvider>,
  );
}

describe("Footer Delete Account guide link and page", () => {
  beforeEach(() => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response("{}", {
          status: 404,
          headers: { "Content-Type": "application/json" },
        }),
      ) as typeof fetch,
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it("renders a Delete Account link under Support in the footer and navigates to the steps page", async () => {
    const user = userEvent.setup();
    renderWithRouter(
      <Routes>
        <Route
          path="/"
          element={
            <>
              <div>Home Page</div>
              <Footer />
            </>
          }
        />
        <Route
          path={ROUTES.DELETE_ACCOUNT}
          element={
            <>
              <DeleteAccountGuidePage />
              <Footer />
            </>
          }
        />
      </Routes>,
    );

    const supportNav = screen.getByRole("navigation", { name: "Support" });
    const deleteLink = within(supportNav).getByRole("link", {
      name: "Delete Account",
    });
    expect(deleteLink).toHaveAttribute("href", ROUTES.DELETE_ACCOUNT);

    await user.click(deleteLink);

    expect(
      screen.getByRole("heading", { level: 1, name: "Delete Account" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: /2\. Steps to Delete via Mobile App/i }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: /3\. Steps to Delete via Website/i }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: /4\. Delete via Customer Support/i }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: /5\. Requirements Before Deleting/i }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { name: /6\. Data Deleted vs\. Data Retained/i }),
    ).toBeInTheDocument();
  });

  it("links signed-out users to login with delete-account returnUrl and signed-in customers directly to Profile delete settings", () => {
    const { unmount } = renderWithRouter(<DeleteAccountGuidePage />, {
      initialPath: ROUTES.DELETE_ACCOUNT,
      isAuthenticated: false,
    });

    const loginCta = screen.getByRole("link", {
      name: /Sign In to Delete Account/i,
    });
    expect(loginCta).toHaveAttribute(
      "href",
      `${ROUTES.LOGIN}?returnUrl=${encodeURIComponent("/customer/profile?action=delete-account")}`,
    );
    expect(screen.getByRole("link", { name: /Contact Support/i })).toHaveAttribute(
      "href",
      ROUTES.CONTACT,
    );
    unmount();

    renderWithRouter(<DeleteAccountGuidePage />, {
      initialPath: ROUTES.DELETE_ACCOUNT,
      isAuthenticated: true,
      role: "customer",
    });
    const profileCta = screen.getByRole("link", {
      name: /Open Profile Delete Settings/i,
    });
    expect(profileCta).toHaveAttribute(
      "href",
      "/customer/profile?action=delete-account",
    );
  });

  it("passes WCAG 2.1 AA axe accessibility checks inside PublicLayout", async () => {
    const { container } = renderWithRouter(
      <Routes>
        <Route element={<PublicLayout />}>
          <Route path={ROUTES.DELETE_ACCOUNT} element={<DeleteAccountGuidePage />} />
        </Route>
      </Routes>,
      { initialPath: ROUTES.DELETE_ACCOUNT },
    );

    const results = await axe.run(container, {
      runOnly: {
        type: "tag",
        values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"],
      },
      rules: {
        "color-contrast": { enabled: false },
      },
    });
    expect(results.violations).toEqual([]);
  });
});
