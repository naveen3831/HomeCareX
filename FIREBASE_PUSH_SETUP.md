# HomeCareX Firebase Push Notifications Setup Guide

Firebase Cloud Messaging (FCM) is wired across the **Backend** (`backend/`), **Web Frontend** (`frontend/`), and **Flutter Mobile App** (`mobile/`) for customer, partner, and admin notifications—including high-priority partner SOS alerts.

Because Firebase credentials belong to your own Google Cloud / Firebase Console account, follow these steps once to activate live push delivery.

---

## Step 1: Create Your Firebase Project

1. Open [Firebase Console](https://console.firebase.google.com/) and sign in with your Google account.
2. Click **Create a project** (or **Add project**).
3. Enter a project name such as `HomeCareX` and click **Continue**.
4. Choose whether to enable Google Analytics (optional—you can disable it cleanly for now) and click **Create project**.
5. Wait a few seconds until **Your new project is ready**, then click **Continue**.

---

## Step 2: Register the Web App (`frontend/`) & Generate a VAPID Key

1. On the Firebase **Project Overview** page, click the **Web (`</>`)** icon to add a web app.
2. Enter an app nickname like `HomeCareX Web`, leave **Firebase Hosting** unchecked (unless you deploy there), and click **Register app**.
3. Copy the keys shown inside `firebaseConfig = { ... }` into `frontend/.env` (using `frontend/.env.example` as a reference):

   ```env
   VITE_FIREBASE_API_KEY=...
   VITE_FIREBASE_AUTH_DOMAIN=...firebaseapp.com
   VITE_FIREBASE_PROJECT_ID=...
   VITE_FIREBASE_STORAGE_BUCKET=...
   VITE_FIREBASE_MESSAGING_SENDER_ID=...
   VITE_FIREBASE_APP_ID=...
   VITE_FIREBASE_MEASUREMENT_ID=... # optional
   ```

4. Click **Continue to console**.
5. Next, click the **gear icon** next to **Project Overview** -> **Project settings** -> **Cloud Messaging** tab.
6. Under **Web configuration** -> **Web Push certificates**, click **Generate key pair**.
7. Copy the generated public key string and add it to `frontend/.env`:

   ```env
   VITE_FIREBASE_VAPID_KEY=...
   ```

> **Note:** `frontend/public/firebase-messaging-sw.js` receives your config dynamically via query parameter when registered by `frontend/src/lib/firebase.ts`, so you do **not** need to hardcode keys inside `firebase-messaging-sw.js`.

---

## Step 3: Register the Android App (`mobile/`)

1. Go back to **Project Overview** -> click **Add app** -> choose the **Android** icon.
2. For **Android package name**, enter the exact `applicationId` defined in `mobile/android/app/build.gradle.kts`:

   ```text
   com.homecarex.homecarex_mobile
   ```

3. Optionally enter `HomeCareX Mobile` as the nickname and leave SHA-1 empty for FCM-only testing, then click **Register app**.
4. Click **Download google-services.json**.
5. Move the downloaded file to:

   ```text
   mobile/android/app/google-services.json
   ```

6. Click **Next** -> **Next** -> **Continue to console** in the Firebase wizard.
   - Gradle plugin setup (`com.google.gms.google-services`), `minSdk = 24`, Java 17 core library desugaring (`desugar_jdk_libs:2.1.4`), `POST_NOTIFICATIONS`, and the `homecarex_notifications` / `homecarex_urgent_alerts` channels are already configured in `mobile/android/settings.gradle.kts`, `mobile/android/app/build.gradle.kts`, `mobile/android/app/src/main/AndroidManifest.xml`, and `mobile/lib/core/services/push_notification_service.dart`.
   - `mobile/android/app/build.gradle.kts` automatically activates the `com.google.gms.google-services` plugin as soon as `mobile/android/app/google-services.json` is present.

*(Optional iOS / Flutter Web notes)*:
- **iOS (macOS only)**: Register Apple bundle ID in Firebase Console, place `GoogleService-Info.plist` in `mobile/ios/Runner/`, enable **Push Notifications** and **Remote notifications** background mode in Xcode, and upload your APNs `.p8` key in **Project Settings -> Cloud Messaging -> Apple app configuration**.
- **Flutter Web**: Pass your Firebase Web keys with `--dart-define`:
  `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_PROJECT_ID`, optional `FIREBASE_STORAGE_BUCKET`, and `FIREBASE_VAPID_KEY`.

---

## Step 4: Configure Backend Firebase Admin Credentials (`backend/`)

The Node.js backend uses `firebase-admin` (`backend/src/integrations/firebase/index.ts`) to deliver push notifications securely.

1. In Firebase Console, open the **gear icon** -> **Project settings** -> **Service accounts** tab.
2. Make sure **Node.js** is selected and click **Generate new private key** -> **Generate key**.
3. A `.json` credential file will download. Move and rename it to:

   ```text
   backend/firebase-service-account.json
   ```

   *(This filename is already ignored by root `.gitignore`—never commit it to Git.)*
4. Add the path variable to `backend/.env` (see `backend/.env.example`):

   ```env
   FIREBASE_SERVICE_ACCOUNT_PATH=./firebase-service-account.json
   ```

   **Alternative for Cloud Hosting (Render, Railway, Docker, CI)** where uploading a JSON file is inconvenient—provide either:
   - `FIREBASE_SERVICE_ACCOUNT_JSON` (full single-line JSON or base64-encoded JSON), **OR**
   - `FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`, and `FIREBASE_PRIVATE_KEY`.

---

## Step 5: Verify Locally

1. **Restart the backend** (`cd backend; npm run dev`).
   - Once configured, the startup log `[firebase] Push notifications inactive...` disappears and authenticated calls to `GET /api/v1/notifications/push-status` return `{ "success": true, "data": { "enabled": true } }`.
2. **Restart the web frontend** (`cd frontend; npm run dev`).
   - Sign in as a **Customer**, **Partner**, or **Admin**.
   - Click **Enable** on the notification permission banner (visible in Customer Notifications / Profile Notification Preferences, Partner Settings, and Admin Notifications).
   - Allow notifications in your browser. The web app saves the FCM token via `POST /api/v1/notifications/push-token`.
3. **Rebuild and launch the mobile app** (`cd mobile; flutter clean; flutter run` on an Android device or Google Play Services emulator).
   - Sign in as a Customer or Partner and accept notification permission when prompted.
   - Check Customer **Notification Settings** to see the **Firebase Push Active** status card.
4. **Trigger an alert**:
   - Create, confirm, assign, or start a booking, reply to a support ticket as Admin, review Partner KYC/training, or trigger Partner SOS.
   - Confirm notifications arrive both while the app/tab is open (foreground banners + live query refresh) and while closed/backgrounded (system tray + click deep linking), and that tokens are removed cleanly on logout.
