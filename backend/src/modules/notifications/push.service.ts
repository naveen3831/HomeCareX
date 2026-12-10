import mongoose from 'mongoose';
import {
  isFirebaseConfigured,
  sendPushToTokens,
  type FirebasePushPayload,
  type PushDispatchResult,
} from '../../integrations/firebase';
import DeviceTokenModel, { type DevicePlatform } from '../../models/DeviceToken';
import PartnerSettingsModel, { DEFAULT_PARTNER_SETTINGS } from '../../models/PartnerSettings';
import UserModel from '../../models/User';
import {
  NOTIFICATION_TOPICS,
  type NotificationTopic,
} from '../customer-profile/customer-profile.constants';
import { resolveNotifications } from '../customer-profile/customer-profile.service';
import { groupOf, HIGH_PRIORITY_TYPES } from './notifications.constants';

export interface PushNotificationInput {
  id: string;
  userId: string;
  type: string;
  payload?: Record<string, unknown> | null;
}

export interface RegisterDeviceTokenInput {
  userId: string;
  token: string;
  platform: DevicePlatform;
  appRole?: 'customer' | 'partner' | 'admin';
  deviceName?: string;
}

export interface PushDependencies {
  isConfigured: () => boolean;
  isDbReady: () => boolean;
  findUser: (userId: string) => Promise<{
    role?: string;
    status?: string;
    notificationPrefs?: unknown;
  } | null>;
  findPartnerSettings: (userId: string) => Promise<{
    notifications?: {
      push?: boolean;
      jobAlerts?: boolean;
      promotions?: boolean;
    };
  } | null>;
  findDeviceTokens: (userId: string) => Promise<string[]>;
  deleteInvalidTokens: (tokens: string[]) => Promise<void>;
  sendPushToTokens: (
    tokens: string[],
    payload: FirebasePushPayload,
  ) => Promise<PushDispatchResult>;
}

const defaultDeps: PushDependencies = {
  isConfigured: isFirebaseConfigured,
  isDbReady: () => mongoose.connection.readyState === 1,
  findUser: async (userId) =>
    UserModel.findById(userId)
      .select('role status notificationPrefs')
      .lean<{ role?: string; status?: string; notificationPrefs?: unknown } | null>(),
  findPartnerSettings: async (userId) =>
    PartnerSettingsModel.findOne({ userId })
      .select('notifications')
      .lean<{ notifications?: { push?: boolean; jobAlerts?: boolean; promotions?: boolean } } | null>(),
  findDeviceTokens: async (userId) => {
    const rows = await DeviceTokenModel.find({ userId }).select('token').lean<{ token: string }[]>();
    return rows.map((r) => r.token).filter(Boolean);
  },
  deleteInvalidTokens: async (tokens) => {
    if (tokens.length === 0) return;
    await DeviceTokenModel.deleteMany({ token: { $in: tokens } });
  },
  sendPushToTokens,
};

const OBJECT_ID = /^[0-9a-fA-F]{24}$/;
const str = (v: unknown): string | undefined =>
  typeof v === 'string' && v.trim() ? v.trim() : undefined;
const idStr = (v: unknown): string | undefined => {
  const s = str(v);
  return s && OBJECT_ID.test(s) ? s : undefined;
};

const humanizeType = (type: string): string => {
  const clean = type.replace(/[._:]+/g, ' ').trim();
  return clean ? clean.charAt(0).toUpperCase() + clean.slice(1) : 'HomeCareX Notification';
};

