# Rollcall for Android · test build

Install Rollcall.apk on Android 8+ with a current Android System WebView. Internet required. Use test data only.

1. Create an account with your email and a password of at least eight characters. Confirm by email, return to the app and sign in. Choose your permanent role.
2. A teacher creates a class and shares its join code. Students join before the session opens. Match students using the account IDs shown in the app.
3. The teacher opens a session and shares its six-character code. Students submit check-in and check-out before expiry. Refresh to view changes. Closing marks pending records absent.
4. Android 9+ offers an optional local biometric prompt. Phone settings determine the method. The server records account-based attendance only. This does not prove physical presence. No fingerprint images are collected.

The APK bundles app/ and connects to Lovable Cloud using its public client key. Database schema in database/. Login lives in memory. Sign in again after expiry or restarting the app. Use separate test accounts for teacher and student. Hardware, confirmed registration and end-to-end attendance still need device testing.

Build with Java 21, Eclipse ECJ 3.39, Android platform 35 and build tools 35. Set ANDROID_TOOLS (build tools directory), ANDROID_JAR, ECJ (jar), KEYSTORE and STOREPASS for a single-key test keystore. Run bash android/build.sh. A different signing key requires uninstalling the previous build.
