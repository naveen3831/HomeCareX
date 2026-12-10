import assert from 'node:assert/strict';
import type { AddressInfo } from 'node:net';
import { after, before, beforeEach, test } from 'node:test';
import express from 'express';
import { Types } from 'mongoose';
import { errorHandler } from '../../middleware/error.middleware';
import DeviceTokenModel from '../../models/DeviceToken';
import { authService } from '../auth/auth.service';
import type { AccessTokenPayload } from '../auth/auth.types';
import customerNotificationsRoutes from './customer-notifications.routes';
import { notificationsRoutes } from './notifications.routes';
import { resolveWebPushLink } from '../../integrations/firebase';
import {
  buildPushPayload,
  dispatchPushNotification,
  isPushEnabledForUser,
  type PushDependencies,
} from './push.service';

const oid = () => String(new Types.ObjectId());
const CUSTOMER = oid();
const PARTNER = oid();
const ADMIN = oid();

test('buildPushPayload formats customer, partner, and high-priority admin SOS alerts', () => {
  const bookingId = oid();
  const customerMsg = buildPushPayload(
    {
      id: 'notif-1',
      userId: CUSTOMER,
      type: 'booking.partner_arrived',
      payload: { bookingId },
    },
    'customer',
  );
  assert.equal(customerMsg.title, 'Partner arrived');
  assert.equal(customerMsg.link, `/customer/bookings/${bookingId}`);
  assert.equal(customerMsg.priority, 'normal');
  assert.equal(customerMsg.channelId, 'homecarex_notifications');
  assert.equal(customerMsg.data?.bookingId, bookingId);

  const sosMsg = buildPushPayload(
    {
      id: 'notif-sos',
      userId: ADMIN,
      type: 'sos.alert',
      payload: {
        bookingId,
        partnerId: PARTNER,
        message: 'SOS pressed by Ravi on an active job',
      },
    },
    'admin',
  );
  assert.equal(sosMsg.title, 'EMERGENCY SOS ALERT');
  assert.equal(sosMsg.body, 'SOS pressed by Ravi on an active job');
  assert.equal(sosMsg.priority, 'high');
  assert.equal(sosMsg.channelId, 'homecarex_urgent_alerts');
  assert.equal(sosMsg.link, `/admin/bookings?booking=${bookingId}`);

  const partnerJobMsg = buildPushPayload(
    {
      id: 'notif-p1',
      userId: PARTNER,
      type: 'booking.assigned',
      payload: { bookingId, title: 'New job assigned to you' },
    },
    'partner',
  );
  assert.equal(partnerJobMsg.title, 'New job assigned to you');
  assert.equal(partnerJobMsg.link, `/partner/jobs/${bookingId}`);
});

test('isPushEnabledForUser respects customer and partner preferences while never muting SOS', async () => {
  assert.equal(
    await isPushEnabledForUser(
      {
        role: 'customer',
        status: 'active',
        notificationPrefs: {
          booking: { push: false, sms: true, email: true, inApp: true },
          offers: { push: true, sms: false, email: false, inApp: true },
        },
      },
      CUSTOMER,
      'booking.confirmed',
    ),
    false,
  );

  assert.equal(
    await isPushEnabledForUser(
      {
        role: 'customer',
        status: 'active',
        notificationPrefs: {
          offers: { push: true, sms: false, email: false, inApp: true },
        },
      },
      CUSTOMER,
      'offer.new',
    ),
    true,
  );

  assert.equal(
    await isPushEnabledForUser(
      { role: 'partner', status: 'active' },
      PARTNER,
      'booking.assigned',
      {
        findPartnerSettings: async () => ({
          notifications: { push: true, jobAlerts: false, promotions: true },
        }),
      },
    ),
    false,
  );

  assert.equal(
    await isPushEnabledForUser(
      { role: 'partner', status: 'active' },
      PARTNER,
      'skill.reviewed',
      {
        findPartnerSettings: async () => ({
          notifications: { push: true, jobAlerts: false, promotions: false },
        }),
      },
    ),
    true,
  );

  assert.equal(
    await isPushEnabledForUser({ role: 'admin', status: 'active' }, ADMIN, 'sos.alert'),
    true,
  );
  assert.equal(
    await isPushEnabledForUser({ role: 'customer', status: 'blocked' }, CUSTOMER, 'booking.confirmed'),
    false,
  );
});

