import fs from 'fs';
import path from 'path';
import dotenv from 'dotenv';
import nodemailer, { type Transporter } from 'nodemailer';
import type Mail from 'nodemailer/lib/mailer';
import { accountCreatedEmail, accountCreatedUrls, adminPartnerKycEmail, adminPartnerTrainingEmail, partnerApprovedEmail, partnerTrainingApprovedEmail, partnerCredentialsEmail, passwordResetEmail, passwordResetOtpEmail, type AccountCreatedEmailData } from './mail.templates';

const ENV_FILE_PATH = path.resolve(__dirname, '../../.env');

/** Reads latest SMTP settings from `.env` (in non-test mode) so edits take effect without restarting. */
function getMailEnv(): { host?: string; port: number; user?: string; pass?: string; from?: string } {
  let fileEnv: Record<string, string> = {};
  if (process.env.NODE_ENV !== 'test' && fs.existsSync(ENV_FILE_PATH)) {
    try {
      fileEnv = dotenv.parse(fs.readFileSync(ENV_FILE_PATH, 'utf8'));
    } catch {
      fileEnv = {};
    }
  }

  const pick = (key: string): string | undefined => {
    const val = fileEnv[key] ?? process.env[key];
    return val?.trim() || undefined;
  };

  return {
    host: pick('SMTP_HOST'),
    port: Number(pick('SMTP_PORT') || 587),
    user: pick('SMTP_USER'),
    pass: pick('SMTP_PASS'),
    from: pick('MAIL_FROM'),
  };
}

/**
 * Creates a fresh SMTP transporter on demand so long-lived servers never get
 * stuck on stale/closed idle connections from Gmail SMTP.
 */
function createTransporter(): Transporter {
  const { host, port, user, pass } = getMailEnv();
  if (!host || !user || !pass) {
    throw new Error('SMTP is not configured (SMTP_HOST, SMTP_USER, SMTP_PASS required).');
  }

  return nodemailer.createTransport({
    host,
    port,
    secure: port === 465, // 465 = SSL, 587 = STARTTLS
    connectionTimeout: 8_000,
    greetingTimeout: 8_000,
    socketTimeout: 12_000,
    auth: { user, pass },
  });
}

function resetTransporter(): void {
  // Connections are closed per send; kept for backwards compatibility with shutdown hooks.
}

/**
 * Sends mail over a fresh SMTP connection with automatic retry and detailed delivery logging.
 * Avoids stale pooled sockets so emails continue sending immediately without restarting the server.
 */
async function sendMailWithRetry(options: Mail.Options): Promise<void> {
  const mailEnv = getMailEnv();
  const from = options.from || mailEnv.from || mailEnv.user;
  const payload: Mail.Options = { ...options, from };
  const recipient = Array.isArray(payload.to) ? payload.to.join(', ') : payload.to;

  const attemptSend = async () => {
    const t = createTransporter();
    try {
      const info = await t.sendMail(payload);
      if (info.rejected && info.rejected.length > 0) {
        throw new Error(`SMTP rejected recipients: ${info.rejected.join(', ')}`);
      }
      if (process.env.NODE_ENV !== 'test') {
        console.log(`[mail] Sent "${payload.subject}" to ${recipient} (messageId=${info.messageId})`);
      }
    } finally {
      t.close();
    }
  };

  try {
    await attemptSend();
  } catch (firstErr) {
    console.warn('[mail] First send attempt failed, retrying on fresh SMTP connection:', (firstErr as Error)?.message ?? firstErr);
    await attemptSend();
  }
}

/** backend/assets/email/logo.png. Same relative path from src/services and dist/services. */
const LOGO_PATH = path.resolve(__dirname, '../../assets/email/logo.png');
const LOGO_CID = 'homecarex-logo';

/**
 * Logo for the email header. MAIL_LOGO_URL (a public https image) wins if set;
 * otherwise the PNG is attached inline (cid:) so it shows without any hosting.
 */
function logo(): { src?: string; attachments: Mail.Attachment[] } {
  const url = process.env.MAIL_LOGO_URL;
  if (url) return { src: url, attachments: [] };
  if (fs.existsSync(LOGO_PATH)) {
    return { src: `cid:${LOGO_CID}`, attachments: [{ filename: 'homecarex-logo.png', path: LOGO_PATH, cid: LOGO_CID }] };
  }
  return { attachments: [] }; // falls back to a text wordmark
}

const _escapeHtml = (value: string) =>
  value.replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[character]!);

