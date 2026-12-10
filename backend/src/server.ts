import 'dotenv/config';
import http from 'http';
import mongoose from 'mongoose';

import app from './app';
import { initSockets } from './sockets';
import { registerEarningsListeners } from './modules/earnings/earnings.listener';
import { initFirebase } from './integrations/firebase';
import { mailService } from './services/mail.service';
import { seedDefaultSettings } from './modules/settings/settings.service';
import { seedDefaultDesignations } from './modules/designations/designations.service';
import { seedDefaultCategories } from './modules/categories/categories.service';
import { seedDefaultServices } from './modules/services/services.service';
import { seedDefaultCoupons } from './modules/coupons/coupons.seed';
import { upsertCatalogSeed } from './modules/catalog/catalog.seed';
import { ServiceModel } from './models/Service';
import { startReferralWorker } from './modules/referrals/referrals.worker';
import { startSlaSweep } from './modules/admin-tickets/admin-tickets.sla-sweep';
import {
  ReferralCodeModel,
  ReferralModel,
} from './modules/referrals/referrals.model';
import {
  WalletLedgerModel,
  WalletModel,
} from './models/Wallet';

const timed = async <T>(
  label: string,
  fn: () => Promise<T>,
): Promise<T> => {
  const start = Date.now();

  try {
    return await fn();
  } finally {
    console.log(`[timing] ${label}: ${Date.now() - start} ms`);
  }
};

const server = http.createServer(app);

// Attach Socket.IO to the same HTTP server, otherwise /socket.io/ requests
// fall through to Express and return 404. Must happen once, before listen().
initSockets(server);

const PORT = Number(process.env.PORT) || 5000;

let stopReferralWorker: (() => void) | undefined;
let stopSlaSweep: (() => void) | undefined;
let shuttingDown = false;

/**
 * Seed default data without preventing the server from running
 * if a non-critical seeding operation fails.
 */
const seedDefaults = async (): Promise<void> => {
  try {
    const added = await timed('seed settings', seedDefaultSettings);

    if (added > 0) {
      console.log(`Seeded ${added} default setting(s)`);
    }

    await timed('seed designations', seedDefaultDesignations);

    const freshCatalog = await timed(
      'count services',
      async () => (await ServiceModel.estimatedDocumentCount()) === 0,
    );

    await timed('seed categories', seedDefaultCategories);
    await timed('seed services', seedDefaultServices);
    await timed('seed coupons', seedDefaultCoupons);
    if (freshCatalog) await timed('catalog seed', upsertCatalogSeed);

    console.log('[startup] Default seeding completed.');
  } catch (error) {
    console.error('[startup] Default seeding failed:', error);
  }
};

/**
 * Connect to MongoDB, initialize critical indexes, start the HTTP
 * server once, and then start background workers and listeners.
 */
const startServer = async (): Promise<void> => {
  try {
    if (!process.env.DATABASE_URL) {
      throw new Error(
        'DATABASE_URL is missing from your environment.',
      );
    }

    await timed('mongo connect', async () => {
      await mongoose.connect(process.env.DATABASE_URL as string, {
        readPreference: 'primaryPreferred',
        serverSelectionTimeoutMS: 10000,
      });
    });

    console.log('Connected to MongoDB');

    // Initialize critical indexes before accepting requests that
    // can modify referral rewards or wallet balances.
    await timed('initialize critical indexes', async () => {
      await Promise.all([
        ReferralCodeModel.init(),
        ReferralModel.init(),
        WalletModel.init(),
        WalletLedgerModel.init(),
      ]);
    });

    await new Promise<void>((resolve, reject) => {
      const onError = (error: Error): void => {
        server.removeListener('listening', onListening);
        reject(error);
      };

      const onListening = (): void => {
        server.removeListener('error', onError);
        resolve();
      };

      server.once('error', onError);
      server.once('listening', onListening);
      server.listen(PORT);
    });

    console.log(`HomeCareX server running on port ${PORT}`);
    console.log(
      `[timing] process uptime at listen: ${Math.round(
        process.uptime() * 1000,
      )} ms`,
    );

    // Start background workers and listeners exactly once.
    stopReferralWorker = startReferralWorker((error) =>
      console.error(
        '[referral-worker] Background referral processing failed:',
        error instanceof Error ? error.message : String(error),
      ),
    );

    registerEarningsListeners();
    initFirebase();
    void mailService.warmUp();
    stopSlaSweep = startSlaSweep();

    // Seeding is non-critical and can complete after the server starts.
    void seedDefaults();
  } catch (error) {
    console.error('[startup] Failed to start HomeCareX:', error);
    process.exitCode = 1;

    stopReferralWorker?.();
    stopSlaSweep?.();

    if (server.listening) {
      await new Promise<void>((resolve) => {
        server.close(() => resolve());
      });
    }

    if (mongoose.connection.readyState !== 0) {
      try {
        await mongoose.connection.close();
      } catch (closeError) {
        console.error(
          '[startup] Failed to close MongoDB connection:',
          closeError,
        );
      }
    }
  }
};

/**
 * Gracefully stop background workers, the HTTP server, and MongoDB.
 */
const shutdown = async (): Promise<void> => {
  if (shuttingDown) return;
  shuttingDown = true;

  console.log('Stopping server gracefully...');

  stopReferralWorker?.();
  stopSlaSweep?.();
  mailService.close();

  try {
    if (server.listening) {
      await new Promise<void>((resolve, reject) => {
        server.close((error) => {
          if (error) {
            reject(error);
          } else {
            resolve();
          }
        });
      });
    }

    if (mongoose.connection.readyState !== 0) {
      await mongoose.connection.close();
    }

    console.log('Database connection closed.');
    process.exitCode = 0;
  } catch (error) {
    console.error('Error during graceful shutdown:', error);
    process.exitCode = 1;
  }
};

process.on('SIGTERM', () => {
  void shutdown();
});

process.on('SIGINT', () => {
  void shutdown();
});

void startServer();