test('dispatchPushNotification sends via FCM and prunes invalid tokens', async () => {
  const removed: string[] = [];
  let sentTokens: string[] = [];
  let sentTitle = '';

  const deps: PushDependencies = {
    isConfigured: () => true,
    isDbReady: () => true,
    findUser: async () => ({ role: 'customer', status: 'active', notificationPrefs: {} }),
    findPartnerSettings: async () => null,
    findDeviceTokens: async () => ['valid-token-1', 'stale-token-2'],
    deleteInvalidTokens: async (tokens) => {
      removed.push(...tokens);
    },
    sendPushToTokens: async (tokens, payload) => {
      sentTokens = tokens;
      sentTitle = payload.title;
      return {
        configured: true,
        sent: 1,
        failed: 1,
        invalidTokens: ['stale-token-2'],
      };
    },
  };

  const res = await dispatchPushNotification(
    {
      id: 'n-100',
      userId: CUSTOMER,
      type: 'payment.succeeded',
      payload: { bookingId: oid() },
    },
    deps,
  );

  assert.deepEqual(sentTokens, ['valid-token-1', 'stale-token-2']);
  assert.equal(sentTitle, 'Payment successful');
  assert.deepEqual(removed, ['stale-token-2']);
  assert.equal(res.sent, 1);
  assert.equal(res.failed, 1);
});

test('resolveWebPushLink only returns https URLs accepted by FCM webpush.fcmOptions', () => {
  const prevFrontendUrl = process.env.FRONTEND_URL;
  try {
    process.env.FRONTEND_URL = 'http://localhost:3000';
    assert.equal(resolveWebPushLink('/customer/bookings/123'), undefined);

    process.env.FRONTEND_URL = 'https://homecarex.example.com/';
    assert.equal(
      resolveWebPushLink('/customer/bookings/123'),
      'https://homecarex.example.com/customer/bookings/123',
    );
    assert.equal(
      resolveWebPushLink('https://homecarex.example.com/admin/notifications'),
      'https://homecarex.example.com/admin/notifications',
    );
  } finally {
    if (prevFrontendUrl === undefined) delete process.env.FRONTEND_URL;
    else process.env.FRONTEND_URL = prevFrontendUrl;
  }
});

test('dispatchPushNotification returns cleanly when Firebase is not configured', async () => {
  let called = false;
  const deps: PushDependencies = {
    isConfigured: () => false,
    isDbReady: () => true,
    findUser: async () => {
      called = true;
      return null;
    },
    findPartnerSettings: async () => null,
    findDeviceTokens: async () => [],
    deleteInvalidTokens: async () => undefined,
    sendPushToTokens: async () => ({ configured: false, sent: 0, failed: 0, invalidTokens: [] }),
  };

  const res = await dispatchPushNotification(
    { id: 'n-101', userId: CUSTOMER, type: 'booking.created', payload: {} },
    deps,
  );

  assert.equal(called, false);
  assert.equal(res.configured, false);
  assert.equal(res.sent, 0);
});

/* ---------- HTTP routes for push token registration ---------- */

type TokenRow = { _id: string; userId: string; token: string; platform: string; appRole?: string; updatedAt: Date };
let tokenStore: TokenRow[] = [];

const origVerify = authService.verifyAccessToken;
const origFindOneAndUpdate = DeviceTokenModel.findOneAndUpdate;
const origDeleteOne = DeviceTokenModel.deleteOne;

const app = express();
app.use(express.json());
app.use('/notifications', notificationsRoutes);
app.use('/customer/notifications', customerNotificationsRoutes);
app.use(errorHandler);

let base = '';
let close = () => Promise.resolve();

