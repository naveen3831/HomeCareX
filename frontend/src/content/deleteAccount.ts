import type { LegalDocumentContent } from "./terms";

export const deleteAccountContent: LegalDocumentContent = {
  title: "Delete Account",
  description:
    "Follow these step-by-step instructions to permanently delete your HomeCareX account and associated personal data from the mobile app, website, or via customer support.",
  lastUpdated: "December 8, 2026",
  sections: [
    {
      id: "overview",
      title: "1. Overview",
      content: [
        "You can permanently delete your HomeCareX account at any time directly inside the HomeCareX mobile app or web portal, or by submitting a verified request to customer support.",
        "• Immediate Self-Service: Customers without active bookings or remaining wallet funds can complete account deletion immediately from Profile settings.",
        "• Permanent Action: Deleting your account cannot be reversed. Once confirmed, your login credentials and personal profile are erased.",
      ],
    },
    {
      id: "mobile-app-steps",
      title: "2. Steps to Delete via Mobile App",
      content: [
        "Follow these steps on Android or iOS to delete your HomeCareX account from the mobile application:",
        "• Step 1: Open the HomeCareX mobile app and sign in to the account you want to delete.",
        "• Step 2: Tap the Profile tab on the bottom navigation bar.",
        "• Step 3: Scroll down to the bottom of your Profile screen and tap Delete account.",
        "• Step 4: Review the permanent deletion warning showing which data will be removed.",
        "• Step 5: Tap Yes, delete to confirm. Your account and active session will be removed immediately.",
      ],
    },
    {
      id: "website-steps",
      title: "3. Steps to Delete via Website",
      content: [
        "Follow these steps if you are deleting your HomeCareX account from a desktop or mobile browser:",
        "• Step 1: Sign in to your HomeCareX customer account on the website.",
        "• Step 2: Open your Profile page from the account menu (or use the quick link below if signed in).",
        "• Step 3: Scroll to the Delete account section and select Delete account.",
        "• Step 4: Verify that you have no upcoming or live bookings and zero remaining wallet balance.",
        "• Step 5: Select Yes, delete in the confirmation dialog to permanently delete your account.",
      ],
    },
    {
      id: "support-request",
      title: "4. Delete via Customer Support",
      content: [
        "If you no longer have access to your password, are using a partner account, or cannot sign in, you can request deletion through our support team:",
        "• Email Request: Email support@homecarex.com or privacy@homecarex.com from your registered email address with the subject 'Account Deletion Request' along with your full name and registered phone number.",
        "• Contact Form or Phone: Reach out through our /contact page or call +91 93902 12572 between 9 AM and 8 PM.",
        "• Verification & Timeline: For your security, we verify account ownership before processing manual deletion requests and confirm completion within 7 business days.",
      ],
    },
    {
      id: "prerequisites",
      title: "5. Requirements Before Deleting",
      content: [
        "To prevent losing ongoing services or funds by accident, two conditions must be met before self-service deletion succeeds:",
        "• No Open or Live Bookings: All upcoming, assigned, en-route, or in-progress bookings must be completed or cancelled before deleting your account.",
        "• Zero Wallet Balance: Any remaining balance in your HomeCareX wallet must be used or settled before the account can be closed.",
      ],
    },
    {
      id: "data-impact",
      title: "6. Data Deleted vs. Data Retained",
      content: [
        "When your account deletion completes, HomeCareX handles your data as follows:",
        "• Permanently Deleted: Your profile details (name, email address, phone number), uploaded profile photo, password credentials, saved service addresses, notification settings, wallet records, and all active login sessions.",
        "• Retained for Legal & Accounting Records: Past booking invoices, payment/refund ledgers, reviews, and support ticket history may be retained in anonymized or compliance archives as required by tax, accounting, partner payout audits, and applicable law (see our Privacy Policy).",
      ],
    },
    {
      id: "contact",
      title: "7. Need Help?",
      content: [
        "If an active booking or wallet issue blocks your deletion or you have privacy questions, contact our team directly:",
        "• Email Support: privacy@homecarex.com or support@homecarex.com",
        "• Phone Helpline: +91 93902 12572",
        "• Support Page: /contact",
      ],
    },
  ],
};
