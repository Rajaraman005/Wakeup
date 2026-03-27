/// HomeScreen — Redesigned World Class UI
/// Clean white, distinct typography.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:wakeup/models/place.dart';
import 'package:wakeup/providers/auth_provider.dart';
import 'package:wakeup/providers/history_provider.dart';
import 'package:wakeup/providers/places_provider.dart';
import 'package:wakeup/screens/map_explore_screen.dart';
import 'package:wakeup/screens/place_selection_screen.dart';
import 'package:wakeup/widgets/image_carousel.dart';
import 'package:wakeup/widgets/place_search_field.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  TransportMode _selectedTransport = TransportMode.car;
  int _selectedNavIndex = 0;

  @override
  void initState() {
    super.initState();
  }

  Future<void> _onPlaceSelected(PlaceSearchResult place) async {
    final detail = await ref
        .read(placeSearchProvider.notifier)
        .getPlaceDetail(place.placeId);

    if (detail != null) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlaceSelectionScreen(placeDetail: detail),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: false,
      bottomNavigationBar: _buildBottomNavigationBar(),
      body: SafeArea(
        child: Column(
          children: [
            // Fixed Top Navbar
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Wake up ',
                          style: GoogleFonts.inter(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            color: Colors.black,
                            letterSpacing: -1.0,
                          ),
                        ),
                        const TextSpan(
                          text: '❤️',
                          style: TextStyle(
                            fontSize: 24,
                            color: Colors.red,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Stack(
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(4.0),
                        child: Icon(
                          Icons.notifications_none_rounded,
                          color: Colors.black,
                          size: 28,
                        ),
                      ),
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.redAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            
            // Dynamic Body based on Navigation Index
            Expanded(
              child: _buildBody(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_selectedNavIndex) {
      case 1:
        return const MapExploreScreen();
      case 2:
        return _buildHistoryView();
      default:
        return _buildHomeView();
    }
  }

  Widget _buildHomeView() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Search Field at the top (under branding) - PADDED
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: PlaceSearchField(onPlaceSelected: _onPlaceSelected),
          ),
          const SizedBox(height: 24),

          // 2. Image Carousel - FULL WIDTH
          const ImageCarousel(),
          const SizedBox(height: 24),

          // Mode of Transport
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Mode of Transport',
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Colors.black,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildTransportPill(TransportMode.car, Icons.directions_car_outlined, 'Car'),
                  const SizedBox(width: 12),
                  _buildTransportPill(TransportMode.bus, Icons.directions_bus_outlined, 'Bus'),
                  const SizedBox(width: 12),
                  _buildTransportPill(TransportMode.train, Icons.train_outlined, 'Train'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),

          // Last Activity Section
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Last Activity',
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Colors.black,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Real dynamic history from Supabase
          Consumer(
            builder: (context, ref, _) {
              final history = ref.watch(alarmHistoryProvider);

              if (history.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    'No recent alarms yet. Start your first journey!',
                    style: TextStyle(
                      color: Colors.black.withValues(alpha: 0.4),
                      fontSize: 14,
                    ),
                  ),
                );
              }

              return ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: history.length > 3 ? 3 : history.length,
                itemBuilder: (context, index) {
                  final item = history[index];
                  return _buildActivityTile(item.name, item.address ?? '');
                },
              );
            },
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildHistoryView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Text(
            'Journey History',
            style: GoogleFonts.inter(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: Colors.black,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Consumer(
            builder: (context, ref, _) {
              final history = ref.watch(alarmHistoryProvider);

              if (history.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.history_rounded, size: 64, color: Colors.black.withValues(alpha: 0.1)),
                      const SizedBox(height: 16),
                      Text(
                        'No history records found',
                        style: TextStyle(
                          color: Colors.black.withValues(alpha: 0.4),
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 100),
                itemCount: history.length,
                itemBuilder: (context, index) {
                  final item = history[index];
                  return _buildActivityTile(item.name, item.address ?? '');
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTransportPill(TransportMode mode, IconData icon, String label) {
    final isSelected = _selectedTransport == mode;
    return GestureDetector(
      onTap: () => setState(() => _selectedTransport = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? Colors.black : Colors.black.withValues(alpha: 0.15),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: isSelected ? Colors.white : Colors.black54),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.black,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityTile(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFF3F3F5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.black.withValues(alpha: 0.05)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.history_rounded, color: Colors.black87, size: 20),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: Colors.black,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavigationBar() {
    final double width = MediaQuery.sizeOf(context).width;
    final double itemWidth = width / 4;
    final double circleLeftPos = (_selectedNavIndex * itemWidth) + (itemWidth / 2) - 32;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        Container(
          height: 64,
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, -4),
              ),
            ],
          ),
        ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutBack,
          top: -24,
          left: circleLeftPos,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: Colors.black,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 64,
          child: Row(
            children: [
              Expanded(child: _buildNavItem(0, Icons.home_outlined)),
              Expanded(child: _buildNavItem(1, Icons.location_on_outlined)),
              Expanded(child: _buildNavItem(2, Icons.history)),
              Expanded(child: _buildNavItem(3, Icons.person_outline)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNavItem(int index, IconData icon) {
    final isSelected = _selectedNavIndex == index;
    final authState = ref.read(authStateProvider);
    final user = authState.valueOrNull;

    return GestureDetector(
      onTap: () {
        if (index == 3) {
          _showProfileSheet();
        } else {
          setState(() => _selectedNavIndex = index);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutBack,
        alignment: isSelected ? const Alignment(0, -1.4) : Alignment.center,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          child: index == 3
              ? Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.2),
                      width: 1,
                    ),
                  ),
                  child: ClipOval(
                    child: user?.avatarUrl != null
                        ? Image.network(
                            user!.avatarUrl!,
                            fit: BoxFit.cover,
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return Center(
                                child: SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    value: loadingProgress.expectedTotalBytes != null
                                        ? loadingProgress.cumulativeBytesLoaded /
                                            loadingProgress.expectedTotalBytes!
                                        : null,
                                    color: Colors.white,
                                  ),
                                ),
                              );
                            },
                            errorBuilder: (context, error, stackTrace) => Center(
                              child: Text(
                                user.initials,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              user?.initials ?? '?',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                  ),
                )
              : Icon(
                  icon,
                  key: ValueKey<String>('icon_${index}_$isSelected'),
                  size: isSelected ? 30 : 28,
                  color: isSelected ? Colors.white : Colors.black,
                ),
        ),
      ),
    );
  }

  void _showProfileSheet() {
    final authState = ref.read(authStateProvider);
    final user = authState.valueOrNull;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(28, 8, 28, 40),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 28),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.black, // Premium Black Circle as requested
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipOval(
                child: user?.avatarUrl != null
                    ? Image.network(
                        user!.avatarUrl!,
                        fit: BoxFit.cover,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2));
                        },
                        errorBuilder: (context, error, stackTrace) => Center(
                          child: Text(
                            user.initials,
                            style: GoogleFonts.inter(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                color: Colors.white),
                          ),
                        ),
                      )
                    : Center(
                        child: Text(
                          user?.initials ?? '?',
                          style: GoogleFonts.inter(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Colors.white),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(user?.displayLabel ?? 'Guest', style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.black)),
            const SizedBox(height: 4),
            Text(user?.email ?? '', style: TextStyle(fontSize: 14, color: Colors.black.withValues(alpha: 0.45), fontWeight: FontWeight.w500)),
            const SizedBox(height: 32),
            GestureDetector(
              onTap: () async {
                Navigator.of(ctx).pop();
                final authService = ref.read(authServiceProvider);
                await authService.signOut();
              },
              child: Container(
                width: double.infinity,
                height: 52,
                decoration: BoxDecoration(color: const Color(0xFFF3F3F5), borderRadius: BorderRadius.circular(14)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.logout_rounded, size: 18, color: Colors.black.withValues(alpha: 0.7)),
                    const SizedBox(width: 10),
                    Text('Sign Out', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.black.withValues(alpha: 0.7))),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum TransportMode { train, bus, car }
