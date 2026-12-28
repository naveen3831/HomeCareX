import http from '@/lib/http';
import type { LedgerType } from '../Wallet/wallet.api';

export interface TransactionEntry {
  id: string | number;
  type: LedgerType;
  description: string;
  amount: number; // signed: positive = money in, negative = money out
  createdAt: string;
}

export interface TransactionsPage {
  items: TransactionEntry[];
  total: number;
  page: number;
  limit: number;
}

interface RawEntry {
  id?: string | number;
  _id?: string;
  type: LedgerType;
  description?: string;
  amount: number;
  createdAt: string;
}

interface RawResponse {
  items?: RawEntry[];
  transactions?: RawEntry[];
  total?: number;
  page?: number;
  limit?: number;
  pagination?: { total?: number; page?: number; limit?: number };
  data?: RawResponse;
}

/** Accepts { items, total, page, limit } or { transactions, pagination } (optionally wrapped in data). */
function normalise(raw: RawResponse, page: number, limit: number): TransactionsPage {
  const body = raw.data ?? raw;
  const list = body.items ?? body.transactions ?? [];
  const pg = body.pagination;
  return {
    items: list.map((e) => ({
      id: e.id ?? e._id ?? `${e.createdAt}-${e.amount}`,
      type: e.type,
      description: e.description ?? '',
      amount: e.amount,
      createdAt: e.createdAt,
    })),
    total: body.total ?? pg?.total ?? list.length,
    page: body.page ?? pg?.page ?? page,
    limit: body.limit ?? pg?.limit ?? limit,
  };
}

/**
 * GET /partner/transactions
 * @param from inclusive start date, YYYY-MM-DD
 * @param to   inclusive end date, YYYY-MM-DD
 */
export async function getTransactions(
  page: number,
  limit: number,
  type?: LedgerType,
  from?: string,
  to?: string,
): Promise<TransactionsPage> {
  const params = new URLSearchParams({ page: String(page), limit: String(limit) });
  if (type) params.set('type', type);
  if (from) params.set('from', from);
  if (to) params.set('to', to);

  const { data } = await http.get<RawResponse>(`/partner/transactions?${params.toString()}`);
  return normalise(data, page, limit);
}