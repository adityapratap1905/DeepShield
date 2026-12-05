import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../routes/app_router.dart';

/// Floating five-tab navigation for the primary mobile destinations.
class MainShell extends StatelessWidget {
  final Widget child;

  const MainShell({super.key, required this.child});

  static const _tabs = [
    AppRoutes.home,
    AppRoutes.explore,
    AppRoutes.scan,
    AppRoutes.learn,
    AppRoutes.profile,
  ];

  static const _items = [
    _NavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
    _NavItem(Icons.explore_outlined, Icons.explore_rounded, 'Explore'),
    _NavItem(Icons.center_focus_weak_rounded, Icons.document_scanner_rounded,
        'Scan'),
    _NavItem(Icons.auto_stories_outlined, Icons.auto_stories_rounded, 'Learn'),
    _NavItem(Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
  ];

  void _onTap(BuildContext context, int index) {
    HapticFeedback.selectionClick();
    context.go(_tabs[index]);
  }

  @override
  Widget build(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;
    var currentIndex = _tabs.indexWhere((tab) => path == tab);
    if (currentIndex < 0 && path.startsWith(AppRoutes.scan)) currentIndex = 2;
    if (currentIndex < 0 &&
        (path == AppRoutes.history || path == AppRoutes.notifications)) {
      currentIndex = 4;
    }
    if (currentIndex < 0) currentIndex = 0;

    return Scaffold(
      body: child,
      extendBody: true,
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 7),
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(25),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: Theme.of(context).brightness == Brightness.dark
                      ? 0.28
                      : 0.09,
                ),
                blurRadius: 26,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(25),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: _BottomNavSurface(
                currentIndex: currentIndex,
                items: _items,
                onTap: (index) => _onTap(context, index),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const _NavItem(this.icon, this.activeIcon, this.label);
}

class _BottomNavSurface extends StatelessWidget {
  final int currentIndex;
  final List<_NavItem> items;
  final ValueChanged<int> onTap;

  const _BottomNavSurface({
    required this.currentIndex,
    required this.items,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final border =
        isDark ? AppColors.cardBorderDark : AppColors.cardBorderLight;

    return Container(
      decoration: BoxDecoration(
        color: surface.withValues(alpha: isDark ? 0.88 : 0.92),
        border: Border.all(color: border.withValues(alpha: 0.9)),
        borderRadius: BorderRadius.circular(25),
      ),
      child: Row(
        children: List.generate(items.length, (index) {
          final item = items[index];
          final selected = index == currentIndex;
          return Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              label: item.label,
              child: InkWell(
                onTap: () => onTap(index),
                child: _NavItemView(
                  item: item,
                  selected: selected,
                  isDark: isDark,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _NavItemView extends StatelessWidget {
  final _NavItem item;
  final bool selected;
  final bool isDark;

  const _NavItemView({
    required this.item,
    required this.selected,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? AppColors.primary : AppColors.primaryLight;
    final secondary =
        isDark ? AppColors.textTertiaryDark : AppColors.textTertiaryLight;
    final isScan = item.label == 'Scan';

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: isScan ? 42 : 34,
            height: isScan ? 38 : 28,
            decoration: BoxDecoration(
              gradient: isScan
                  ? (isDark
                      ? AppColors.primaryGradientDark
                      : AppColors.primaryGradientLight)
                  : null,
              color: !isScan && selected
                  ? accent.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(isScan ? 14 : 10),
              boxShadow: isScan
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.28),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: animation,
                child: child,
              ),
              child: Icon(
                selected ? item.activeIcon : item.icon,
                key: ValueKey(selected),
                size: isScan ? 22 : 20,
                color: isScan
                    ? Colors.white
                    : selected
                        ? accent
                        : secondary,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            item.label,
            style: TextStyle(
              color: selected ? accent : secondary,
              fontSize: 10,
              letterSpacing: 0.1,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
