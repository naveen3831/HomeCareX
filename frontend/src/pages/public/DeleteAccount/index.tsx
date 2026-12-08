import React from "react";
import { Link } from "react-router-dom";
import { ArrowRight, Headphones, ShieldAlert } from "lucide-react";
import LegalLayout from "../../../components/public/LegalLayout";
import Seo from "../../../components/common/Seo";
import { deleteAccountContent } from "../../../content/deleteAccount";
import { ROUTES } from "../../../constants/routes";
import { useAuth } from "../../../hooks/useAuth";
import { customerPath } from "../../../routes/customerPath";

const DeleteAccountGuidePage: React.FC = () => {
  const { user, isAuthenticated } = useAuth();
  const isCustomer = isAuthenticated && user?.role === "customer";

  const actionCard = (
    <section
      aria-labelledby="delete-account-quick-actions"
      className="legal-no-print rounded-xl border border-gray-200 bg-gray-50/90 p-5 sm:p-6"
    >
      <div className="flex items-start gap-3">
        <span
          className="mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-brand-600/10 text-brand-600"
          aria-hidden="true"
        >
          <ShieldAlert className="h-5 w-5" />
        </span>
        <div className="min-w-0 flex-1">
          <h2
            id="delete-account-quick-actions"
            className="text-base font-bold text-gray-950"
          >
            Ready to delete your account?
          </h2>
          <p className="mt-1 text-sm text-gray-600 leading-relaxed">
            {isCustomer
              ? "Open your Customer Profile settings to review eligibility and permanently delete your account."
              : "Sign in to your customer account to access the Delete account option in Profile, or contact support if you need help."}
          </p>

          <div className="mt-4 flex flex-wrap gap-3">
            {isCustomer ? (
              <Link
                to={customerPath("/profile?action=delete-account")}
                className="inline-flex items-center gap-1.5 rounded-lg bg-brand-600 px-4 py-2 text-xs font-semibold text-white shadow-xs transition hover:bg-brand-700 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
              >
                <span>Open Profile Delete Settings</span>
                <ArrowRight className="h-3.5 w-3.5" aria-hidden="true" />
              </Link>
            ) : (
              <Link
                to={`${ROUTES.LOGIN}?returnUrl=${encodeURIComponent(
                  customerPath("/profile?action=delete-account")
                )}`}
                className="inline-flex items-center gap-1.5 rounded-lg bg-brand-600 px-4 py-2 text-xs font-semibold text-white shadow-xs transition hover:bg-brand-700 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
              >
                <span>Sign In to Delete Account</span>
                <ArrowRight className="h-3.5 w-3.5" aria-hidden="true" />
              </Link>
            )}

            <Link
              to={ROUTES.CONTACT}
              className="inline-flex items-center gap-1.5 rounded-lg border border-gray-300 bg-white px-4 py-2 text-xs font-semibold text-gray-800 transition hover:bg-gray-100 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
            >
              <Headphones className="h-3.5 w-3.5 text-brand-600" aria-hidden="true" />
              <span>Contact Support</span>
            </Link>
          </div>
        </div>
      </div>
    </section>
  );

  return (
    <>
      <Seo
        title="Delete Account | HomeCareX"
        description="Step-by-step guide to permanently deleting your HomeCareX account and personal data on the mobile app, website, or via customer support."
      />
      <LegalLayout {...deleteAccountContent} footerContent={actionCard} />
    </>
  );
};

export default DeleteAccountGuidePage;
