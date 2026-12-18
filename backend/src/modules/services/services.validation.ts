import { z } from 'zod';
import { Types } from 'mongoose';

const objectId = z.string().refine((v) => Types.ObjectId.isValid(v), 'Invalid id');

const addOnSchema = z.object({
  id: objectId.optional(), // send back the existing id to keep an add-on's identity
  name: z.string().trim().min(2).max(60),
  price: z.number().min(0).max(1_000_000),
});

const mediaSchema = z.object({ url: z.string().trim().min(1).max(300_000), alt: z.string().trim().max(160).default('') });
const faqSchema = z.object({ question: z.string().trim().min(1).max(200), answer: z.string().trim().min(1).max(1000) });
const checklistSchema = z.object({ label: z.string().trim().min(1).max(200), required: z.boolean().default(false) });
const lineSchema = z.string().trim().min(1).max(200);

export const serviceCreateSchema = z.object({
  categoryId: objectId,
  name: z.string().trim().min(2, 'Name must be at least 2 characters').max(80),
  description: z.string().trim().max(1000).optional(),
  basePrice: z.number().min(0).max(1_000_000),
  durationMinutes: z.number().int().min(5).max(1440).optional(),
  addOns: z.array(addOnSchema).max(20).optional(),
  active: z.boolean().optional(),
  media: z.array(mediaSchema).max(10).optional(),
  inclusions: z.array(lineSchema).max(30).optional(),
  exclusions: z.array(lineSchema).max(30).optional(),
  faqs: z.array(faqSchema).max(30).optional(),
  checklist: z.array(checklistSchema).max(50).optional(),
});

export const serviceUpdateSchema = serviceCreateSchema.partial().refine((v) => Object.keys(v).length > 0, {
  message: 'Nothing to update',
});

/** Bulk reorder: every item carries its final sortOrder; ids must be unique. */
export const serviceReorderSchema = z.object({
  items: z
    .array(z.object({ id: objectId, sortOrder: z.number().int().min(0).max(100_000) }))
    .min(1)
    .max(1000)
    .refine((a) => new Set(a.map((i) => i.id)).size === a.length, { message: 'Duplicate ids in reorder request' }),
});

export const serviceQuerySchema = z.object({
  category: z.string().trim().max(100).optional(), // category id or slug
  q: z.string().trim().max(60).optional(),
  active: z.enum(['true', 'false']).optional(), // admin list only
});
