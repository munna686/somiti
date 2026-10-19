// Registers the release Android package in Firebase and installs its config.
//
//   node register-android-app.js bd.somiti.somiti_mobile            # dry run
//   node register-android-app.js bd.somiti.somiti_mobile --apply    # register + write files
//
// Writes android/app/google-services.json and updates the Android appId in
// lib/firebase_options.dart. Uses the existing Firebase app if the package is
// already registered.
const fs = require('fs');
const path = require('path');
const { getProjectManagement } = require('firebase-admin/project-management');
const { APPLY, positional, banner } = require('./common');

const MOBILE = path.join(__dirname, '..', '..');

async function main() {
  const pkg = positional[0];
  if (!pkg || !/^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/.test(pkg)) {
    console.error('Usage: node register-android-app.js <package.name> [--apply]');
    process.exit(1);
  }
  banner(`Android app ${pkg}`);
  const pm = getProjectManagement();

  const apps = await pm.listAndroidApps();
  let app = null;
  for (const a of apps) {
    const meta = await a.getMetadata();
    console.log(`Registered: ${meta.packageName} (${meta.appId})`);
    if (meta.packageName === pkg) app = a;
  }

  if (!APPLY) {
    console.log(app ? `\n${pkg} is already registered.` : `\n${pkg} is not registered yet.`);
    console.log('Dry run only. Add --apply to register it (if needed) and write the config files.');
    return;
  }
  if (!app) {
    app = await pm.createAndroidApp(pkg, 'Somiti Android');
    console.log(`Registered ${pkg}.`);
  }
  const config = await app.getConfig();
  fs.writeFileSync(path.join(MOBILE, 'android', 'app', 'google-services.json'), config);
  console.log('Wrote android/app/google-services.json');

  const appId = JSON.parse(config).client.find((c) => c.client_info.android_client_info.package_name === pkg)
    .client_info.mobilesdk_app_id;
  const optionsFile = path.join(MOBILE, 'lib', 'firebase_options.dart');
  const options = fs.readFileSync(optionsFile, 'utf8');
  const updated = options.replace(
    /(static const FirebaseOptions android = FirebaseOptions\([\s\S]*?appId: ')[^']*(')/,
    `$1${appId}$2`,
  );
  if (updated === options) {
    console.log(`Could not find the android appId in firebase_options.dart — set it to ${appId} by hand.`);
  } else {
    fs.writeFileSync(optionsFile, updated);
    console.log(`Updated lib/firebase_options.dart (android appId ${appId}).`);
  }
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
