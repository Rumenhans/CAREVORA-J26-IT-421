import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/localization/app_language.dart';
import '../../core/localization/app_strings.dart';
import '../../core/localization/sinhala_name_transliterator.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/assessment/application/emotional_assessment_service.dart';
import 'carevora_avatar.dart';

class DesktopSidebar extends ConsumerWidget {
  final String currentRoute;
  final bool isCollapsed;

  const DesktopSidebar({
    super.key,
    required this.currentRoute,
    this.isCollapsed = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider).state;
    final lang = ref.watch(languageProvider).currentLanguage;
    final strings = AppStrings(lang);
    final width = isCollapsed ? 80.0 : 265.0;

    final userName = authState.userName ?? (strings.isSinhala ? 'නේවාසිකයා' : 'Care Specialist');
    final displayUserName = strings.isSinhala
        ? SinhalaNameTransliterator.toSinhala(userName, fallback: 'නේවාසිකයා')
        : userName;
    final roleName = authState.role == UserRole.elder
        ? (strings.isSinhala ? 'වැඩිහිටියා' : 'ELDER')
        : (authState.role == UserRole.doctor
            ? (strings.isSinhala ? 'වෛද්‍යවරයා' : 'DOCTOR')
            : (strings.isSinhala ? 'භාරකරු' : 'CAREGIVER'));
    final elderHomeName = authState.elderHomeName;

    String initials = 'CV';
    final parts = userName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      initials = '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    } else if (parts.isNotEmpty && parts[0].isNotEmpty) {
      initials = parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
    }

    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: Color(0xFFFAF7FF), // Soft lavender pastel sidebar background
        border: Border(right: BorderSide(color: Color(0xFFEDE9FE), width: 1.5)),
      ),
      child: ClipRect(
        child: Stack(
          children: [
            Positioned.fill(
              child: _SidebarAuroraBotanicalBackdrop(isCollapsed: isCollapsed),
            ),
            Column(
              children: [
          // 1. Logo & Brand Header with Top Leaf Accents
          _buildBrandHeader(isCollapsed),

          // 2. Navigation Items List (Scrollable Pill Capsules)
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              children: [
                if (authState.isElder) ...[
                  _buildNavItem(
                    context,
                    icon: LucideIcons.home,
                    label: strings.isSinhala ? 'මුල් පිටුව' : strings.overview,
                    route: '/dashboard/elder-home',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.brain,
                    label: strings.isSinhala ? 'මතක පරීක්ෂාව' : strings.cognitiveAssessment,
                    route: '/dashboard/cognitive/session',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.heart,
                    label: strings.isSinhala ? 'මානසික සුවතාවය' : strings.emotionalWellness,
                    route: '/dashboard/emotional',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.sparkles,
                    label: strings.isSinhala ? 'නිර්දේශ' : 'Recommendations',
                    route: '/dashboard/elder-recommendations',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.activity,
                    label: strings.isSinhala ? 'සෞඛ්‍ය තොරතුරු' : strings.metabolicHealth,
                    route: '/dashboard/metabolic',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.gamepad2,
                    label: strings.isSinhala ? 'මතක ක්‍රීඩා' : strings.memoryGames,
                    route: '/dashboard/memory-games',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.smile,
                    label: 'Emotional Games',
                    route: '/dashboard/emotional-games',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.users,
                    label: strings.isSinhala ? 'සහය ලබා ගැනීම' : strings.stationHelpAndCalls,
                    route: '/dashboard/station-help',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.settings,
                    label: strings.isSinhala ? 'සැකසුම්' : strings.settings,
                    route: '/dashboard/settings',
                  ),
                ] else ...[
                  _buildNavItem(
                    context,
                    icon: LucideIcons.barChart3,
                    label: strings.isSinhala ? 'ප්‍රගති පුවරුව' : 'Analytics Dashboard',
                    route: '/dashboard/reports',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.users,
                    label: strings.isSinhala ? 'නේවාසික ලැයිස්තුව' : strings.residentDirectory,
                    route: '/dashboard/residents',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.brain,
                    label: authState.isCaregiver
                        ? (strings.isSinhala ? 'මතක සුවතාවය' : 'Cognitive Wellness')
                        : (strings.isSinhala ? 'මතක පරීක්ෂාව' : strings.cognitiveAssessment),
                    route: '/dashboard/cognitive/session',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.heart,
                    label: strings.isSinhala ? 'මානසික සුවතාවය' : strings.emotionalWellness,
                    route: '/dashboard/emotional',
                  ),
                  if (authState.isCaregiver)
                    _buildNavItem(
                      context,
                      icon: LucideIcons.activity,
                      label: strings.isSinhala
                          ? 'ශරීර සෞඛ්‍යය'
                          : strings.metabolicHealth,
                      route: '/dashboard/metabolic',
                    ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.bell,
                    label: strings.isSinhala ? 'දැනුම්දීම්' : strings.alertsAndNotifications,
                    route: '/dashboard/alerts',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.clipboardList,
                    label: strings.isSinhala ? 'සත්කාර සැලසුම්' : strings.carePlans,
                    route: '/dashboard/care-plans',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.sparkles,
                    label: strings.isSinhala ? 'නිර්දේශ (Recommendations)' : 'Recommendations',
                    route: '/dashboard/recommendations',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.stethoscope,
                    label: strings.isSinhala
                        ? 'වෛද්‍ය බෙහෙත්'
                        : 'Doctor Prescribing',
                    route: '/dashboard/doctor',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.pill,
                    label: strings.isSinhala
                        ? 'දිනපතා බෙහෙත්'
                        : 'Live Medicine Board',
                    route: '/dashboard/medicine',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.clipboardCheck,
                    label: strings.isSinhala
                        ? 'සමාජ සබඳතා'
                        : 'Social Audit Hub',
                    route: '/dashboard/social-audit',
                  ),
                  if (authState.isCaregiver || authState.isDoctor)
                    _buildNavItem(
                      context,
                      icon: LucideIcons.eye,
                      label: strings.isSinhala
                          ? 'හැසිරීම් රටා'
                          : 'Behaviour Patterns',
                      route: '/dashboard/behaviour-patterns',
                    ),
                  if (authState.isCaregiver || authState.isDoctor)
                    _buildNavItem(
                      context,
                      icon: LucideIcons.scanEye,
                      label: strings.isSinhala
                          ? 'AI හැසිරීම් විශ්ලේෂණය'
                          : 'AI Behaviour Analysis',
                      route: '/dashboard/ai-behaviour-analysis',
                    ),
                  if (!authState.isCaregiver)
                    _buildNavItem(
                      context,
                      icon: LucideIcons.trendingUp,
                      label: strings.isSinhala
                          ? 'මානසික ප්‍රවණතා'
                          : 'Emotional RALPA Trajectory',
                      route: '/dashboard/emotional-ralpa-trajectory',
                    ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.utensils,
                    label: strings.isSinhala
                        ? 'දාන හා පරිත්‍යාග'
                        : 'Meals & Donations',
                    route: '/dashboard/dana-bookings',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.phoneCall,
                    label: strings.isSinhala ? 'සහාය සහ ඇමතුම්' : strings.stationHelpAndCalls,
                    route: '/dashboard/station-help',
                  ),
                  _buildNavItem(
                    context,
                    icon: LucideIcons.settings,
                    label: strings.isSinhala ? 'සැකසුම්' : strings.settings,
                    route: '/dashboard/settings',
                  ),
                ],
              ],
            ),
          ),

          // 3. Pastoral Country Cottage Landscape (Shown in expanded mode)
          if (!isCollapsed) _buildSidebarLandscapeTrim(),

          // 4. User Profile Card & Log Out Button
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isCollapsed ? 8 : 12,
              vertical: 8,
            ),
            child: isCollapsed
                ? IconButton(
                    icon: const Icon(LucideIcons.logOut, color: AppColors.riskHigh),
                    onPressed: () async {
                      final allowed = await ElderAssessmentNavigationGuard.handleNavigationAttempt(
                        context,
                        targetRoute: '/login',
                        isSinhala: strings.isSinhala,
                      );
                      if (!allowed) return;
                      await ref.read(authProvider).logout();
                      if (context.mounted) context.go('/login');
                    },
                  )
                : Column(
                    children: [
                      // User Profile Capsule Card
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F3FF),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFDDD6FE), width: 1.2),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF7C3AED).withValues(alpha: 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFDDD6FE),
                                  width: 1.5,
                                ),
                              ),
                              child: CarevoraAvatar(
                                avatarUrl: authState.avatarUrl,
                                radius: 19,
                                initials: initials,
                                backgroundColor: const Color(0xFFEDE9FE),
                                foregroundColor: const Color(0xFF6D28D9),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    displayUserName,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1E1B4B),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    roleName,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF7C3AED),
                                    ),
                                  ),
                                  Text(
                                    (elderHomeName != null && elderHomeName.isNotEmpty)
                                        ? elderHomeName
                                        : 'Serene Valley Senior Living',
                                    style: const TextStyle(
                                      fontSize: 9.0,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0xFF64748B),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              LucideIcons.chevronRight,
                              size: 19,
                              color: Color(0xFF7C3AED),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Log Out Capsule Button
                      InkWell(
                        onTap: () async {
                          final allowed = await ElderAssessmentNavigationGuard.handleNavigationAttempt(
                            context,
                            targetRoute: '/login',
                            isSinhala: strings.isSinhala,
                          );
                          if (!allowed) return;
                          await ref.read(authProvider).logout();
                          if (context.mounted) context.go('/login');
                        },
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: const Color(0xFFFECACA), width: 1.2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.red.withValues(alpha: 0.04),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(LucideIcons.logOut, size: 17, color: Color(0xFFDC2626)),
                              const SizedBox(width: 8),
                              Text(
                                strings.isSinhala ? 'ඉවත්වන්න' : strings.logOut,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
          ],
        ),
      ),
    );
  }

  // Pastoral Country Cottage Landscape Trim (Removed per request)
  Widget _buildSidebarLandscapeTrim() {
    return const SizedBox.shrink();
  }

  // Brand Header with Official Transparent Carevora Logo & Top Corner Leaves
  Widget _buildBrandHeader(bool isCollapsed) {
    if (isCollapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Image.asset(
          'assets/images/carevora_logo_official.png',
          width: 44,
          height: 36,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        // Top left leaves
        const Positioned(
          top: -2,
          left: 2,
          child: Text('🌿', style: TextStyle(fontSize: 22)),
        ),
        // Top right leaves
        const Positioned(
          top: -2,
          right: 2,
          child: Text('🌿', style: TextStyle(fontSize: 22)),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
          child: Column(
            children: [
              // Official Transparent Carevora Logo blended seamlessly onto the soft lavender sidebar
              Container(
                width: 82,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFFEDE9FE).withValues(alpha: 0.72),
                      const Color(0xFFFAF7FF).withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 1.0],
                  ),
                ),
                alignment: Alignment.center,
                child: Image.asset(
                  'assets/images/carevora_logo_official.png',
                  width: 72,
                  height: 60,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
              const SizedBox(height: 4),

              // CAREVORA brand text
              const Text(
                'CAREVORA',
                style: TextStyle(
                  fontFamily: 'Serif',
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF1E1B4B),
                  letterSpacing: 2.8,
                ),
              ),
              const SizedBox(height: 1),

              // Tagline
              const Text(
                'Compassionate Care, Smarter Tomorrow',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 9.0,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF64748B),
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Navigation Pill Item (Matching Mockup with Vivid Theme Icons)
  Widget _buildNavItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String route,
    String? badge,
  }) {
    final isActive = currentRoute == route ||
        (route != '/dashboard' && currentRoute.startsWith('$route/')) ||
        (route == '/dashboard/elder-home' &&
            (currentRoute == '/dashboard/elder-meal' ||
                currentRoute == '/dashboard/elder-reading' ||
                currentRoute == '/dashboard/elder-music' ||
                currentRoute == '/dashboard/elder-creative'));

    final effectiveIconColor = _resolveIconColor(icon);

    return ValueListenableBuilder<bool>(
      valueListenable: ElderAssessmentNavigationGuard.sessionInProgress,
      builder: (context, isSessionLocked, _) {
        final bool isRouteLocked = isSessionLocked &&
            route != '/dashboard/emotional' &&
            route != '/dashboard/elder-home';

        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Opacity(
            opacity: isRouteLocked ? 0.55 : 1.0,
            child: InkWell(
              onTap: () async {
                final isSi = ProviderScope.containerOf(context, listen: false)
                    .read(languageProvider)
                    .isSinhala;
                final allowed =
                    await ElderAssessmentNavigationGuard.handleNavigationAttempt(
                  context,
                  targetRoute: route,
                  isSinhala: isSi,
                );
                if (allowed && context.mounted) {
                  context.go(route);
                }
              },
              borderRadius: BorderRadius.circular(24),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isCollapsed ? 10 : 13,
                  vertical: isCollapsed ? 10 : 8.5,
                ),
                decoration: BoxDecoration(
                  gradient: isActive
                      ? const LinearGradient(
                          colors: [Color(0xFF6D28D9), Color(0xFF7C3AED)],
                        )
                      : null,
                  color: isActive ? null : Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isActive
                        ? const Color(0xFF6D28D9)
                        : const Color(0xFFF3E8FF),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isActive
                          ? const Color(0xFF7C3AED).withValues(alpha: 0.35)
                          : Colors.black.withValues(alpha: 0.02),
                      blurRadius: isActive ? 10 : 4,
                      offset: Offset(0, isActive ? 3 : 1),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: isCollapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(
                      icon,
                      size: 19,
                      color: isActive ? Colors.white : effectiveIconColor,
                    ),
                    if (!isCollapsed) ...[
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                isActive ? FontWeight.w800 : FontWeight.w700,
                            color: isActive
                                ? Colors.white
                                : const Color(0xFF1E1B4B),
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                      if (isRouteLocked)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(
                            LucideIcons.lock,
                            size: 13,
                            color: Color(0xFF94A3B8),
                          ),
                        )
                      else if (badge != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: isActive
                                ? Colors.white
                                : const Color(0xFF7C3AED),
                            borderRadius: BorderRadius.circular(9999),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: isActive
                                  ? const Color(0xFF7C3AED)
                                  : Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // Theme-specific vibrant icon colors matching the mockup
  Color _resolveIconColor(IconData icon) {
    if (icon == LucideIcons.home) return const Color(0xFF7C3AED);
    if (icon == LucideIcons.user || icon == LucideIcons.users) return const Color(0xFF8B5CF6);
    if (icon == LucideIcons.heart) return const Color(0xFFF43F5E); // vivid pink heart
    if (icon == LucideIcons.smile || icon == LucideIcons.heartHandshake) return const Color(0xFFEC4899); // joyful rose pink
    if (icon == LucideIcons.brain || icon == LucideIcons.gamepad2) return const Color(0xFFF59E0B); // golden puzzle/game
    if (icon == LucideIcons.activity) return const Color(0xFFE11D48); // magenta pulse wave
    if (icon == LucideIcons.barChart3 || icon == LucideIcons.trendingUp) return const Color(0xFF6366F1); // indigo bar chart
    if (icon == LucideIcons.calendar || icon == LucideIcons.phoneCall) return const Color(0xFF8B5CF6);
    if (icon == LucideIcons.bookOpen || icon == LucideIcons.helpCircle || icon == LucideIcons.stethoscope) return const Color(0xFF3B82F6);
    if (icon == LucideIcons.utensils) return const Color(0xFFD97706);
    if (icon == LucideIcons.settings) return const Color(0xFF7C3AED);
    return const Color(0xFF7C3AED);
  }
}

/// Subtle Floating Lavender-Teal Botanical Leaves & Breathing Aurora Logo Glow
/// rendered behind the sidebar items with zero impact on layout height.
class _SidebarAuroraBotanicalBackdrop extends StatefulWidget {
  final bool isCollapsed;

  const _SidebarAuroraBotanicalBackdrop({required this.isCollapsed});

  @override
  State<_SidebarAuroraBotanicalBackdrop> createState() =>
      _SidebarAuroraBotanicalBackdropState();
}

class _SidebarAuroraBotanicalBackdropState
    extends State<_SidebarAuroraBotanicalBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 22),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              painter: _SidebarBotanicalAuroraPainter(
                t: _controller.value,
                isCollapsed: widget.isCollapsed,
              ),
              size: Size.infinite,
            );
          },
        ),
      ),
    );
  }
}

