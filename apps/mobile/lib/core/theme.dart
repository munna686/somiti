import 'package:flutter/material.dart';

import '../data/models.dart';

class AppColors {
  static const brand = Color(0xFF0F766E);
  static const brandDark = Color(0xFF064E3B);
  static const brandLight = Color(0xFF14B8A6);
  static const success = Color(0xFF059669);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFDC2626);
  static const info = Color(0xFF2563EB);
  static const neutral = Color(0xFF64748B);

  static const brandGradient = LinearGradient(
    colors: [Color(0xFF0F766E), Color(0xFF047857), Color(0xFF065F46)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const dueCardGradient = LinearGradient(
    colors: [Color(0xFF065F46), Color(0xFF0F766E), Color(0xFF047857)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const goldGradient = LinearGradient(
    colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color method(PaymentMethod m) => switch (m) {
        PaymentMethod.bkash => const Color(0xFFE2136E),
        PaymentMethod.nagad => const Color(0xFFF15A24),
        PaymentMethod.rocket => const Color(0xFF8C3494),
        PaymentMethod.bankTransfer => info,
        PaymentMethod.cash => neutral,
      };

  static Color submission(SubmissionStatus s) => switch (s) {
        SubmissionStatus.verified => success,
        SubmissionStatus.rejected => danger,
        SubmissionStatus.failed => neutral,
        SubmissionStatus.clarificationRequested => info,
        _ => warning,
      };

  static Color cycle(CycleStatus s) => switch (s) {
        CycleStatus.paid || CycleStatus.waived => success,
        CycleStatus.overdue => danger,
        CycleStatus.unpaid => neutral,
        _ => warning,
      };

  static Color account(AccountStatus s) => switch (s) {
        AccountStatus.active => success,
        AccountStatus.suspended => warning,
        AccountStatus.closed => danger,
        AccountStatus.inactive => neutral,
      };
}

IconData methodIcon(PaymentMethod m) => switch (m) {
      PaymentMethod.bkash || PaymentMethod.nagad || PaymentMethod.rocket => Icons.phone_iphone_rounded,
      PaymentMethod.bankTransfer => Icons.account_balance_rounded,
      PaymentMethod.cash => Icons.payments_rounded,
    };

ThemeData buildTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.brand,
    brightness: brightness,
    primary: AppColors.brand,
    surface: isLight ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
  );

  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: brightness,
    fontFamily: 'Roboto',
  );

  return base.copyWith(
    scaffoldBackgroundColor: isLight ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
    appBarTheme: AppBarTheme(
      backgroundColor: isLight ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: isLight ? 2 : 1,
      shadowColor: isLight ? Colors.black.withValues(alpha: 0.06) : Colors.black45,
      margin: EdgeInsets.zero,
      color: isLight ? Colors.white : const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isLight
              ? const Color(0xFFE2E8F0)
              : const Color(0xFF334155).withValues(alpha: 0.6),
          width: 1,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: isLight ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: isLight ? const Color(0xFFE2E8F0) : const Color(0xFF334155)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.brand, width: 2),
      ),
      filled: true,
      fillColor: isLight ? Colors.white : const Color(0xFF1E293B),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        elevation: 2,
        shadowColor: AppColors.brand.withValues(alpha: 0.3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.3),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide(color: isLight ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
