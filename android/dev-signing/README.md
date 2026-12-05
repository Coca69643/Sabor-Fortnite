# Public DEVELOPMENT signing identity — NOT a production secret

This committed test key deliberately uses the standard public Android debug
credentials: store/key password `android`, alias `androiddebugkey`.
Release builds still use `signingConfigs.debug`, now pointing to this SAME file
on every developer machine and CI runner. Never replace/regenerate this file if
you want upgrades between builds signed by it. Certificate fingerprint is pinned
in CERTIFICATE_SHA256.txt. No external secrets/setup are needed for test APKs.

**Anyone can sign an APK with this public key. It is NOT safe for a store,
production, trusted updates or sensitive data.** Use private, protected signing
for real distribution. Do not reuse it for another app.

A v2 APK built on a previous ephemeral runner may have a DIFFERENT debug key.
Same applicationId + version bump + `signingConfigs.debug` cannot bypass Android
signature verification. Upgrading that APK requires its ORIGINAL private key.
CI compares the new certificate against the prior v2 artifact when available;
a mismatch is reported, not concealed. Profile migration preserves settings
when an in-place upgrade is possible, not across uninstall/reinstall.