export const mailService = {
  /** Verifies SMTP credentials and connectivity at startup without holding a stale idle socket. */
  async warmUp(): Promise<void> {
    const { host, user, pass } = getMailEnv();
    if (!host || !user || !pass) {
      return;
    }
    const t = createTransporter();
    try {
      await t.verify();
      console.log('[mail] SMTP credentials verified and ready.');
    } catch (err) {
      console.warn('[mail] SMTP warmup check failed:', (err as Error)?.message ?? err);
    } finally {
      t.close();
    }
  },

  close(): void {
    resetTransporter();
  },

  async sendAccountCreatedEmail(data: Omit<AccountCreatedEmailData, 'loginUrl' | 'profileUrl' | 'logoSrc' | 'supportEmail'>) {
    const frontendUrl = process.env.FRONTEND_URL
      || (process.env.APP_LOGIN_URL ? new URL(process.env.APP_LOGIN_URL).origin : 'http://localhost:3000');
    const urls = accountCreatedUrls(data.role, frontendUrl);
    const { src, attachments } = logo();
    const { subject, html, text } = accountCreatedEmail({
      ...data,
      ...urls,
      logoSrc: src,
      supportEmail: process.env.SUPPORT_EMAIL,
    });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: data.email,
      subject,
      text,
      html,
      attachments,
    });
  },

  async sendPartnerCredentials(to: { name: string; email: string; designation: string }, password: string) {
    const { src, attachments } = logo();
    const { subject, html, text } = partnerCredentialsEmail({
      ...to,
      password,
      loginUrl: process.env.APP_LOGIN_URL || 'http://localhost:5173/login',
      logoSrc: src,
      supportEmail: process.env.SUPPORT_EMAIL,
    });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: to.email,
      subject,
      text,
      html,
      attachments,
    });
  },

  async sendPasswordResetEmail(data: { name: string; email: string; resetUrl: string }) {
    const { src, attachments } = logo();
    const { subject, html, text } = passwordResetEmail({
      ...data,
      logoSrc: src,
      supportEmail: process.env.SUPPORT_EMAIL,
    });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: data.email,
      subject,
      text,
      html,
      attachments,
    });
  },

  async sendPasswordResetOtpEmail(data: { name: string; email: string; otp: string }) {
    const { src, attachments } = logo();
    const { subject, html, text } = passwordResetOtpEmail({
      ...data,
      logoSrc: src,
      supportEmail: process.env.SUPPORT_EMAIL,
    });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: data.email,
      subject,
      text,
      html,
      attachments,
    });
  },

  /** Partner KYC approved: link to set a new password (login is blocked until they do). */
  async sendPartnerApprovedEmail(data: { name: string; email: string; setPasswordUrl: string; validHours: number }) {
    const { src, attachments } = logo();
    const { subject, html, text } = partnerApprovedEmail({ ...data, logoSrc: src, supportEmail: process.env.SUPPORT_EMAIL });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: data.email,
      subject,
      text,
      html,
      attachments,
    });
  },

  /** Tells the admin team a partner is waiting for KYC review. `to` may hold several addresses. */
  async sendAdminPartnerKycEmail(to: string[], data: { partnerName: string; partnerEmail: string; partnerPhone?: string; category?: string; reviewUrl: string }) {
    if (to.length === 0) return;
    const { src, attachments } = logo();
    const { subject, html, text } = adminPartnerKycEmail({ ...data, logoSrc: src, supportEmail: process.env.SUPPORT_EMAIL });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to,
      subject,
      text,
      html,
      attachments,
    });
  },

  /** Tells the admin team a partner finished the training and waits for approval. */
  async sendAdminPartnerTrainingEmail(to: string[], data: { partnerName: string; partnerEmail: string; partnerPhone?: string; reviewUrl: string }) {
    if (to.length === 0) return;
    const { src, attachments } = logo();
    const { subject, html, text } = adminPartnerTrainingEmail({ ...data, logoSrc: src, supportEmail: process.env.SUPPORT_EMAIL });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to,
      subject,
      text,
      html,
      attachments,
    });
  },

  /** Training approved: tells the partner they can log in and go online. */
  async sendPartnerTrainingApprovedEmail(data: { name: string; email: string; loginUrl: string }) {
    const { src, attachments } = logo();
    const { subject, html, text } = partnerTrainingApprovedEmail({ ...data, logoSrc: src, supportEmail: process.env.SUPPORT_EMAIL });

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: data.email,
      subject,
      text,
      html,
      attachments,
    });
  },

  async sendStaffInviteEmail(data: { name: string; email: string; inviteUrl: string; invitedBy?: string }) {
    const { attachments } = logo();
    const subject = 'You have been invited to join HomeCareX';
    const text = `Hello ${data.name},\n\nYou have been invited to join HomeCareX${data.invitedBy ? ` by ${data.invitedBy}` : ''}.\nPlease accept your invite by visiting: ${data.inviteUrl}\n\nHomeCareX Team`;
    const html = `<p>Hello ${data.name},</p><p>You have been invited to join HomeCareX${data.invitedBy ? ` by ${data.invitedBy}` : ''}.</p><p><a href="${data.inviteUrl}">Accept Invite</a></p><p>HomeCareX Team</p>`;

    await sendMailWithRetry({
      from: process.env.MAIL_FROM || process.env.SMTP_USER,
      to: data.email,
      subject,
      text,
      html,
      attachments,
    });
  },
};

export default mailService;