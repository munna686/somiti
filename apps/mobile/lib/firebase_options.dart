// File generated for Firebase project batch18-somiti-53dc7.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macos - '
          'you can reconfigure this by running the FlutterFire CLI.',
        );
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for windows - '
          'you can reconfigure this by running the FlutterFire CLI.',
        );
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux - '
          'you can reconfigure this by running the FlutterFire CLI.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAmHVLV7zkTKxG2BiQN8uHFt4ejq_Oia_M',
    appId: '1:234881676379:web:42ab893e06103b50cb7b7e',
    messagingSenderId: '234881676379',
    projectId: 'batch18-somiti-53dc7',
    authDomain: 'batch18-somiti-53dc7.firebaseapp.com',
    storageBucket: 'batch18-somiti-53dc7.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAmHVLV7zkTKxG2BiQN8uHFt4ejq_Oia_M',
    appId: '1:234881676379:android:cd24841207e316ddcb7b7e',
    messagingSenderId: '234881676379',
    projectId: 'batch18-somiti-53dc7',
    storageBucket: 'batch18-somiti-53dc7.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyAmHVLV7zkTKxG2BiQN8uHFt4ejq_Oia_M',
    appId: '1:234881676379:ios:42ab893e06103b50cb7b7e',
    messagingSenderId: '234881676379',
    projectId: 'batch18-somiti-53dc7',
    storageBucket: 'batch18-somiti-53dc7.firebasestorage.app',
    iosBundleId: 'com.example.somiti_mobile',
  );
}
