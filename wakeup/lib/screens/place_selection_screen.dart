import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wakeup/core/map_styles.dart';
import 'package:wakeup/models/place.dart';
import 'package:wakeup/models/nearby_stop.dart';
import 'package:wakeup/providers/journey_provider.dart';
import 'package:wakeup/providers/nearby_stops_provider.dart';
import 'package:wakeup/services/location_service.dart';
import 'package:wakeup/services/alarm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/journey.dart';
import 'package:wakeup/providers/history_provider.dart';

class PlaceSelectionScreen extends ConsumerStatefulWidget {
  const PlaceSelectionScreen({super.key, required this.placeDetail});

  final PlaceDetail placeDetail;

  @override
  ConsumerState<PlaceSelectionScreen> createState() =>
      _PlaceSelectionScreenState();
}

class _PlaceSelectionScreenState extends ConsumerState<PlaceSelectionScreen> {
  int _selectedBuffer = 10;
  bool _isCustomSelected = false;
  bool _isSheetCollapsed = false;
  bool _isAddressExpanded = false;
  String _distanceAway = 'Calculating...';
  bool _isActivating = false;
  GoogleMapController? _mapController;
  bool _hasFitBounds = false;
  
  // Map styles are now centralized in MapStyles class


  void _showCustomTimerDialog() {
    final controller = TextEditingController(
        text: _isCustomSelected ? _selectedBuffer.toString() : '');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Custom Buffer',
            style: GoogleFonts.inter(fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter minutes before arrival to wake you up.'),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              cursorColor: Colors.black,
              decoration: InputDecoration(
                hintText: 'e.g. 25',
                suffixText: 'min',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.black, width: 2),
                ),
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.black,
                    side: const BorderSide(color: Colors.black12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('CANCEL',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    final val = int.tryParse(controller.text);
                    if (val != null && val > 0) {
                      setState(() {
                        _selectedBuffer = val;
                        _isCustomSelected = true;
                      });
                      Navigator.pop(context);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    elevation: 0,
                  ),
                  child: const Text('SET',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _calculateDistance();
  }

  Future<void> _calculateDistance() async {
    final locResult = await LocationService().getCurrentLocation();
    if (locResult case Success(:final data)) {
      final distanceMeters = Geolocator.distanceBetween(
        data.latitude,
        data.longitude,
        widget.placeDetail.latitude,
        widget.placeDetail.longitude,
      );
      final km = (distanceMeters / 1000).toStringAsFixed(0);
      if (mounted) {
        setState(() {
          _distanceAway = '$km km from your location';
        });
      }
    } else {
      if (mounted) {
        setState(() {
          _distanceAway = 'Distance unavailable';
        });
      }
    }
  }

  /// Opens the Nearby Stops discovery popup.
  void _showStopsDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _StopsDiscoverySheet(
        placeDetail: widget.placeDetail,
      ),
    );
  }

  Future<void> _activateAlarm() async {
    setState(() => _isActivating = true);

    // Start background setup
    final stopsState = ref.read(nearbyStopsProvider);
    final selectedStops = stopsState.selected;

    // Start the journey tracking
    final result = await ref.read(journeyProvider.notifier).startJourney(
          destination:
              LatLng(widget.placeDetail.latitude, widget.placeDetail.longitude),
          destinationName: widget.placeDetail.name,
          destinationAddress: widget.placeDetail.address,
          bufferMinutes: _selectedBuffer,
          intermediateStops: selectedStops,
        );
      
    // FAANG Level: Record this in persistent alarm history
    ref.read(alarmHistoryProvider.notifier).recordAlarm(widget.placeDetail, _selectedBuffer);

    // Save history
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_dest_name', widget.placeDetail.name);
    await prefs.setString('last_dest_address', widget.placeDetail.address);

    if (!mounted) return;

    if (result case Success()) {
      // In-place transition! No navigate.
      setState(() => _isActivating = false);
    } else if (result case Failure(:final error)) {
      setState(() => _isActivating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.message), backgroundColor: Colors.redAccent),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final LatLng destLatLng =
        LatLng(widget.placeDetail.latitude, widget.placeDetail.longitude);

    final stopsState = ref.watch(nearbyStopsProvider);
    final selectedStops = stopsState.stops.where((s) => s.isSelected);

    final journey = ref.watch(journeyProvider);

    // Auto-fit bounds logic
    ref.listen<Journey?>(journeyProvider, (prev, next) {
      if (next != null && 
          next.routePoints.isNotEmpty && 
          next.currentPosition != null && 
          !_hasFitBounds) {
        _hasFitBounds = true;
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) _fitBounds(next);
        });
      }
      
      // Reset fit bounds flag when journey stops
      if (next == null && prev != null) {
        _hasFitBounds = false;
      }
    });

    // Dynamic Markers & Polylines
    final markers = <Marker>{};
    final polylines = <Polyline>{};

    if (journey != null) {
      // TRACKING MODE MARKERS
      if (journey.currentPosition != null) {
        markers.add(
          Marker(
            markerId: const MarkerId('current'),
            position: journey.currentPosition!,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
          ),
        );
      }
      markers.add(
        Marker(
          markerId: const MarkerId('destination'),
          position: journey.destination,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: InfoWindow(title: journey.destinationName),
        ),
      );
      
      for (final stop in journey.intermediateStops) {
        if (!stop.isSelected) continue;
        markers.add(
          Marker(
            markerId: MarkerId('stop_${stop.id}'),
            position: LatLng(stop.lat, stop.lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(
              stop.isReached ? BitmapDescriptor.hueCyan : BitmapDescriptor.hueOrange,
            ),
          ),
        );
      }

      if (journey.routePoints.isNotEmpty) {
        polylines.add(
          Polyline(
            polylineId: const PolylineId('route'),
            points: journey.routePoints,
            color: Colors.black,
            width: 5,
          ),
        );
      }
    } else {
      // SELECTION MODE MARKERS
      markers.add(
        Marker(
          markerId: const MarkerId('destination'),
          position: destLatLng,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: InfoWindow(title: widget.placeDetail.name),
        ),
      );

      for (final stop in selectedStops) {
        markers.add(
          Marker(
            markerId: MarkerId('stop_${stop.id}'),
            position: LatLng(stop.lat, stop.lng),
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          ),
        );
      }
    }

    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // Map Background
          GoogleMap(
            initialCameraPosition: CameraPosition(target: destLatLng, zoom: 13),
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            markers: markers,
            polylines: polylines,
            style: journey != null ? MapStyles.dark : MapStyles.silver,
            onMapCreated: (controller) {
              _mapController = controller;
              if (journey != null && journey.routePoints.isNotEmpty && !_hasFitBounds) {
                _hasFitBounds = true;
                _fitBounds(journey);
              }
            },
            circles: journey != null ? {} : {
              Circle(
                circleId: const CircleId('radius'),
                center: destLatLng,
                radius: stopsState.radiusKm * 1000.0,
                fillColor: Colors.black.withValues(alpha: 0.05),
                strokeColor: Colors.black.withValues(alpha: 0.2),
                strokeWidth: 1,
              ),
            },
          ),

          // ── DYNAMIC SELECTED STOPS TIMELINE (RIGHT SIDE) ─────────────────────────
          if (stopsState.stops.any((s) => s.isSelected))
            Positioned(
            top: MediaQuery.of(context).padding.top + 80,
            bottom: _isSheetCollapsed ? 180 : 450,
            right: 16,
            child: SizedBox(
              width: 40,
              child: Column(
                children: [
                  // Final Destination (The journey's end)
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: const Color.fromARGB(255, 0, 0, 0),
                          width: 2.5),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 6,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.location_on,
                        color: Color.fromARGB(255, 0, 0, 0), size: 20),
                  ),

                  // Dynamic list of selected stops + lines
                  if (stopsState.stops.any((s) => s.isSelected)) ...[
                    // Pre-reversed selected stops
                    ...stopsState.stops
                        .where((s) => s.isSelected)
                        .toList()
                        .reversed
                        .map((stop) {
                      return Expanded(
                        child: Column(
                          children: [
                            // Connecting Line (Dynamic Height)
                            Expanded(
                              child: Center(
                                child: Container(
                                  width: 2,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                            // Stop Icon
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.black, width: 2),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black12,
                                    blurRadius: 4,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(stop.type.icon,
                                  color: Colors.black, size: 18),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),

          // ── FLOATING CONTROLS (Top Overlay) ─────────────────────────
          SafeArea(
            child: Stack(
              children: [
                // Back Button (Always Visible)
                Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                                color: Colors.black12,
                                blurRadius: 8,
                                offset: Offset(0, 2)),
                          ],
                        ),
                        child: const Icon(Icons.arrow_back, color: Colors.black, size: 24),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Positioned(
            right: 16,
            bottom: journey != null
                ? (_isSheetCollapsed ? 110 : 250)
                : (_isSheetCollapsed ? 110 : 380),
            child: GestureDetector(
              onTap: _showStopsDialog,
              child: Container(
                width: 50,
                height: 50,
                decoration: const BoxDecoration(
                  color: Colors.black,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black26,
                        blurRadius: 10,
                        offset: Offset(0, 4)),
                  ],
                ),
                child: const Icon(Icons.pin_drop_rounded,
                    color: Colors.white, size: 24),
              ),
            ),
          ),

          // Unified Bottom Sheet (Selection OR Tracking)
          Align(
            alignment: Alignment.bottomCenter,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black12,
                      blurRadius: 20,
                      offset: Offset(0, -5)),
                ],
              ),
              padding: EdgeInsets.fromLTRB(
                24, 
                12, 
                24, 
                journey != null ? 36 : (_isSheetCollapsed ? 30 : 32)
              ),
              child: journey != null 
                ? _buildTrackingPanel(journey)
                : _buildSelectionPanel(stopsState),
            ),
          ),
        ],
      ),
    );
  }

  void _fitBounds(Journey journey) {
    if (_mapController == null || journey.currentPosition == null) return;

    final bounds = LatLngBounds(
      southwest: LatLng(
        journey.currentPosition!.latitude < journey.destination.latitude
            ? journey.currentPosition!.latitude
            : journey.destination.latitude,
        journey.currentPosition!.longitude < journey.destination.longitude
            ? journey.currentPosition!.longitude
            : journey.destination.longitude,
      ),
      northeast: LatLng(
        journey.currentPosition!.latitude > journey.destination.latitude
            ? journey.currentPosition!.latitude
            : journey.destination.latitude,
        journey.currentPosition!.longitude > journey.destination.longitude
            ? journey.currentPosition!.longitude
            : journey.destination.longitude,
      ),
    );

    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 80),
    );
  }

  Widget _buildSelectionPanel(NearbyStopsState stopsState) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Handle
        GestureDetector(
          onTap: () => setState(() => _isSheetCollapsed = !_isSheetCollapsed),
          behavior: HitTestBehavior.opaque,
          child: Center(
            child: Container(
              width: 48,
              height: 5,
              margin: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        if (_isSheetCollapsed)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(
                widget.placeDetail.name,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                  letterSpacing: -0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        if (!_isSheetCollapsed) ...[
          // Destination Name
          Text(
            widget.placeDetail.name,
            style: GoogleFonts.inter(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: Colors.black,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 6),

          // Expandable Address
          GestureDetector(
            onTap: () => setState(() => _isAddressExpanded = !_isAddressExpanded),
            child: Text(
              widget.placeDetail.address,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
                height: 1.4,
              ),
              maxLines: _isAddressExpanded ? 10 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 8),

          // Distance
          Text(
            _distanceAway,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.black45,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 24),

          // Buffer Selection
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...[5, 10, 15].map((mins) {
                  final isSelected = _selectedBuffer == mins && !_isCustomSelected;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _selectedBuffer = mins;
                      _isCustomSelected = false;
                    }),
                    child: Container(
                      margin: const EdgeInsets.only(right: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      decoration: BoxDecoration(
                        color: isSelected ? Colors.black : Colors.white,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: isSelected ? Colors.black : Colors.black12,
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        '$mins min',
                        style: TextStyle(
                          color: isSelected ? Colors.white : Colors.black,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  );
                }),
                GestureDetector(
                  onTap: _showCustomTimerDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    decoration: BoxDecoration(
                      color: _isCustomSelected ? Colors.black : Colors.white,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: _isCustomSelected ? Colors.black : Colors.black12,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      _isCustomSelected ? '$_selectedBuffer min' : 'Custom',
                      style: TextStyle(
                        color: _isCustomSelected ? Colors.white : Colors.black,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),

          // Activate Button
          SizedBox(
            width: double.infinity,
            height: 60,
            child: ElevatedButton(
              onPressed: _isActivating ? null : _activateAlarm,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                elevation: 0,
              ),
              child: _isActivating
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text(
                      'ACTIVATE ALARM',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                      ),
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTrackingPanel(Journey journey) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Handle
        GestureDetector(
          onTap: () => setState(() => _isSheetCollapsed = !_isSheetCollapsed),
          behavior: HitTestBehavior.opaque,
          child: Center(
            child: Container(
              width: 48,
              height: 5,
              margin: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),

        if (_isSheetCollapsed)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(
                'Tracking to ${journey.destinationName}',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.black,
                  letterSpacing: -0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),

        if (!_isSheetCollapsed) ...[
          // Destination Name (Match Selection Style)
          Text(
            journey.destinationName,
            style: GoogleFonts.inter(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: Colors.black,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 6),

          // ETA Subtext (In place of Address)
          Text(
            'Arriving in ${journey.etaDisplay}',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),

          // Stats Subtext (In place of distance)
          Text(
            '${journey.distanceDisplay} left • ${journey.speedKmh.toInt()} km/h • ${journey.bufferMinutes}m buffer',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.black45,
              letterSpacing: -0.2,
            ),
          ),
          
          const SizedBox(height: 24),

          // Action Buttons
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: ElevatedButton(
                    onPressed: () => ref.read(journeyProvider.notifier).testAlarm(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      side: const BorderSide(color: Colors.black12, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                    ),
                    child: const Text(
                      'TEST ALARM',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 60,
                  child: ElevatedButton(
                    onPressed: () async {
                      final confirmed = await _showStopConfirmation();
                      if (confirmed == true) {
                        await ref.read(journeyProvider.notifier).cancelJourney();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                    ),
                    child: const Text(
                      'STOP JOURNEY',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<bool?> _showStopConfirmation() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Stop Journey?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: const Text('This will stop tracking and cancel the alarm.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Going', style: TextStyle(color: Colors.black54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
  }
}

/// Premium popup for discovering and selecting intermediate stops.
class _StopsDiscoverySheet extends ConsumerStatefulWidget {
  const _StopsDiscoverySheet({
    required this.placeDetail,
  });

  final PlaceDetail placeDetail;

  @override
  ConsumerState<_StopsDiscoverySheet> createState() =>
      _StopsDiscoverySheetState();
}

class _StopsDiscoverySheetState extends ConsumerState<_StopsDiscoverySheet> {
  bool _showingSummary = false;
  bool _isSimulating = false;
  String? _simStatus;

  /// FAANG-level Journey Simulation Engine
  /// Mimics real-world movement and triggers appropriate alerts.
  Future<void> _simulateJourney(List<NearbyStop> selectedStops) async {
    if (_isSimulating) return;

    setState(() {
      _isSimulating = true;
      _simStatus = 'Initializing simulation...';
    });

    final notifier = ref.read(nearbyStopsProvider.notifier);
    final alarmService = AlarmService();
    await alarmService.initialize();

    // 1. Reset any previous test results
    notifier.resetReached();
    await Future.delayed(const Duration(seconds: 1));

    try {
      // 2. Iterate through intermediate stops
      for (int i = 0; i < selectedStops.length; i++) {
        final stop = selectedStops[i];
        final stopNum = i + 1;

        setState(() => _simStatus = 'Moving towards Stop $stopNum: ${stop.name}');
        
        // Simulating travel time
        await Future.delayed(const Duration(seconds: 3));

        // Mark as reached (Marker turns Cyan on map)
        notifier.markReached(stop.id);

        if (stopNum <= 3) {
          // Rule: First 3 stops are silent push notifications
          setState(() => _simStatus = 'Sent notification for ${stop.name}');
          await alarmService.sendStopNotification(stop.name);
        } else {
          // Rule: 4th stop onwards triggers full critical alarm
          setState(() => _simStatus = '⚠️ CRITICAL ALARM: ${stop.name}');
          await alarmService.triggerAlarm(
            destination: stop.name,
            etaMinutes: 1,
          );
          
          // Hold alarm for 4 seconds so user can see it
          await Future.delayed(const Duration(seconds: 4));
          await alarmService.stopAlarm();
        }
        
        await Future.delayed(const Duration(milliseconds: 500));
      }

      // 3. Final Destination Simulation
      setState(() => _simStatus = 'Final stretch: ${widget.placeDetail.name}');
      await Future.delayed(const Duration(seconds: 3));
      
      setState(() => _simStatus = '🔔 ARRIVED AT DESTINATION');
      await alarmService.triggerAlarm(
        destination: widget.placeDetail.name,
        etaMinutes: 0,
      );
      
      // Auto-stop alarm after 5 seconds for convenience
      await Future.delayed(const Duration(seconds: 5));
      await alarmService.stopAlarm();

    } catch (e) {
      setState(() => _simStatus = 'Simulation Error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSimulating = false;
          _simStatus = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final stopsState = ref.watch(nearbyStopsProvider);
    final selectedStops = stopsState.stops.where((s) => s.isSelected).toList();

    // Decide which view to show: 
    // Show summary only if specifically requested and we have selections
    final showSelectedList = _showingSummary && selectedStops.isNotEmpty;

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.5,
      maxChildSize: 0.9,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 20,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          child: Column(
            children: [
              // ── FIXED PREMIUM HEADER ──────────────────────────────────────
              Container(
                padding: const EdgeInsets.fromLTRB(24, 12, 16, 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(32)),
                  border: Border(
                      bottom: BorderSide(
                          color: Colors.black.withValues(alpha: 0.05))),
                ),
                child: Column(
                  children: [
                    // Handle
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 20),
                      decoration: BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            showSelectedList
                                ? 'Selected Checkpoints'
                                : 'Nearby Stops',
                            style: GoogleFonts.inter(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                        // FIXED DONE/CONFIRM BUTTON LOGIC
                        ElevatedButton(
                          onPressed: (!showSelectedList && selectedStops.isEmpty)
                              ? null
                              : () {
                                  if (showSelectedList) {
                                    Navigator.pop(context);
                                  } else {
                                    setState(() => _showingSummary = true);
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.black,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: Colors.black12,
                            disabledForegroundColor: Colors.black38,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24)),
                          ),
                          child: Text(
                            showSelectedList ? 'DONE' : 'CONFIRM',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                letterSpacing: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── SCROLLABLE DISCOVERY BODY ──────────────────────────────────
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        showSelectedList
                            ? '${selectedStops.length} locations selected for tracking'
                            : 'Discover points of interest near ${widget.placeDetail.name}',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          color: Colors.black45,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (showSelectedList) ...[
                        const SizedBox(height: 24),
                        // Selected Stops List
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: selectedStops.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 32, color: Colors.black12),
                          itemBuilder: (context, index) {
                            final stop = selectedStops[index];
                            return ListTile(
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(stop.type.icon,
                                    color: Colors.black, size: 24),
                              ),
                              title: Text(
                                stop.name,
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${stop.type.label} • ${stop.distanceLabel} away',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: Colors.black45),
                                ),
                              ),
                              trailing: IconButton(
                                onPressed: () => ref
                                    .read(nearbyStopsProvider.notifier)
                                    .toggleSelection(stop.id),
                                icon: const Icon(Icons.remove_circle,
                                    color: Colors.redAccent, size: 28),
                              ),
                              contentPadding: EdgeInsets.zero,
                            );
                          },
                        ),
                        // ── SIMULATION & ADD STOPS CONTROLS ──────────────────────────────
                        if (_isSimulating)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            margin: const EdgeInsets.only(bottom: 24),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.black12),
                            ),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor:
                                        AlwaysStoppedAnimation(Colors.black),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Text(
                                    _simStatus ?? 'Simulating...',
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: Colors.black87,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        Row(
                          children: [
                            // TEST SIMULATION BUTTON
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isSimulating
                                    ? null
                                    : () => _simulateJourney(selectedStops),
                                icon: const Icon(Icons.play_circle_outline,
                                    size: 20),
                                label: const Text('TEST SIM'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.black,
                                  side: const BorderSide(
                                      color: Colors.black, width: 2),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 18),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            // ADD STOPS BUTTON
                            Expanded(
                              flex: 2,
                              child: OutlinedButton.icon(
                                onPressed: _isSimulating
                                    ? null
                                    : () => setState(() {
                                          _showingSummary = false;
                                        }),
                                icon: const Icon(Icons.add, size: 20),
                                label: const Text('ADD PLACES'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.black,
                                  side: const BorderSide(
                                      color: Colors.black, width: 2),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 18),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        const SizedBox(height: 32),
                        // Radius Selection Controls
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Search Radius',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${stopsState.radiusKm} km',
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            IconButton(
                              onPressed: () {
                                final newVal =
                                    (stopsState.radiusKm - 1).clamp(1, 50);
                                ref
                                    .read(nearbyStopsProvider.notifier)
                                    .setRadius(newVal);
                              },
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: Colors.black, size: 28),
                            ),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: Colors.black,
                                  inactiveTrackColor: Colors.black12,
                                  thumbColor: Colors.black,
                                  overlayColor: Colors.black.withValues(alpha: 0.1),
                                  trackHeight: 2,
                                  thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 10),
                                ),
                                child: Slider(
                                  value: stopsState.radiusKm.toDouble(),
                                  min: 1,
                                  max: 50,
                                  onChanged: (val) {
                                    ref
                                        .read(nearbyStopsProvider.notifier)
                                        .setRadius(val.toInt());
                                  },
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                final newVal =
                                    (stopsState.radiusKm + 1).clamp(1, 50);
                                ref
                                    .read(nearbyStopsProvider.notifier)
                                    .setRadius(newVal);
                              },
                              icon: const Icon(Icons.add_circle_outline,
                                  color: Colors.black, size: 28),
                            ),
                          ],
                        ),

                        const SizedBox(height: 24),

                        // Discover Action Button
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: () {
                              ref.read(nearbyStopsProvider.notifier).fetchStops(
                                    lat: widget.placeDetail.latitude,
                                    lng: widget.placeDetail.longitude,
                                    radiusKm: stopsState.radiusKm,
                                  );
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.black,
                              backgroundColor:
                                  Colors.black.withValues(alpha: 0.01),
                              side: const BorderSide(
                                  color: Colors.black, width: 2.5),
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                            child: stopsState.isLoading
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 3,
                                      valueColor:
                                          AlwaysStoppedAnimation(Colors.black),
                                    ),
                                  )
                                : const Text(
                                    'SEARCH PLACES',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.0,
                                        fontSize: 16),
                                  ),
                          ),
                        ),

                        const SizedBox(height: 40),

                        // Discovery Results View
                        stopsState.error != null
                            ? Center(
                                child: Text(stopsState.error!,
                                    style: const TextStyle(
                                        color: Colors.redAccent,
                                        fontWeight: FontWeight.bold)))
                            : stopsState.stops.isEmpty
                                ? const Center(
                                    child: Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 40),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.map_outlined,
                                              size: 64, color: Colors.black12),
                                          SizedBox(height: 20),
                                          Text(
                                            'Discover nearby stops and markers\nwithin your selected radius.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                color: Colors.black38,
                                                fontSize: 14,
                                                height: 1.6),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: stopsState.stops.length,
                                    separatorBuilder: (_, __) => const Divider(
                                        height: 32, color: Colors.black12),
                                    itemBuilder: (context, index) {
                                      final stop = stopsState.stops[index];
                                      return CheckboxListTile(
                                        value: stop.isSelected,
                                        onChanged: (_) => ref
                                            .read(nearbyStopsProvider.notifier)
                                            .toggleSelection(stop.id),
                                        activeColor: Colors.black,
                                        secondary: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.04),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          child: Icon(stop.type.icon,
                                              color: Colors.black, size: 24),
                                        ),
                                        checkboxShape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(6)),
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          stop.name,
                                          style: GoogleFonts.inter(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 16,
                                              height: 1.2),
                                        ),
                                        subtitle: Padding(
                                          padding:
                                              const EdgeInsets.only(top: 4),
                                          child: Text(
                                            '${stop.type.label} • ${stop.distanceLabel} away',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w500,
                                                color: Colors.black45),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
