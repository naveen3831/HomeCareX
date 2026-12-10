import { Schema, model, models, type InferSchemaType, type Model } from 'mongoose';

export const DEVICE_PLATFORMS = ['web', 'android', 'ios'] as const;
export type DevicePlatform = (typeof DEVICE_PLATFORMS)[number];

/**
 * Registered Firebase Cloud Messaging (FCM) device/browser push token for a user.
 * Keyed uniquely by `token` so signing into a different account on the same device
 * reassigns the token instead of leaking alerts to the previous account.
 */
const DeviceTokenSchema = new Schema(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    token: { type: String, required: true, unique: true, trim: true },
    platform: { type: String, enum: DEVICE_PLATFORMS, required: true, index: true },
    appRole: { type: String, enum: ['customer', 'partner', 'admin'] },
    deviceName: { type: String, trim: true, maxlength: 120 },
    lastSeenAt: { type: Date, default: Date.now },
  },
  { timestamps: true },
);

DeviceTokenSchema.index({ userId: 1, platform: 1 });

export type DeviceToken = InferSchemaType<typeof DeviceTokenSchema>;

export const DeviceTokenModel: Model<DeviceToken> =
  (models.DeviceToken as Model<DeviceToken> | undefined) ??
  model<DeviceToken>('DeviceToken', DeviceTokenSchema);

export default DeviceTokenModel;
