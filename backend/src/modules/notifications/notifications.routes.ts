import { Router } from 'express';
import { z } from 'zod';
import { validate } from '../../middleware/validation.middleware';
import { authenticate, getAuthUser } from '../../middleware/auth.middleware';
import { isFirebaseConfigured } from '../../integrations/firebase';
import { DEVICE_PLATFORMS } from '../../models/DeviceToken';
import { asyncHandler } from '../../utils/asyncHandler';
import { sendSuccess } from '../../utils/response';
import { notificationsService } from './notifications.service';
import { registerDeviceToken, unregisterDeviceToken } from './push.service';

/** Mounted at /api/v1/notifications. Any signed-in user, own notifications only. */
export const notificationsRoutes = Router();
notificationsRoutes.use(authenticate);

// `.strict()` rejects unknown query keys, so every supported key (limit, unread) must be listed here.
const listQuerySchema = z
  .object({
    limit: z.coerce.number().int().min(1).max(100).default(30),
    unread: z.enum(["true", "false"]).optional(),
  })
  .strict();

const idParamsSchema = z.object({
  id: z.string().regex(/^[0-9a-fA-F]{24}$/, "Invalid notification id"),
});

const pushTokenBodySchema = z
  .object({
    token: z.string().trim().min(10).max(4096),
    platform: z.enum(DEVICE_PLATFORMS),
    deviceName: z.string().trim().max(120).optional(),
  })
  .strict();

const deletePushTokenBodySchema = z
  .object({
    token: z.string().trim().min(10).max(4096).optional(),
  })
  .strict()
  .optional()
  .default({});

/**
 * GET /api/v1/notifications/push-status
 * Non-secret status indicating whether server-side Firebase Cloud Messaging is configured.
 */
notificationsRoutes.get(
  '/push-status',
  asyncHandler(async (_req, res) => {
    sendSuccess(res, { enabled: isFirebaseConfigured() });
  }),
);

/**
 * POST /api/v1/notifications/push-token
 * Register or refresh an FCM device/browser token for the authenticated user.
 */
notificationsRoutes.post(
  '/push-token',
  validate(pushTokenBodySchema, 'body'),
  asyncHandler(async (req, res) => {
    const user = getAuthUser(req);
    const body = req.body as z.infer<typeof pushTokenBodySchema>;
    const saved = await registerDeviceToken({
      userId: user.id,
      token: body.token,
      platform: body.platform,
      appRole: user.role,
      deviceName: body.deviceName,
    });
    sendSuccess(res, saved, { status: 201 });
  }),
);

/**
 * DELETE /api/v1/notifications/push-token
 * Unregister an FCM token for the authenticated user (e.g. on logout or opt-out).
 */
notificationsRoutes.delete(
  '/push-token',
  validate(deletePushTokenBodySchema, 'body'),
  asyncHandler(async (req, res) => {
    const { id } = getAuthUser(req);
    const bodyToken = (req.body as z.infer<typeof deletePushTokenBodySchema>)?.token;
    const queryToken = typeof req.query.token === 'string' ? req.query.token : undefined;
    const token = bodyToken ?? queryToken ?? '';
    const deleted = token ? await unregisterDeviceToken(id, token) : 0;
    sendSuccess(res, { deleted });
  }),
);

/**
 * GET /api/v1/notifications
 * List notifications belonging to the authenticated user.
 */
notificationsRoutes.get(
  '/',
  validate(listQuerySchema, 'query'),
  asyncHandler(async (req, res) => {
    const { id } = getAuthUser(req);

    // Validation middleware parses the query before the handler runs.
    const { limit, unread } = req.query as unknown as z.infer<
      typeof listQuerySchema
    >;

    const [items, unreadCount] = await Promise.all([
      notificationsService.listForUser(id, limit, unread === 'true'),
      notificationsService.unreadCount(id),
    ]);
    sendSuccess(res, items, { meta: { unread: unreadCount } });
  }),
);

/**
 * PATCH /api/v1/notifications/read-all
 * Mark all notifications belonging to the authenticated user as read.
 */
notificationsRoutes.patch(
  '/read-all',
  asyncHandler(async (req, res) => {
    const { id } = getAuthUser(req);

    await notificationsService.markAllRead(id);

    sendSuccess(res, { ok: true });
  }),
);

/**
 * PATCH /api/v1/notifications/:id/read
 * Mark one of the authenticated user's notifications as read.
 */
notificationsRoutes.patch(
  '/:id/read',
  validate(idParamsSchema, 'params'),
  asyncHandler(async (req, res) => {
    const { id } = getAuthUser(req);
    const notificationId = req.params.id as string;

    await notificationsService.markRead(id, notificationId);

    sendSuccess(res, { ok: true });
  }),
);

export default notificationsRoutes;