import http from '@/lib/http';

// Partner wallet API: GET /partner/wallet
// The balance (available / pending) is computed on the server from the ledger.
// Nothing here ever calculates or trusts a balance on the client.

export type LedgerType = 'earning' | 'incentive' | 'adjustment' | 'payout' | 'refund_deduction' | 'commission_deduction';

export interface LedgerEntry {
  id: string;
  type: LedgerType;
  amount: number; // INR; negative = money leaving the wallet (payout, refund_deduction, commission_deduction)
  description: string;
  createdAt: string; // ISO
}

export interface WalletSummary {
  available: number;
  pending: number;
  currency: 'INR';
  recent: LedgerEntry[];
}

interface RawEntry {
  id?: string | number;
  _id?: string;
  type: LedgerType;
  description?: string;
  amount: number;
  createdAt: string;
}

interface RawSummary {
  available?: number;
  pending?: number;
  recent?: RawEntry[];
  data?: RawSummary; // { success, data: {...} } envelope
}

const num = (v: unknown): number => (typeof v === 'number' && Number.isFinite(v) ? v : 0);

function normalise(raw: RawSummary): WalletSummary {
  const body = raw.data ?? raw;
  return {
    available: num(body.available),
    pending: num(body.pending),
    currency: 'INR',
    recent: (body.recent ?? []).map((e) => ({
      id: String(e.id ?? e._id ?? `${e.createdAt}-${e.amount}`),
      type: e.type,
      amount: num(e.amount),
      description: e.description ?? '',
      createdAt: e.createdAt,
    })),
  };
}

export async function getWalletSummary(): Promise<WalletSummary> {
  const { data } = await http.get<RawSummary>('/partner/wallet');
  return normalise(data);
}