const DEFAULT_COPY: Record<string, { title: string; body: string }> = {
  'booking.created': {
    title: 'Booking placed',
    body: 'We received your booking and are confirming the details.',
  },
  'booking.confirmed': {
    title: 'Booking confirmed',
    body: 'Your booking is confirmed.',
  },
  'booking.assigned': {
    title: 'Partner assigned',
    body: 'A partner has been assigned to your booking.',
  },
  'booking.started': {
    title: 'Service update',
    body: 'Your partner has started the job.',
  },
  'booking.partner_arrived': {
    title: 'Partner arrived',
    body: 'Your partner has arrived. Share the start code from your booking.',
  },
  'booking.completed': {
    title: 'Service completed',
    body: 'Your service is complete. Please rate your experience.',
  },
  'booking.cancelled': {
    title: 'Booking cancelled',
    body: 'Your booking was cancelled.',
  },
  'booking.rescheduled': {
    title: 'Booking rescheduled',
    body: 'Your booking time slot was updated.',
  },
  'payment.succeeded': {
    title: 'Payment successful',
    body: 'Payment received. Your booking is confirmed.',
  },
  'payment.failed': {
    title: 'Payment failed',
    body: "Your payment didn't go through. Please try again.",
  },
  'payout.processed': {
    title: 'Payout processed',
    body: 'Your payout has been processed.',
  },
  'payout.failed': {
    title: 'Payout failed',
    body: 'A partner payout failed and needs attention.',
  },
  'refund.requested': {
    title: 'Refund requested',
    body: 'A refund request was filed and awaits review.',
  },
  'refund.updated': {
    title: 'Refund update',
    body: 'There is an update on your refund.',
  },
  'partner.approved': {
    title: 'Account approved',
    body: 'Your HomeCareX partner application was approved.',
  },
  'partner.rejected': {
    title: 'Application update',
    body: 'There is an update on your HomeCareX partner application.',
  },
  'kyc.submitted': {
    title: 'KYC submitted',
    body: 'A partner submitted KYC documents for review.',
  },
  'training.completed': {
    title: 'Training completed',
    body: 'A partner finished training and is waiting for approval.',
  },
  'skill.requested': {
    title: 'Skill request',
    body: 'A partner requested approval for a new skill.',
  },
  'skill.reviewed': {
    title: 'Skill review update',
    body: 'Your skill request has been reviewed.',
  },
  'offer.new': {
    title: 'New offer',
    body: 'A new offer is available for you on HomeCareX.',
  },
  'ticket.created': {
    title: 'New support ticket',
    body: 'A new support ticket was submitted.',
  },
  'ticket.reply': {
    title: 'Support reply',
    body: 'You received a new reply on your support ticket.',
  },
  'sla.breach': {
    title: 'Support SLA breach',
    body: 'A support ticket breached its SLA target.',
  },
  'sos.alert': {
    title: 'EMERGENCY SOS ALERT',
    body: 'A partner pressed SOS and needs immediate assistance.',
  },
  'system.announcement': {
    title: 'HomeCareX Update',
    body: 'Open HomeCareX to view the latest announcement.',
  },
};

export function resolvePushTopic(type: string): NotificationTopic | null {
  if (type.startsWith('reminder.')) return 'reminders';
  const group = groupOf(type);
  if ((NOTIFICATION_TOPICS as readonly string[]).includes(group)) {
    return group as NotificationTopic;
  }
  return null;
}

export function buildPushLink(
  role: string | undefined,
  type: string,
  payload: Record<string, unknown>,
): string {
  const bookingId = idStr(payload.bookingId);
  const ticketId = idStr(payload.ticketId);
  const partnerId = idStr(payload.partnerId);
  const refundId = idStr(payload.refundId);
  const payoutId = idStr(payload.payoutId);

  if (role === 'admin') {
    switch (type) {
      case 'sos.alert':
      case 'partner:sos':
        return bookingId
          ? `/admin/bookings?booking=${encodeURIComponent(bookingId)}`
          : partnerId
            ? `/admin/partners/${encodeURIComponent(partnerId)}`
            : '/admin/notifications';
      case 'kyc.submitted':
      case 'training.completed':
        return partnerId
          ? `/admin/partners/${encodeURIComponent(partnerId)}`
          : '/admin/partners';
      case 'refund.requested':
      case 'refund.updated':
        return refundId
          ? `/admin/refunds/${encodeURIComponent(refundId)}`
          : '/admin/refunds';
      case 'payout.failed':
        return payoutId
          ? `/admin/payouts/${encodeURIComponent(payoutId)}`
          : '/admin/payouts';
      case 'skill.requested':
        return '/admin/skill-requests';
      case 'sla.breach':
      case 'ticket.created':
      case 'ticket.reply':
        return ticketId
          ? `/admin/support/${encodeURIComponent(ticketId)}`
          : '/admin/support';
      default:
        return bookingId
          ? `/admin/bookings?booking=${encodeURIComponent(bookingId)}`
          : '/admin/notifications';
    }
  }

  if (role === 'partner') {
    if (bookingId) return `/partner/jobs/${encodeURIComponent(bookingId)}`;
    if (ticketId) return `/partner/support/${encodeURIComponent(ticketId)}`;
    return '/partner';
  }

  if (bookingId) return `/customer/bookings/${encodeURIComponent(bookingId)}`;
  if (ticketId) return `/customer/support/tickets?ticket=${encodeURIComponent(ticketId)}`;
  return '/customer/notifications';
}

