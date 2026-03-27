import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:wakeup/core/map_styles.dart';
import 'package:wakeup/models/place.dart';
import 'package:wakeup/providers/location_provider.dart';
import 'package:wakeup/providers/places_provider.dart';
import 'package:wakeup/widgets/place_search_field.dart';

class MapExploreScreen extends ConsumerStatefulWidget {
  const MapExploreScreen({super.key});

  @override
  ConsumerState<MapExploreScreen> createState() => _MapExploreScreenState();
}

class _MapExploreScreenState extends ConsumerState<MapExploreScreen> {
  GoogleMapController? _mapController;
  Marker? _searchMarker;

  @override
  void initState() {
    super.initState();
    // Start tracking if not already active
    Future.microtask(() async {
      final notifier = ref.read(locationProvider.notifier);
      final locState = ref.read(locationProvider);
      
      if (!locState.isTracking) {
        await notifier.startTracking();
      }
      
      // Explicitly fetch once to show initial position immediately
      await notifier.getCurrentLocation();
    });
  }

  Future<void> _handlePlaceSelected(PlaceSearchResult result) async {
    final detail = await ref.read(placeSearchProvider.notifier).getPlaceDetail(result.placeId);
    if (detail != null && mounted) {
      final latLng = LatLng(detail.latitude, detail.longitude);
      
      setState(() {
        _searchMarker = Marker(
          markerId: const MarkerId('search_result'),
          position: latLng,
          infoWindow: InfoWindow(title: detail.name, snippet: detail.address),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        );
      });

      if (_mapController != null) {
        _mapController!.animateCamera(
          CameraUpdate.newLatLngZoom(latLng, 16),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final locationState = ref.watch(locationProvider);
    final pos = locationState.currentLocation;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: pos != null 
                  ? LatLng(pos.latitude, pos.longitude) 
                  : const LatLng(12.9716, 77.5946), // Bangalore default
              zoom: 15,
            ),
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            style: MapStyles.silver,
            markers: {
              if (_searchMarker != null) _searchMarker!,
            },
            onMapCreated: (controller) {
              _mapController = controller;
              // If we already have a position and no search marker, move to it immediately
              if (pos != null && _searchMarker == null) {
                _mapController!.animateCamera(
                  CameraUpdate.newLatLng(LatLng(pos.latitude, pos.longitude)),
                );
              }
            },
          ),
          
          // Floating Search Bar (Now Functional)
          Positioned(
            top: 20,
            left: 20,
            right: 20,
            child: SafeArea(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(25),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 15,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: PlaceSearchField(
                  onPlaceSelected: _handlePlaceSelected,
                ),
              ),
            ),
          ),

          // My Location Button
          Positioned(
            bottom: 30,
            right: 20,
            child: GestureDetector(
// ... rest remains same
              onTap: () async {
                // Use current state or fetch fresh
                var targetPos = locationState.currentLocation;
                if (targetPos == null) {
                  // Show a subtle hint it's working
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Acquiring GPS location...'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                  targetPos = await ref.read(locationProvider.notifier).getCurrentLocation();
                }

                if (targetPos != null && _mapController != null) {
                  _mapController!.animateCamera(
                    CameraUpdate.newLatLng(LatLng(targetPos.latitude, targetPos.longitude)),
                    // Zoom in slightly for better "centering" feel
                  );
                }
              },
              child: Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: Colors.black,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 8,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.my_location, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