class _FloatingLeafSeed {
  final double xFrac;
  final double yOffset;
  final double speed;
  final double swayAmp;
  final double size;
  final double phase;
  final int colorIndex; // 0: violet, 1: teal, 2: indigo-lavender

  const _FloatingLeafSeed({
    required this.xFrac,
    required this.yOffset,
    required this.speed,
    required this.swayAmp,
    required this.size,
    required this.phase,
    required this.colorIndex,
  });
}

class _SidebarBotanicalAuroraPainter extends CustomPainter {
  final double t;
  final bool isCollapsed;

  _SidebarBotanicalAuroraPainter({
    required this.t,
    required this.isCollapsed,
  });

  static const List<_FloatingLeafSeed> _leaves = [
    _FloatingLeafSeed(xFrac: 0.14, yOffset: 0.10, speed: 1.0, swayAmp: 12, size: 11.5, phase: 0.4, colorIndex: 1),
    _FloatingLeafSeed(xFrac: 0.86, yOffset: 0.24, speed: 1.0, swayAmp: 10, size: 10.5, phase: 1.6, colorIndex: 0),
    _FloatingLeafSeed(xFrac: 0.22, yOffset: 0.40, speed: 1.0, swayAmp: 14, size: 12.0, phase: 2.7, colorIndex: 2),
    _FloatingLeafSeed(xFrac: 0.80, yOffset: 0.56, speed: 1.0, swayAmp: 11, size: 10.0, phase: 3.9, colorIndex: 1),
    _FloatingLeafSeed(xFrac: 0.16, yOffset: 0.72, speed: 1.0, swayAmp: 13, size: 11.0, phase: 4.8, colorIndex: 0),
    _FloatingLeafSeed(xFrac: 0.88, yOffset: 0.84, speed: 1.0, swayAmp: 10, size: 12.5, phase: 5.5, colorIndex: 1),
    _FloatingLeafSeed(xFrac: 0.50, yOffset: 0.64, speed: 1.0, swayAmp: 16, size: 9.5, phase: 2.1, colorIndex: 2),
    _FloatingLeafSeed(xFrac: 0.34, yOffset: 0.92, speed: 1.0, swayAmp: 12, size: 10.5, phase: 0.9, colorIndex: 1),
    _FloatingLeafSeed(xFrac: 0.68, yOffset: 0.32, speed: 1.0, swayAmp: 13, size: 9.8, phase: 4.1, colorIndex: 0),
  ];