export function buildPushPayload(
  input: PushNotificationInput,
  role?: string,
): FirebasePushPayload {
  const payload = input.payload ?? {};
  const fallback = DEFAULT_COPY[input.type] ?? {
    title: humanizeType(input.type),
    body: 'Open HomeCareX for details.',
  };

  let title = str(payload.title) ?? fallback.title;
  let body = str(payload.message) ?? fallback.body;

  if (input.type === 'refund.updated' && !str(payload.message)) {
    const status = (str(payload.status) ?? 'updated').replace(/_/g, ' ').toLowerCase();
    const amount = typeof payload.amount === 'number' ? ` of ₹${payload.amount}` : '';
    body = `Your refund${amount} is ${status}.`;
  }

  if (input.type === 'booking.started' && !str(payload.title)) {
    title = payload.stage === 'en_route' ? 'Partner on the way' : 'Service started';
  }

  const isHigh = HIGH_PRIORITY_TYPES.includes(input.type) || input.type === 'sos.alert';
  const group = groupOf(input.type);
  const link = buildPushLink(role, input.type, payload);

  const data: Record<string, string> = {
    notificationId: input.id,
    type: input.type,
    group,
    link,
    priority: isHigh ? 'high' : 'normal',
    ...(role ? { role } : {}),
  };

  for (const key of [
    'bookingId',
    'ticketId',
    'ticketRef',
    'partnerId',
    'refundId',
    'payoutId',
    'stage',
  ]) {
    const val = str(payload[key]);
    if (val) data[key] = val;
  }

  return {
    title,
    body,
    link,
    priority: isHigh ? 'high' : 'normal',
    channelId: isHigh ? 'homecarex_urgent_alerts' : 'homecarex_notifications',
    tag: isHigh ? `sos-${idStr(payload.bookingId) ?? idStr(payload.partnerId) ?? input.id}` : input.id,
    data,
  };
}

export async function isPushEnabledForUser(
  user: { role?: string; status?: string; notificationPrefs?: unknown },
  userId: string,
  type: string,
  deps: Pick<PushDependencies, 'findPartnerSettings'> = defaultDeps,
): Promise<boolean> {
  if (user.status === 'blocked') {
    return false;
  }

  // SOS emergency alerts can never be muted.
  if (HIGH_PRIORITY_TYPES.includes(type) || type === 'sos.alert') {
    return true;
  }

  if (user.role === 'admin') {
    return true;
  }

  if (user.role === 'partner') {
    const settings = await deps.findPartnerSettings(userId).catch(() => null);
    const notif = {
      ...DEFAULT_PARTNER_SETTINGS.notifications,
      ...(settings?.notifications ?? {}),
    };
    if (!notif.push) return false;
    if (type.startsWith('booking.') && !notif.jobAlerts) return false;
    if (type.startsWith('offer.') && !notif.promotions) return false;
    return true;
  }

  // Customer preferences matrix
  const matrix = resolveNotifications(user.notificationPrefs);
  const topic = resolvePushTopic(type);
  if (topic) {
    return matrix[topic].push;
  }
  return true;
}

export async function registerDeviceToken(
  input: RegisterDeviceTokenInput,
): Promise<{ id: string; platform: DevicePlatform; updatedAt: Date }> {
  const token = input.token.trim();
  const doc = await DeviceTokenModel.findOneAndUpdate(
    { token },
    {
      $set: {
        userId: input.userId,
        token,
        platform: input.platform,
        ...(input.appRole ? { appRole: input.appRole } : {}),
        ...(input.deviceName ? { deviceName: input.deviceName.trim() } : {}),
        lastSeenAt: new Date(),
      },
    },
    { upsert: true, new: true, setDefaultsOnInsert: true },
  );

  return {
    id: String(doc._id),
    platform: doc.platform as DevicePlatform,
    updatedAt: doc.updatedAt,
  };
}

export async function unregisterDeviceToken(
  userId: string,
  token: string,
): Promise<number> {
  const cleaned = token.trim();
  if (!cleaned) return 0;
  const result = await DeviceTokenModel.deleteOne({ userId, token: cleaned });
  return result.deletedCount ?? 0;
}

export async function unregisterDeviceTokenValue(token?: string): Promise<number> {
  if (!token || !token.trim() || mongoose.connection.readyState !== 1) return 0;
  const result = await DeviceTokenModel.deleteOne({ token: token.trim() });
  return result.deletedCount ?? 0;
}

export async function dispatchPushNotification(
  input: PushNotificationInput,
  deps: PushDependencies = defaultDeps,
): Promise<PushDispatchResult> {
  if (!deps.isConfigured() || !deps.isDbReady()) {
    return { configured: false, sent: 0, failed: 0, invalidTokens: [] };
  }

  const user = await deps.findUser(input.userId);
  if (!user) {
    return { configured: true, sent: 0, failed: 0, invalidTokens: [] };
  }

  const allowed = await isPushEnabledForUser(user, input.userId, input.type, deps);
  if (!allowed) {
    return { configured: true, sent: 0, failed: 0, invalidTokens: [] };
  }

  const tokens = await deps.findDeviceTokens(input.userId);
  if (tokens.length === 0) {
    return { configured: true, sent: 0, failed: 0, invalidTokens: [] };
  }

  const message = buildPushPayload(input, user.role);
  const result = await deps.sendPushToTokens(tokens, message);

  if (result.invalidTokens.length > 0) {
    await deps.deleteInvalidTokens(result.invalidTokens).catch((err) => {
      console.warn('[push] Failed removing invalid FCM tokens:', err);
    });
  }

  return result;
}