before(() => {
  authService.verifyAccessToken = ((token: string): AccessTokenPayload => {
    const [role, sub] = token.split(':');
    if (!sub) throw Object.assign(new Error('bad token'), { status: 401 });
    return { sub, role } as AccessTokenPayload;
  }) as never;

  DeviceTokenModel.findOneAndUpdate = (async (
    filter: { token: string },
    update: { $set: Omit<TokenRow, '_id' | 'updatedAt'> },
  ) => {
    const existing = tokenStore.find((r) => r.token === filter.token);
    if (existing) {
      Object.assign(existing, update.$set, { updatedAt: new Date() });
      return existing;
    }
    const created: TokenRow = {
      _id: oid(),
      ...update.$set,
      updatedAt: new Date(),
    };
    tokenStore.push(created);
    return created;
  }) as never;

  DeviceTokenModel.deleteOne = (async (filter: { userId: string; token: string }) => {
    const beforeLen = tokenStore.length;
    tokenStore = tokenStore.filter(
      (r) => !(r.userId === filter.userId && r.token === filter.token),
    );
    return { deletedCount: beforeLen - tokenStore.length };
  }) as never;

  const server = app.listen(0);
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  close = () => new Promise((r) => server.close(() => r()));
});

after(async () => {
  authService.verifyAccessToken = origVerify;
  DeviceTokenModel.findOneAndUpdate = origFindOneAndUpdate;
  DeviceTokenModel.deleteOne = origDeleteOne;
  await close();
});

beforeEach(() => {
  tokenStore = [];
});

test('push-token endpoints validate auth, upsert/reassign token, and delete on logout', async () => {
  const custToken = `customer:${CUSTOMER}`;
  const partnerToken = `partner:${PARTNER}`;
  const sampleFcm = 'fcm_token_example_1234567890';

  const unauth = await fetch(`${base}/notifications/push-token`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sampleFcm, platform: 'web' }),
  });
  assert.equal(unauth.status, 401);

  const bad = await fetch(`${base}/notifications/push-token`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${custToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: 'short', platform: 'toaster' }),
  });
  assert.equal(bad.status, 400);

  const regCustomer = await fetch(`${base}/customer/notifications/push-token`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${custToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sampleFcm, platform: 'android', deviceName: 'Pixel' }),
  });
  assert.equal(regCustomer.status, 201);
  assert.equal(tokenStore.length, 1);
  assert.equal(tokenStore[0].userId, CUSTOMER);

  // Another user logging into same browser/device takes ownership of the token
  const regPartner = await fetch(`${base}/notifications/push-token`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${partnerToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sampleFcm, platform: 'android' }),
  });
  assert.equal(regPartner.status, 201);
  assert.equal(tokenStore.length, 1);
  assert.equal(tokenStore[0].userId, PARTNER);

  // Customer cannot delete partner's token
  const delWrong = await fetch(`${base}/customer/notifications/push-token`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${custToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sampleFcm }),
  });
  assert.equal(delWrong.status, 200);
  assert.equal(tokenStore.length, 1);

  const delRight = await fetch(`${base}/notifications/push-token`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${partnerToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sampleFcm }),
  });
  assert.equal(delRight.status, 200);
  assert.equal(tokenStore.length, 0);

  // Mobile clients also unregister via DELETE ?token=... without a JSON body.
  const reReg = await fetch(`${base}/notifications/push-token`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${partnerToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: sampleFcm, platform: 'android' }),
  });
  assert.equal(reReg.status, 201);
  assert.equal(tokenStore.length, 1);

  const delQueryOnly = await fetch(
    `${base}/notifications/push-token?token=${encodeURIComponent(sampleFcm)}`,
    {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${partnerToken}` },
    },
  );
  assert.equal(delQueryOnly.status, 200);
  assert.equal(tokenStore.length, 0);

  const statusRes = await fetch(`${base}/notifications/push-status`, {
    headers: { Authorization: `Bearer ${custToken}` },
  });
  assert.equal(statusRes.status, 200);
});
