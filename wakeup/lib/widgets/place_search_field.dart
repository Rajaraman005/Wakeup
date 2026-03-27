/// PlaceSearchField — Google Places autocomplete text field.
/// Uses two OverlayEntries (barrier + dropdown) for rock-solid behavior.
/// Production-grade overlay lifecycle: survives navigation, re-focus, and rapid typing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakeup/models/place.dart';
import 'package:wakeup/providers/places_provider.dart';
import 'package:wakeup/providers/recent_searches_provider.dart';

class PlaceSearchField extends ConsumerStatefulWidget {
  const PlaceSearchField({
    super.key,
    required this.onPlaceSelected,
  });

  final void Function(PlaceSearchResult place) onPlaceSelected;

  @override
  ConsumerState<PlaceSearchField> createState() => _PlaceSearchFieldState();
}

class _PlaceSearchFieldState extends ConsumerState<PlaceSearchField>
    with RouteAware {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final LayerLink _layerLink = LayerLink();

  OverlayEntry? _barrierEntry;
  OverlayEntry? _dropdownEntry;
  PlaceSearchResult? _pendingPlace;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _dismiss();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ── Focus Lifecycle ─────────────────────────────────────────────

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      _showDropdown();
    } else {
      _dismiss();
    }
  }

  /// Called when the user navigates back to HomeScreen.
  /// Clears stale text and resets state so the field is fresh.
  void _resetField() {
    _controller.clear();
    _pendingPlace = null;
    ref.read(placeSearchProvider.notifier).clear();
  }

  // ── Overlay Show / Hide ─────────────────────────────────────────

  void _dismiss() {
    _dropdownEntry?.remove();
    _dropdownEntry?.dispose();
    _dropdownEntry = null;

    _barrierEntry?.remove();
    _barrierEntry?.dispose();
    _barrierEntry = null;
  }

  void _showDropdown() {
    if (_dropdownEntry != null) {
      _dropdownEntry!.markNeedsBuild();
      return;
    }

    final renderBox = context.findRenderObject() as RenderBox;
    final width = renderBox.size.width;

    // 1) Full-screen transparent barrier — catches all taps outside
    _barrierEntry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _dismiss();
            _focusNode.unfocus();
          },
          child: const ColoredBox(color: Colors.transparent),
        ),
      ),
    );

    // 2) Reactive dropdown via Consumer — always shows latest data
    _dropdownEntry = OverlayEntry(
      builder: (_) {
        return Consumer(builder: (context, ref, child) {
          final query = _controller.text;
          final searchResults = ref.watch(placeSearchProvider);
          final recentSearches = ref.watch(recentSearchesProvider);

          final isSearching = query.length >= 2;
          final displayList = isSearching ? searchResults : recentSearches;

          // When searching and no results yet (API loading), show nothing
          if (displayList.isEmpty && isSearching) {
            return const SizedBox.shrink();
          }

          // When not searching and no recent searches, show empty state
          if (displayList.isEmpty && !isSearching) {
            return Positioned(
              width: width,
              child: CompositedTransformFollower(
                link: _layerLink,
                targetAnchor: Alignment.bottomLeft,
                followerAnchor: Alignment.topLeft,
                showWhenUnlinked: false,
                offset: const Offset(0, 8),
                child: Material(
                  elevation: 0,
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.06),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'No recent searches',
                        style: TextStyle(
                          color: Colors.black.withValues(alpha: 0.4),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          // Normal list — either search results or recent searches
          return Positioned(
            width: width,
            child: CompositedTransformFollower(
              link: _layerLink,
              targetAnchor: Alignment.bottomLeft,
              followerAnchor: Alignment.topLeft,
              showWhenUnlinked: false,
              offset: const Offset(0, 8),
              child: Material(
                elevation: 0,
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 320),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.black.withValues(alpha: 0.06),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      shrinkWrap: true,
                      itemCount: displayList.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        indent: 68,
                        color: Colors.black.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (context, index) {
                        final place = displayList[index];
                        return _PlaceResultTile(
                          place: place,
                          isRecent: !isSearching,
                          onTap: () => _selectPlace(place),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        });
      },
    );

    final overlay = Overlay.of(context);
    overlay.insert(_barrierEntry!);
    overlay.insert(_dropdownEntry!);
  }

  // ── Selection Logic ─────────────────────────────────────────────

  void _selectPlace(PlaceSearchResult place) {
    _controller.text = place.mainText ?? place.description;
    _pendingPlace = place;

    _dismiss();
    _focusNode.unfocus();
    ref.read(placeSearchProvider.notifier).clear();

    // Auto-submit on tap (same as pressing Enter after selecting)
    _commitSelection(place);
  }

  /// Central commit point — saves to recent searches DB and navigates.
  void _commitSelection(PlaceSearchResult place) {
    ref.read(recentSearchesProvider.notifier).addSearch(place);
    widget.onPlaceSelected(place);

    // Reset the text field so it's clean when the user navigates back
    _resetField();
  }

  void _submitSelection() async {
    if (_pendingPlace != null) {
      final place = _pendingPlace!;
      _pendingPlace = null;
      _dismiss();
      _focusNode.unfocus();
      _commitSelection(place);
    } else {
      final query = _controller.text;
      if (query.length < 2) return;

      final notifier = ref.read(placeSearchProvider.notifier);
      final currentResults = ref.read(placeSearchProvider);

      if (currentResults.isNotEmpty) {
        final firstPlace = currentResults.first;
        _dismiss();
        _focusNode.unfocus();
        ref.read(placeSearchProvider.notifier).clear();
        _commitSelection(firstPlace);
      } else {
        await notifier.searchImmediate(query);
        final freshResults = ref.read(placeSearchProvider);
        if (freshResults.isNotEmpty) {
          final bestMatch = freshResults.first;
          _dismiss();
          _focusNode.unfocus();
          ref.read(placeSearchProvider.notifier).clear();
          _commitSelection(bestMatch);
        }
      }
    }
  }

  // ── Search Handler ──────────────────────────────────────────────

  void _onSearchChanged(String val) {
    _pendingPlace = null;
    if (val.length >= 2) {
      ref.read(placeSearchProvider.notifier).search(val);
    } else {
      ref.read(placeSearchProvider.notifier).clear();
    }

    // KEY FIX: If overlay was dismissed but user is typing, recreate it.
    // If it already exists, just rebuild it with latest data.
    if (_focusNode.hasFocus) {
      _showDropdown(); // creates if null, markNeedsBuild() if exists
    }
  }

  // ── Build ───────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: const Color(0xFFF3F3F5),
          borderRadius: BorderRadius.circular(25),
        ),
        child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          onChanged: _onSearchChanged,
          onSubmitted: (_) => _submitSelection(),
          cursorColor: Colors.black,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
          decoration: InputDecoration(
            hintText: 'Search destination',
            hintStyle: const TextStyle(
              color: Colors.black54,
              fontSize: 16,
              fontWeight: FontWeight.w400,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            suffixIcon: IconButton(
              icon: const Icon(
                Icons.search_rounded,
                color: Colors.black,
                size: 20,
              ),
              onPressed: _submitSelection,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    );
  }
}

// ── Result Tile ─────────────────────────────────────────────────────

class _PlaceResultTile extends StatelessWidget {
  const _PlaceResultTile({
    required this.place,
    required this.isRecent,
    required this.onTap,
  });

  final PlaceSearchResult place;
  final bool isRecent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: Color(0xFFF3F3F5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isRecent ? Icons.history_rounded : Icons.location_on_rounded,
                color: Colors.black87,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.mainText ?? place.description,
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (place.secondaryText != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      place.secondaryText!,
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Icon(
                  isRecent
                      ? Icons.north_west_rounded
                      : Icons.arrow_outward_rounded,
                  color: Colors.black38,
                  size: 18,
                ),
                if (place.distanceMeters != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${(place.distanceMeters! / 1000).toStringAsFixed(place.distanceMeters! >= 10000 ? 0 : 1)} km',
                    style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