  static const List<List<double>> _sparkles = [
    // [xFrac, yFrac, size, phase, isTeal(0/1)]
    [0.24, 0.055, 5.5, 0.3, 1],
    [0.78, 0.068, 5.0, 1.5, 0],
    [0.14, 0.14, 4.5, 2.8, 0],
    [0.88, 0.15, 5.2, 4.0, 1],
    [0.10, 0.48, 4.8, 1.1, 1],
    [0.91, 0.62, 5.0, 3.3, 0],
    [0.20, 0.82, 5.4, 5.0, 1],
    [0.84, 0.90, 4.8, 2.2, 0],
  ];

  Color _leafColor(int idx) {
    switch (idx) {
      case 1:
        return const Color(0xFF0D9488); // Clinical Teal
      case 2:
        return const Color(0xFF6366F1); // Soft Indigo
      default:
        return const Color(0xFF7C3AED); // Carevora Violet
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double angle = t * 2 * math.pi;
    final double breath = 0.5 + 0.5 * math.sin(angle * 2);

    // 1. Top Logo Breathing Aurora Glow (Indigo -> Violet -> Teal)
    final Offset logoCenter = Offset(size.width * 0.5, isCollapsed ? 32.0 : 54.0);
    final double logoGlowRadius =
        (isCollapsed ? 46.0 : 94.0) + (isCollapsed ? 6.0 : 14.0) * breath;

    final Rect topRect =
        Rect.fromCircle(center: logoCenter, radius: logoGlowRadius);
    canvas.drawCircle(
      logoCenter,
      logoGlowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF7C3AED).withValues(alpha: 0.17 + 0.07 * breath),
            const Color(0xFF0D9488).withValues(alpha: 0.09 + 0.04 * breath),
            const Color(0xFFFAF7FF).withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(topRect),
    );

    // Gentle expanding breathing halo ring around top logo
    if (!isCollapsed) {
      final double ringPhase = (t * 2.0) % 1.0;
      final double ringRadius = 32.0 + ringPhase * 52.0;
      final double ringAlpha = (1.0 - ringPhase) * 0.16;
      canvas.drawCircle(
        logoCenter,
        ringRadius,
        Paint()
          ..color = const Color(0xFF6D28D9).withValues(alpha: ringAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    // 2. Soft Bottom-Right Teal & Mid-Left Lavender Aurora Mists
    final Offset midOrb = Offset(
      size.width * (0.15 + 0.12 * math.sin(angle)),
      size.height * (0.48 + 0.05 * math.cos(angle)),
    );
    canvas.drawCircle(
      midOrb,
      size.width * 0.58,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF8B5CF6).withValues(alpha: 0.09),
            const Color(0xFFFAF7FF).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: midOrb, radius: size.width * 0.58)),
    );

    final Offset bottomOrb = Offset(
      size.width * (0.82 + 0.08 * math.cos(angle)),
      size.height * (0.86 + 0.04 * math.sin(angle)),
    );
    canvas.drawCircle(
      bottomOrb,
      size.width * 0.62,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF0D9488).withValues(alpha: 0.11),
            const Color(0xFF6366F1).withValues(alpha: 0.05),
            const Color(0xFFFAF7FF).withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromCircle(center: bottomOrb, radius: size.width * 0.62),
        ),
    );

    // 3. Subtle Floating Lavender-Teal Botanical Leaves / Petals
    final double travelHeight = size.height + 60.0;
    for (final leaf in _leaves) {
      if (isCollapsed && leaf.xFrac > 0.35 && leaf.xFrac < 0.65) continue;

      final double progress = (leaf.yOffset - t * leaf.speed) % 1.0;
      final double y = progress * travelHeight - 30.0;
      final double x = leaf.xFrac * size.width +
          math.sin(angle * 2 + leaf.phase) * leaf.swayAmp;

      // Smooth fade at top and bottom edges
      double edgeFade = 1.0;
      if (progress < 0.12) {
        edgeFade = (progress / 0.12).clamp(0.0, 1.0);
      } else if (progress > 0.88) {
        edgeFade = ((1.0 - progress) / 0.12).clamp(0.0, 1.0);
      }

      final Color baseColor = _leafColor(leaf.colorIndex);
      final double rot =
          math.sin(angle * 2 + leaf.phase) * 0.45 + (leaf.phase * 0.3);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);

      final double w = leaf.size;
      final double h = leaf.size * 1.55;
      final Path leafPath = Path()
        ..moveTo(0, -h * 0.5)
        ..quadraticBezierTo(w * 0.65, -h * 0.05, 0, h * 0.5)
        ..quadraticBezierTo(-w * 0.65, -h * 0.05, 0, -h * 0.5)
        ..close();

      canvas.drawPath(
        leafPath,
        Paint()..color = baseColor.withValues(alpha: 0.18 * edgeFade),
      );
      canvas.drawPath(
        leafPath,
        Paint()
          ..color = baseColor.withValues(alpha: 0.28 * edgeFade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );
      // Delicate central leaf vein
      canvas.drawLine(
        Offset(0, -h * 0.32),
        Offset(0, h * 0.36),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45 * edgeFade)
          ..strokeWidth = 0.8,
      );

      canvas.restore();
    }

    // 4. Twinkling 4-Point Clarity Sparkles
    for (final sp in _sparkles) {
      final double sx =
          sp[0] * size.width + math.sin(angle + sp[3]) * 6.0;
      final double sy =
          sp[1] * size.height + math.cos(angle * 1.5 + sp[3]) * 8.0;
      final double r = sp[2];
      final double twinkle =
          0.35 + 0.65 * (0.5 + 0.5 * math.sin(angle * 3 + sp[3]));
      final Color sc =
          (sp[4] == 1 ? const Color(0xFF0D9488) : const Color(0xFF6D28D9))
              .withValues(alpha: 0.28 * twinkle);

      canvas.save();
      canvas.translate(sx, sy);
      canvas.rotate(angle * 0.5 + sp[3]);
      final Path star = Path();
      for (int k = 0; k < 8; k++) {
        final double a = k * math.pi / 4;
        final double rad = k.isEven ? r : r * 0.28;
        final double px = math.cos(a) * rad;
        final double py = math.sin(a) * rad;
        if (k == 0) {
          star.moveTo(px, py);
        } else {
          star.lineTo(px, py);
        }
      }
      star.close();
      canvas.drawPath(star, Paint()..color = sc);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SidebarBotanicalAuroraPainter oldDelegate) {
    return oldDelegate.t != t || oldDelegate.isCollapsed != isCollapsed;
  }
}
