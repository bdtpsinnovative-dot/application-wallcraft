//lib/main.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:firebase_core/firebase_core.dart'; // ✅ เพิ่มตัวนี้
import 'firebase_options.dart'; // ✅ เพิ่มตัวนี้ (ไฟล์ที่นายรัน flutterfire generate มา)
import 'services/notification_service.dart'; // ✅ เพิ่มตัวนี้
import 'services/auth_service.dart';
import 'services/app_update_service.dart';
import 'screens/auth/login_screen.dart';
import 'screens/home/home_screen.dart';
import 'package:device_preview/device_preview.dart';


const Color kDarkBg = Color(0xFF0F0F11);
const Color kLimeGreen = Color(0xFFD2E862);

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await dotenv.load(fileName: ".env");

    // 🔥 ปลุกพลัง Firebase ตรงนี้ครับนาย
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // Notifications currently use mobile-only plugins and dart:io.
    if (!kIsWeb) {
      await NotificationService.initNotification();
    }

    print("✅ Load .env and Firebase success");
  } catch (e) {
    print("❌ Error initializing: $e");
  }

  runApp(
    DevicePreview(
      enabled: kIsWeb && !kReleaseMode, // ปิดบนเครื่องจริง (Android/iOS) ไม่ให้มีกรอบมือถือซ้อน
      defaultDevice: Devices.ios.iPhone13ProMax,
      builder: (context) => const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        AuthService.ensureFreshSession().then((_) {
          return AppUpdateService.syncDeviceAndVersion();
        }),
      );
      unawaited(AppUpdateService.checkForUpdate());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Wallcraft',
      locale: DevicePreview.locale(context),
      theme: ThemeData(
        brightness: Brightness.dark,
        platform: kIsWeb ? TargetPlatform.iOS : null,
        fontFamily: (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS)
            ? 'IBMPlexSansThai'
            : null,
        scaffoldBackgroundColor: kDarkBg,
        canvasColor: kDarkBg,
        dialogBackgroundColor: const Color(0xFF1C1C1E),
        colorScheme: const ColorScheme.dark(
          primary: kLimeGreen,
          surface: Color(0xFF1C1C1E),
          onPrimary: Colors.black,
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Colors.white),
          bodyLarge: TextStyle(color: Colors.white),
        ),
        useMaterial3: true,
      ),
      builder: (context, child) {
        final previewChild = DevicePreview.appBuilder(context, child);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarColor: kDarkBg,
            systemNavigationBarDividerColor: kDarkBg,
            systemNavigationBarIconBrightness: Brightness.light,
            systemNavigationBarContrastEnforced: false,
          ),
          child: previewChild,
        );
      },
      home: const CheckAuth(),
    );
  }
}

class CheckAuth extends StatefulWidget {
  const CheckAuth({super.key});

  @override
  State<CheckAuth> createState() => _CheckAuthState();
}

class _CheckAuthState extends State<CheckAuth> {
  @override
  void initState() {
    super.initState();
    _checkLoginStatus();
  }

  Future<void> _checkLoginStatus() async {
    final prefs = await SharedPreferences.getInstance();
    var token = prefs.getString('auth_token');

    // ถ้า Token หมดอายุ ให้ลองต่ออายุหรือ Silent Re-Auth ล่วงหน้าทันที
    AuthRefreshResult? refreshResult;
    if (AuthService.isTokenExpired(token)) {
      refreshResult = await AuthService.ensureFreshSession();
      token = prefs.getString('auth_token');
    }

    if (mounted) {
      final keepExistingSession =
          token != null &&
          token.isNotEmpty &&
          refreshResult != AuthRefreshResult.invalid;
      if (keepExistingSession) {
        unawaited(AppUpdateService.syncDeviceAndVersion());
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => const HomeScreen(),
            transitionsBuilder: (_, a, __, c) =>
                FadeTransition(opacity: a, child: c),
          ),
        );
      } else {
        Navigator.pushReplacement(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => const LoginScreen(),
            transitionsBuilder: (_, a, __, c) =>
                FadeTransition(opacity: a, child: c),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: kDarkBg,
      body: Center(child: CircularProgressIndicator(color: kLimeGreen)),
    );
  }
}
