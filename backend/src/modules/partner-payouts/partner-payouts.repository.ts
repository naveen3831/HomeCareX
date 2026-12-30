import { Types } from 'mongoose';
import PartnerModel from '../../models/Partner';
import PayoutModel from '../../models/Payout';
import { WithdrawalModel } from '../partner-withdrawals/partner-withdrawals.models';
import type { PayoutMethod, PayoutStatus } from './partner-payouts.types';

export interface PayoutRowRaw {
  id: string;
  amount: number;
  status: PayoutStatus;
  method: PayoutMethod | null;
  transactionId: string | null;
  batchId: string | null;
  paidAt: Date | null;
  expectedDate: Date | null;
  createdAt: Date;
}

type WithdrawalLean = {
  _id: Types.ObjectId;
  amount: number;
  status: string;
  destination?: { type?: 'bank' | 'upi' };
  utr?: string;
  processedAt?: Date;
  createdAt: Date;
};

const mapWithdrawalStatus = (status: string): PayoutStatus | null => {
  if (status === 'pending') return 'pending';
  if (status === 'processing' || status === 'approved') return 'processing';
  if (status === 'paid') return 'paid';
  if (status === 'failed' || status === 'rejected') return 'failed';
  return null;
};

const mapWithdrawalRow = (w: WithdrawalLean): PayoutRowRaw | null => {
  const mappedStatus = mapWithdrawalStatus(w.status);
  if (!mappedStatus) return null;
  return {
    id: String(w._id),
    amount: w.amount,
    status: mappedStatus,
    method: w.destination?.type === 'upi' ? 'upi' : 'bank_transfer',
    transactionId: w.utr ?? null,
    batchId: null,
    paidAt: w.processedAt ?? null,
    expectedDate: null,
    createdAt: w.createdAt,
  };
};

type PayoutLean = {
  _id: Types.ObjectId;
  amount: number;
  status: PayoutStatus;
  method?: PayoutMethod;
  transactionId?: string;
  batchId?: Types.ObjectId;
  paidAt?: Date;
  expectedDate?: Date;
  createdAt: Date;
};

const mapRow = (r: PayoutLean): PayoutRowRaw => ({
  id: String(r._id),
  amount: r.amount,
  status: r.status,
  method: r.method ?? null,
  transactionId: r.transactionId ?? null,
  batchId: r.batchId ? String(r.batchId) : null,
  paidAt: r.paidAt ?? null,
  expectedDate: r.expectedDate ?? null,
  createdAt: r.createdAt,
});

/** The partner id is always part of every match, so a query can never read another partner's payouts. */
export const partnerPayoutsRepository = {
  findPartnerIdByUserId: async (userId: string): Promise<string | null> => {
    const partner = await PartnerModel.findOne({ userId }).select('_id').lean();
    return partner ? String(partner._id) : null;
  },

  /** History, newest first. The `_id` tie-break keeps the order stable. */
  listHistory: async (partnerId: string, status: PayoutStatus | undefined, limit: number): Promise<PayoutRowRaw[]> => {
    const match: Record<string, unknown> = { partnerId: new Types.ObjectId(partnerId) };
    if (status) match.status = status;
    const [rows, withdrawals] = await Promise.all([
      PayoutModel.find(match).sort({ createdAt: -1, _id: -1 }).limit(limit).lean<PayoutLean[]>(),
      WithdrawalModel.find({ partnerId: new Types.ObjectId(partnerId) })
        .sort({ createdAt: -1, _id: -1 })
        .limit(limit)
        .lean<WithdrawalLean[]>(),
    ]);

    const mappedWithdrawals = withdrawals
      .map(mapWithdrawalRow)
      .filter((w: PayoutRowRaw | null): w is PayoutRowRaw => w !== null && (!status || w.status === status));

    return [...rows.map(mapRow), ...mappedWithdrawals]
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime())
      .slice(0, limit);
  },

  /** Oldest unfinished payout: the one the partner is waiting on. Rows without a date sort last. */
  findNext: async (partnerId: string): Promise<PayoutRowRaw | null> => {
    const rows = await PayoutModel.aggregate<PayoutLean>([
      { $match: { partnerId: new Types.ObjectId(partnerId), status: { $in: ['pending', 'processing'] } } },
      { $addFields: { _noDate: { $cond: [{ $ifNull: ['$expectedDate', false] }, 0, 1] } } },
      { $sort: { _noDate: 1, expectedDate: 1, createdAt: 1, _id: 1 } },
      { $limit: 1 },
    ]);
    if (rows[0]) return mapRow(rows[0]);
    const w = await WithdrawalModel.findOne({
      partnerId: new Types.ObjectId(partnerId),
      status: { $in: ['pending', 'processing', 'approved'] },
    })
      .sort({ createdAt: 1, _id: 1 })
      .lean<WithdrawalLean>();
    return w ? mapWithdrawalRow(w) : null;
  },

  findById: async (partnerId: string, id: string): Promise<PayoutRowRaw | null> => {
    const row = await PayoutModel.findOne({ _id: id, partnerId: new Types.ObjectId(partnerId) }).lean<PayoutLean>();
    if (row) return mapRow(row);
    const w = await WithdrawalModel.findOne({ _id: id, partnerId: new Types.ObjectId(partnerId) }).lean<WithdrawalLean>();
    return w ? mapWithdrawalRow(w) : null;
  },
};

export type PartnerPayoutsRepository = typeof partnerPayoutsRepository;