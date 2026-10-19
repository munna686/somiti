import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import 'images.dart';

/// The society logo: the one the president uploaded (Settings → Society),
/// else the bundled logo.
class AppLogo extends ConsumerWidget {
  final double size;
  final double borderRadius;
  final bool showShadow;

  const AppLogo({
    super.key,
    this.size = 72,
    this.borderRadius = 16,
    this.showShadow = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final custom = ref.watch(settingsProvider).valueOrNull?.org.logoUrl;
    Widget fallback(BuildContext context, Object error, StackTrace? stackTrace) => Container(
          color: theme.colorScheme.primaryContainer,
          child: Icon(Icons.savings_outlined, size: size * 0.5, color: theme.colorScheme.primary),
        );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: theme.colorScheme.primary.withValues(alpha: 0.15),
                  blurRadius: 16,
                  spreadRadius: 2,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: custom != null
            ? Image(image: imageFrom(custom), width: size, height: size, fit: BoxFit.cover, errorBuilder: fallback)
            : Image.asset('assets/images/logo.jpg', width: size, height: size, fit: BoxFit.cover, errorBuilder: fallback),
      ),
    );
  }
}

/// Animated splash & loading screen with custom logo pulse & spinning ring animation.
class AppLogoLoadingAnimation extends StatefulWidget {
  final String? message;
  final double size;

  const AppLogoLoadingAnimation({
    super.key,
    this.message,
    this.size = 90,
  });

  @override
  State<AppLogoLoadingAnimation> createState() => _AppLogoLoadingAnimationState();
}

class _AppLogoLoadingAnimationState extends State<AppLogoLoadingAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _scaleAnim = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );

    _pulseAnim = Tween<double>(begin: 0.2, end: 0.6).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = widget.size;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return Stack(
              alignment: Alignment.center,
              children: [
                // Outer glowing aura
                Container(
                  width: size + 28,
                  height: size + 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary.withValues(alpha: _pulseAnim.value * 0.25),
                  ),
                ),
                // Circular progress spinner around logo
                SizedBox(
                  width: size + 16,
                  height: size + 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      theme.colorScheme.primary,
                    ),
                  ),
                ),
                // Pulsing logo container
                Transform.scale(
                  scale: _scaleAnim.value,
                  child: AppLogo(
                    size: size,
                    borderRadius: size * 0.22,
                  ),
                ),
              ],
            );
          },
        ),
        if (widget.message != null) ...[
          const SizedBox(height: 24),
          Text(
            widget.message!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }
}
