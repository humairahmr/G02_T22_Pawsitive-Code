import 'shoot.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/ai/ai_quota.dart';
import '../../core/ai/gemini_day_finder.dart';
import '../../core/domain/ai_day_finder.dart';
import '../../core/domain/validators.dart';
import '../../core/router/app_router.dart' show authState;
import '../../core/state/studio_repository.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';
import '../admin/admin_working_hours_screen.dart';
import '../admin/models/studio_package.dart';
import 'customer_calendar.dart';
import 'models/my_booking.dart';

class CustomerBookingScreen extends StatefulWidget {
  const CustomerBookingScreen({
    super.key,
    this.initialSessionType,
    this.packageId,
    this.showMapTiles = true,
  });

  final String? initialSessionType;

  /// Set when the customer came from a package page in Explore.
  final String? packageId;

  /// Set to false in widget tests so the map does not request live OSM tiles.
  final bool showMapTiles;

  @override
  State<CustomerBookingScreen> createState() => _CustomerBookingScreenState();
}

class _CustomerBookingScreenState extends State<CustomerBookingScreen> {
  static const _sessionTypes = [
    'Maternity',
    'Wedding',
    'Pre-Wed',
    'Convocation',
  ];
  static const _locations = ['Outdoor', 'Indoor'];
  static const _times = ['Morning', 'Afternoon', 'Golden Hour', 'Evening'];

  late String _sessionType;
  String? _activePackageId;
  String _location = 'Outdoor';
  String _timeOfDay = 'Morning';
  DateTime? _selectedDate;
  int? _selectedMinutes;
  DateTime? _maternityDueDate;
  String _locationName = '';
  final _locationController = TextEditingController();
  final _mapController = MapController();
  LatLng _pin = const LatLng(1.5533, 110.3592);
  List<_MapSearchResult> _locationResults = [];
  bool _searchingLocation = false;
  bool _resolvingPin = false;
  String? _locationError;
  Timer? _pinLookupDebounce;
  Future<void> _geocodeQueue = Future<void>.value();
  DateTime? _lastGeocodeRequestAt;

  late final AiDayFinderService _dayFinder = DeterministicAiDayFinder(
    scheduleRepository: studioRepository,
    bookingRepository: studioRepository,
  );
  late final GeminiDayFinder _gemini = GeminiDayFinder(
    fallback: _dayFinder,
    quota: aiQuotaFor(authState.uid)?.tryUse,
  );
  final _wishController = TextEditingController();
  bool _askingGemini = false;
  DayFinderResult? _geminiResult;
  String? _geminiResultKey;

  /// Gemini's picks only apply to the choices they were asked for.
  String get _finderKey =>
      '$_sessionType|$_maternityDueDate|${_locationName.trim()}|${_wishController.text.trim()}';

  StudioPackage? get _activePackage => _activePackageId == null
      ? null
      : studioRepository.packages.byId(_activePackageId!);

  /// How long the chosen package's session lasts (1 hour if none is chosen).
  Duration get _packageDuration =>
      Duration(minutes: ((_activePackage?.durationHours ?? 1) * 60).round());

  Future<void> _askGemini() async {
    if (_askingGemini) return;
    FocusScope.of(context).unfocus();
    final key = _finderKey;
    setState(() => _askingGemini = true);
    final bookingsContext = [
      for (final b in studioRepository.customerBookings.bookings)
        if (studioRepository.bookings.byRef(b.ref)?.releasesSlot != true)
          '${dayLabel(b.when)} ${timeLabel(b.when)} (${b.location})',
    ];
    final selected = _activePackage;
    final packagesContext = [
      if (selected != null)
        'Selected: ${selected.customerTitle} '
            '(${formatHours(selected.durationHours)} hrs, needs that long free)',
      for (final p in studioRepository.visiblePackages)
        '${p.customerTitle} (${p.category.label}, ${formatHours(p.durationHours)} hrs)',
    ];
    const rulesContext = [
      'Exclude blocked dates and already-booked slots.',
      'Prioritize dates sharing a town with an existing shoot as Same-town day.',
      'Maternity shoots are best between weeks 28 and 34 of pregnancy.',
    ];
    final result = await _gemini.suggest(
      sessionType: _sessionType,
      timeOfDay: _timeOfDay,
      fromDate: DateTime.now(),
      wish: _wishController.text,
      maternityDueDate: _maternityDueDate,
      location: _locationName.trim(),
      duration: _packageDuration,
      bookingsContext: bookingsContext,
      packagesContext: packagesContext,
      rulesContext: rulesContext,
    );
    if (!mounted) return;
    setState(() {
      _askingGemini = false;
      _geminiResult = result;
      _geminiResultKey = key;
    });
  }

  @override
  void initState() {
    super.initState();
    _sessionType = _resolveSessionType(widget.initialSessionType);
    _activePackageId = widget.packageId;
  }

  @override
  void didUpdateWidget(covariant CustomerBookingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSessionType != oldWidget.initialSessionType ||
        widget.packageId != oldWidget.packageId) {
      _sessionType = _resolveSessionType(widget.initialSessionType);
      _activePackageId = widget.packageId;
    }
  }

  String _resolveSessionType(String? raw) {
    if (raw == null) return _sessionTypes.first;
    final shoot = Shoot.fromLabel(raw);
    if (shoot == Shoot.preWedding) return 'Pre-Wed';
    return shoot?.title ?? raw;
  }

  @override
  void dispose() {
    _locationController.dispose();
    _wishController.dispose();
    _mapController.dispose();
    _pinLookupDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 650;
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const ScreenHeader(
                  title: 'Booking',
                  fallbackLocation: '/customer/home',
                ),
                const SizedBox(height: 24),
                _BookingStep(
                  number: 1,
                  title: 'Type of photoshoot',
                  compact: compact,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final type in _sessionTypes)
                        _BookingChoiceChip(
                          label: type == 'Pre-Wed' ? 'Pre-wedding' : type,
                          selected: _sessionType == type,
                          onSelected: () => setState(() {
                            if (_sessionType != type) {
                              _sessionType = type;
                              _activePackageId = null;
                            }
                          }),
                        ),
                      for (final service in [
                        Shoot.registration,
                        Shoot.engagement,
                        Shoot.portrait,
                        Shoot.family,
                        Shoot.event,
                      ])
                        _BookingChoiceChip(
                          label: service.title,
                          selected: _sessionType == service.title,
                          onSelected: () => showShoot(context, service),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _BookingStep(
                  number: 2,
                  title: 'What kind of location do you prefer?',
                  compact: compact,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Setting',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final location in _locations)
                            _BookingChoiceChip(
                              label: location,
                              selected: _location == location,
                              onSelected: () =>
                                  setState(() => _location = location),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Time of day',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final time in _times)
                            _BookingChoiceChip(
                              label: time,
                              selected: _timeOfDay == time,
                              onSelected: () => setState(() {
                                _timeOfDay = time;
                                _selectedMinutes = null;
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _buildAiFinder(context),
                const SizedBox(height: 18),
                _BookingStep(
                  number: 3,
                  title: 'Where do you want to shoot?',
                  compact: compact,
                  fullWidthChild: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Location name', style: theme.textTheme.bodyMedium),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _locationController,
                              style: const TextStyle(color: Colors.white),
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _searchSarawakLocations(),
                              onChanged: (_) {
                                // Drop a previous selection once, then avoid
                                // rebuilding the full map and AI card for each
                                // character typed into the search field.
                                if (_locationName.isNotEmpty ||
                                    _locationError != null) {
                                  setState(() {
                                    _locationError = null;
                                    _locationName = '';
                                  });
                                }
                              },
                              decoration: InputDecoration(
                                hintText: 'Search address, building or place in Sarawak',
                                hintStyle: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                                filled: true,
                                fillColor: const Color(0xFF1B1B1B),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Colors.white70,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Colors.white70,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            tooltip: 'Search Sarawak',
                            constraints: const BoxConstraints(
                              minWidth: 49,
                              minHeight: 49,
                            ),
                            onPressed: _searchingLocation
                                ? null
                                : _searchSarawakLocations,
                            icon: _searchingLocation
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.search),
                          ),
                        ],
                      ),
                      if (_locationResults.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF34312C),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              for (final result in _locationResults)
                                ListTile(
                                  dense: true,
                                  leading: const Icon(
                                    Icons.place_outlined,
                                    color: DesignTokens.studioYellow,
                                  ),
                                  title: Text(
                                    result.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                  subtitle: Text(
                                    result.displayName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 12,
                                    ),
                                  ),
                                  onTap: () => _selectSearchResult(result),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (_locationError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _locationError!,
                            style: const TextStyle(
                              color: Colors.orangeAccent,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      _SarawakMap(
                        controller: _mapController,
                        pin: _pin,
                        resolvingPin: _resolvingPin,
                        compact: compact,
                        showTiles: widget.showMapTiles,
                        onPinMoved: _movePin,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _locationName.isEmpty
                            ? 'Tap the map to place your pin, or search for a specific address.'
                            : 'Pinned: ${_pin.latitude.toStringAsFixed(5)}, ${_pin.longitude.toStringAsFixed(5)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                ListenableBuilder(
                  listenable: Listenable.merge([
                    studioRepository,
                    WorkingHoursStore.instance,
                  ]),
                  builder: (context, _) {
                    final candidateMinutes = _candidateMinutesFor(
                      _selectedDate,
                      _timeOfDay,
                    );
                    final activeMinutes = _effectiveSelectedMinutes;
                    return LayoutBuilder(
                      builder: (context, calendarConstraints) {
                        final calendar = CustomerCalendar(
                          initialDate: _selectedDate,
                          showAvailabilityLegend: true,
                          disablePastDates: true,
                          enforceLeadTime: true,
                          onDateSelected: _selectDate,
                        );
                        final timePicker = _TimeSlotPicker(
                          slotMinutes: candidateMinutes,
                          periodName: _timeOfDay,
                          selectedMinutes: activeMinutes,
                          hasSelectedDate: _selectedDate != null,
                          isAvailable: _isTimeAvailable,
                          onSelected: (minutes) =>
                              setState(() => _selectedMinutes = minutes),
                        );
                        if (calendarConstraints.maxWidth < 900) {
                          return Column(
                            children: [
                              calendar,
                              const SizedBox(height: 16),
                              timePicker,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: calendar),
                            const SizedBox(width: 16),
                            SizedBox(width: 300, child: timePicker),
                          ],
                        );
                      },
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: Listenable.merge([
          studioRepository,
          WorkingHoursStore.instance,
        ]),
        builder: (context, _) {
          final validMinutes = _effectiveSelectedMinutes;
          return _BookingConfirmationBar(
            selectedDate: _selectedDate,
            onConfirm: () => _confirmBooking(context),
            canConfirm:
                _selectedDate != null &&
                validMinutes != null &&
                _locationName.trim().isNotEmpty,
            hasLocation: _locationName.trim().isNotEmpty,
            selectedMinutes: validMinutes,
          );
        },
      ),
    );
  }

  Widget _buildAiFinder(BuildContext context) => ListenableBuilder(
    listenable: studioRepository,
    builder: (context, _) {
      final open = _dayFinder.suggestDays(
        sessionType: _sessionType,
        timeOfDay: _timeOfDay,
        fromDate: DateTime.now(),
        maternityDueDate: _maternityDueDate,
        location: _locationName.trim(),
        duration: _packageDuration,
      );
      final ai = _geminiResultKey == _finderKey ? _geminiResult : null;
      final suggestions = ai == null ? open.take(3).toList() : ai.days;
      return _AiDayFinderCard(
        sessionType: _sessionType,
        timeOfDay: _timeOfDay,
        suggestions: suggestions,
        selectedDate: _selectedDate,
        wishController: _wishController,
        asking: _askingGemini,
        onAsk: _askGemini,
        fromGemini: ai?.usedGemini ?? false,
        notice: ai?.notice,
        maternityDueDate: _maternityDueDate,
        onPickDueDate: _sessionType == 'Maternity'
            ? () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: context,
                  initialDate:
                      _maternityDueDate ?? now.add(const Duration(days: 90)),
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 300)),
                );
                if (picked != null && mounted) {
                  setState(() => _maternityDueDate = picked);
                }
              }
            : null,
        onClearDueDate: _maternityDueDate == null
            ? null
            : () => setState(() => _maternityDueDate = null),
        onSuggestionSelected: _selectSuggestedDay,
      );
    },
  );

  List<int> _candidateMinutesFor(DateTime? date, String timeOfDay) {
    if (date == null) {
      return switch (timeOfDay) {
        'Morning' => const [540, 600, 660],
        'Afternoon' => const [720, 780, 840, 900],
        'Golden Hour' => const [960, 1020],
        _ => const [1080, 1140, 1200],
      };
    }
    final duration = _sessionDuration;
    if (duration == null) return const [];
    return WorkingHoursStore.instance
        .openSlotMinutes(date, durationMinutes: duration.inMinutes)
        .where((m) => _periodForMinutes(m) == timeOfDay)
        .toList();
  }

  Duration? get _sessionDuration {
    final options = Shoot.fromLabel(_sessionType)?.packages ?? const [];
    // Before a package is selected, offer times that fit at least one option.
    Duration? shortest;
    for (final package in options) {
      if (_activePackageId != null && package.id != _activePackageId) continue;
      final duration = package.bookingDuration;
      if (shortest == null || duration < shortest) shortest = duration;
    }
    return shortest;
  }

  String _periodForMinutes(int minutes) {
    if (minutes < 720) return 'Morning';
    if (minutes < 960) return 'Afternoon';
    if (minutes < 1080) return 'Golden Hour';
    return 'Evening';
  }

  int? get _effectiveSelectedMinutes {
    final m = _selectedMinutes;
    final date = _selectedDate;
    if (m == null || date == null) return null;
    final candidates = _candidateMinutesFor(date, _timeOfDay);
    if (!candidates.contains(m) || !_isSlotAvailableOn(date, m)) return null;
    return m;
  }

  bool _isSlotAvailableOn(DateTime date, int minutes) {
    final duration = _sessionDuration;
    if (duration == null) return false;
    final when = DateTime(
      date.year,
      date.month,
      date.day,
      minutes ~/ 60,
      minutes % 60,
    );
    return studioRepository.isSlotAvailable(
      when,
      timeLabel(when),
      duration: duration,
    );
  }

  bool _isTimeAvailable(int minutes) {
    final date = _selectedDate;
    return date == null || _isSlotAvailableOn(date, minutes);
  }

  Future<void> _showLeadTimePopup(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Booking date unavailable'),
        content: const Text(StudioValidators.bookingLeadTimeMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Okay'),
          ),
        ],
      ),
    );
  }

  void _selectDate(DateTime date) {
    if (StudioValidators.isBookingDateTooSoon(date)) {
      unawaited(_showLeadTimePopup(context));
      return;
    }
    final dateError = StudioValidators.validateBookingDate(date);
    if (dateError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(dateError)));
      return;
    }
    setState(() {
      _selectedDate = date;
      if (_selectedMinutes != null &&
          (!_candidateMinutesFor(date, _timeOfDay).contains(_selectedMinutes) ||
              !_isSlotAvailableOn(date, _selectedMinutes!))) {
        _selectedMinutes = null;
      }
    });
  }

  void _selectSuggestedDay(SuggestedDay suggestion) {
    if (StudioValidators.isBookingDateTooSoon(suggestion.date)) {
      unawaited(_showLeadTimePopup(context));
      return;
    }
    final dateError = StudioValidators.validateBookingDate(suggestion.date);
    if (dateError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(dateError)));
      return;
    }
    final minutes = switch (suggestion.recommendedTime) {
      '2:00 PM' => 14 * 60,
      '5:00 PM' => 17 * 60,
      '7:00 PM' => 19 * 60,
      _ => 9 * 60,
    };
    final period = _periodForMinutes(minutes);
    final candidates = _candidateMinutesFor(suggestion.date, period);
    setState(() {
      _selectedDate = suggestion.date;
      _timeOfDay = period;
      _selectedMinutes =
          candidates.contains(minutes) &&
              _isSlotAvailableOn(suggestion.date, minutes)
          ? minutes
          : null;
    });
  }

  Future<void> _confirmBooking(BuildContext context) async {
    final date = _selectedDate;
    if (date == null) return;
    final selectedMinutes = _effectiveSelectedMinutes;
    if (selectedMinutes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a time slot to continue.')),
      );
      return;
    }
    if (_locationName.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choose or enter a location in Sarawak first.'),
        ),
      );
      return;
    }

    if (StudioValidators.isBookingDateTooSoon(date)) {
      await _showLeadTimePopup(context);
      return;
    }
    final dateError = StudioValidators.validateBookingDate(date);
    if (dateError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(dateError)));
      return;
    }

    final when = DateTime(
      date.year,
      date.month,
      date.day,
      selectedMinutes ~/ 60,
      selectedMinutes % 60,
    );
    if (!_isSlotAvailableOn(date, selectedMinutes)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'That time was just taken. Please pick another available date.',
          ),
        ),
      );
      return;
    }

    final service = Shoot.fromLabel(_sessionType);
    if (service == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose an available photoshoot type.')),
      );
      return;
    }
    final options = service.packages;
    final packageId =
        _activePackageId ?? (options.length == 1 ? options.single.id : null);
    if (!options.any((p) => p.id == packageId)) {
      await showShoot(context, service);
      return;
    }
    final uri = Uri(
      path: '/customer/checkout/summary',
      queryParameters: {
        'date': when.toIso8601String(),
        'category': _sessionType,
        'style': '$_location · $_timeOfDay',
        'location': _locationName,
        'latitude': _pin.latitude.toString(),
        'longitude': _pin.longitude.toString(),
        'package': ?packageId,
      },
    );
    final alternative = await context.push<DateTime>(uri.toString());
    if (mounted && alternative != null) {
      _selectDate(DateUtils.dateOnly(alternative));
    }
  }

  Future<void> _searchSarawakLocations() async {
    final query = _locationController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searchingLocation = true;
      _locationError = null;
      _locationResults = [];
    });
    try {
      final response = await _geocodeGet(
        Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': '$query, Sarawak, Malaysia',
          'format': 'jsonv2',
          'limit': '5',
          'addressdetails': '1',
          'countrycodes': 'my',
          'viewbox': '109.5,5.1,115.6,0.8',
          'bounded': '1',
        }),
      );
      if (response.statusCode != 200) {
        throw Exception('Search service unavailable');
      }
      final data = jsonDecode(response.body) as List<dynamic>;
      final results = data
          .map(
            (item) => _MapSearchResult.fromJson(item as Map<String, dynamic>),
          )
          .toList();
      if (!mounted) return;
      setState(() {
        _locationResults = results;
        _searchingLocation = false;
        if (results.isEmpty) _locationError = 'No matching places found in Sarawak. Try a nearby town or landmark.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchingLocation = false;
        _locationError = 'Could not search right now. Check your internet connection and try again.';
      });
    }
  }

  void _selectSearchResult(_MapSearchResult result) {
    setState(() {
      _locationName = result.displayName;
      _locationController.text = result.displayName;
      _pin = result.point;
      _locationResults = [];
    });
    _mapController.move(result.point, 16);
  }

  Future<void> _movePin(LatLng point) async {
    if (point.latitude < 0.8 ||
        point.latitude > 5.2 ||
        point.longitude < 109.4 ||
        point.longitude > 115.8) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please place the pin within Sarawak.')),
      );
      return;
    }
    _pinLookupDebounce?.cancel();
    setState(() {
      _pin = point;
      _locationName =
          'Pinned location (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)})';
      _locationController.text = _locationName;
      _resolvingPin = true;
      _locationError = null;
    });
    _pinLookupDebounce = Timer(
      const Duration(milliseconds: 900),
      () => _resolvePinAddress(point),
    );
  }

  Future<void> _resolvePinAddress(LatLng point) async {
    try {
      final response = await _geocodeGet(
        Uri.https('nominatim.openstreetmap.org', '/reverse', {
          'lat': point.latitude.toString(),
          'lon': point.longitude.toString(),
          'format': 'jsonv2',
          'zoom': '18',
        }),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final address = data['display_name'] as String?;
        if (address != null && mounted && _pin == point) {
          setState(() {
            _locationName = address;
            _locationController.text = address;
          });
        }
      }
    } catch (_) {
      // The pin coordinates remain available even if reverse lookup fails.
    } finally {
      if (mounted) setState(() => _resolvingPin = false);
    }
  }

  Future<http.Response> _geocodeGet(Uri uri) async {
    final previous = _geocodeQueue;
    final gate = Completer<void>();
    _geocodeQueue = gate.future;
    await previous;
    try {
      final previousRequest = _lastGeocodeRequestAt;
      if (previousRequest != null) {
        final elapsed = DateTime.now().difference(previousRequest);
        if (elapsed < const Duration(milliseconds: 1100)) {
          await Future<void>.delayed(
            const Duration(milliseconds: 1100) - elapsed,
          );
        }
      }
      _lastGeocodeRequestAt = DateTime.now();
      return await http.get(
        uri,
        headers: const {
          'User-Agent': 'PawsitiveCodeBooking/1.0',
          'Accept-Language': 'en',
        },
      );
    } finally {
      gate.complete();
    }
  }
}

class _MapSearchResult {
  const _MapSearchResult({
    required this.name,
    required this.displayName,
    required this.point,
  });
  final String name;
  final String displayName;
  final LatLng point;

  factory _MapSearchResult.fromJson(Map<String, dynamic> json) {
    final displayName = json['display_name'] as String? ?? 'Selected place';
    final address = json['address'] as Map<String, dynamic>?;
    final shortName =
        address?['amenity'] ??
        address?['building'] ??
        address?['shop'] ??
        address?['tourism'] ??
        address?['road'] ??
        address?['suburb'] ??
        address?['city'] ??
        address?['town'] ??
        address?['village'];
    return _MapSearchResult(
      name: shortName is String && shortName.isNotEmpty
          ? '$shortName, Sarawak'
          : displayName,
      displayName: displayName,
      point: LatLng(
        double.parse(json['lat'] as String),
        double.parse(json['lon'] as String),
      ),
    );
  }
}

class _SarawakMap extends StatelessWidget {
  const _SarawakMap({
    required this.controller,
    required this.pin,
    required this.resolvingPin,
    required this.compact,
    required this.showTiles,
    required this.onPinMoved,
  });
  final MapController controller;
  final LatLng pin;
  final bool resolvingPin;
  final bool compact;
  final bool showTiles;
  final ValueChanged<LatLng> onPinMoved;

  @override
  Widget build(BuildContext context) => Container(
    height: compact ? 240 : 380,
    width: double.infinity,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white24),
    ),
    child: Stack(
      children: [
        FlutterMap(
          mapController: controller,
          options: MapOptions(
            initialCenter: const LatLng(1.5533, 110.3592),
            initialZoom: 7.5,
            minZoom: 5,
            maxZoom: 19,
            onTap: (_, point) => onPinMoved(point),
          ),
          children: [
            if (showTiles)
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.pbs_pawsitivecode',
                maxZoom: 19,
                keepBuffer: 1,
                panBuffer: 0,
                tileDisplay: const TileDisplay.instantaneous(),
                tileUpdateTransformer: TileUpdateTransformers.debounce(
                  const Duration(milliseconds: 160),
                ),
              ),
            MarkerLayer(
              markers: [
                Marker(
                  point: pin,
                  width: 52,
                  height: 58,
                  alignment: Alignment.topCenter,
                  child: const Icon(
                    Icons.location_pin,
                    color: Color(0xFFE53935),
                    size: 48,
                  ),
                ),
              ],
            ),
          ],
        ),
        Positioned(
          right: 10,
          top: 10,
          child: Column(
            children: [
              _MapControl(
                icon: Icons.add,
                tooltip: 'Zoom in',
                onTap: () => controller.move(
                  controller.camera.center,
                  controller.camera.zoom + 1,
                ),
              ),
              const SizedBox(height: 6),
              _MapControl(
                icon: Icons.remove,
                tooltip: 'Zoom out',
                onTap: () => controller.move(
                  controller.camera.center,
                  controller.camera.zoom - 1,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 8,
          bottom: 7,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            color: Colors.white.withValues(alpha: .85),
            child: const Text(
              '© OpenStreetMap contributors',
              style: TextStyle(color: Colors.black87, fontSize: 12),
            ),
          ),
        ),
        if (resolvingPin)
          const Positioned(
            left: 10,
            top: 10,
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _MapControl extends StatelessWidget {
  const _MapControl({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 3,
    borderRadius: BorderRadius.circular(8),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 49, minHeight: 49),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.padded),
      icon: Icon(icon, color: Colors.black87),
    ),
  );
}

class _BookingStep extends StatelessWidget {
  const _BookingStep({
    required this.number,
    required this.title,
    required this.child,
    required this.compact,
    this.fullWidthChild = false,
  });

  final int number;
  final String title;
  final Widget child;
  final bool compact;
  final bool fullWidthChild;

  @override
  Widget build(BuildContext context) {
    final numberBadge = CircleAvatar(
      radius: 20,
      backgroundColor: DesignTokens.studioYellow,
      foregroundColor: DesignTokens.cardText,
      child: Text(
        '$number',
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(color: DesignTokens.cardText),
      ),
    );
    final heading = Text(title, style: Theme.of(context).textTheme.titleLarge);

    if (fullWidthChild) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              numberBadge,
              const SizedBox(width: 12),
              Expanded(child: heading),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        numberBadge,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: 8), child],
          ),
        ),
      ],
    );
  }
}

class _BookingChoiceChip extends StatelessWidget {
  const _BookingChoiceChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: selected ? DesignTokens.cardText : Colors.white,
          letterSpacing: 1,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
      selectedColor: DesignTokens.studioYellow,
      backgroundColor: const Color(0xFF48453F),
      side: BorderSide.none,
      shape: const StadiumBorder(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: const VisualDensity(vertical: 1),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
  }
}

class _AiDayFinderCard extends StatelessWidget {
  const _AiDayFinderCard({
    required this.sessionType,
    required this.timeOfDay,
    required this.suggestions,
    this.selectedDate,
    required this.wishController,
    required this.onAsk,
    this.asking = false,
    this.fromGemini = false,
    this.notice,
    this.maternityDueDate,
    this.onPickDueDate,
    this.onClearDueDate,
    this.onSuggestionSelected,
  });

  final String sessionType;
  final String timeOfDay;
  final List<SuggestedDay> suggestions;
  final DateTime? selectedDate;
  final TextEditingController wishController;
  final VoidCallback onAsk;
  final bool asking;
  final bool fromGemini;
  final String? notice;
  final DateTime? maternityDueDate;
  final VoidCallback? onPickDueDate;
  final VoidCallback? onClearDueDate;
  final ValueChanged<SuggestedDay>? onSuggestionSelected;

  String get _recommendedTime => switch (timeOfDay) {
    'Afternoon' => '2:00 p.m.',
    'Golden Hour' => '5:00 p.m.',
    'Evening' => '7:00 p.m.',
    _ => '9:00 a.m.',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF4A463D),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'AI day finder',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: Colors.white, fontSize: 20),
              ),
              const SizedBox(width: 10),
              const Icon(
                Icons.auto_awesome,
                color: DesignTokens.studioYellow,
                size: 28,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: Colors.white, height: 1.5),
              children: [
                const TextSpan(text: 'Best time for your '),
                TextSpan(
                  text: '$timeOfDay $sessionType',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                TextSpan(text: ' session is around $_recommendedTime.'),
              ],
            ),
          ),
          if (onPickDueDate != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onPickDueDate,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text(
                    maternityDueDate == null
                        ? 'Due date (optional)'
                        : 'Due: ${dayLabel(maternityDueDate!)}',
                  ),
                ),
                if (onClearDueDate != null)
                  IconButton(
                    tooltip: 'Clear due date',
                    constraints: const BoxConstraints(
                      minWidth: 49,
                      minHeight: 49,
                    ),
                    onPressed: onClearDueDate,
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Optional: helps suggest weeks 28–34 of your pregnancy.',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: wishController,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => onAsk(),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'e.g. a weekend after Christmas',
              hintStyle: const TextStyle(color: Colors.white54),
              counterText: '',
              filled: true,
              fillColor: const Color(0xFF2D2A24),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              suffixIcon: asking
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: DesignTokens.studioYellow,
                        ),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Ask AI',
                      constraints: const BoxConstraints(
                        minWidth: 49,
                        minHeight: 49,
                      ),
                      onPressed: onAsk,
                      icon: const Icon(
                        Icons.auto_awesome,
                        color: DesignTokens.studioYellow,
                      ),
                    ),
            ),
          ),
          if (notice != null) ...[
            const SizedBox(height: 8),
            Text(
              notice!,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          if (fromGemini) ...[
            const SizedBox(height: 8),
            const Text(
              'Suggested by Gemini from the studio\'s open days',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in suggestions) ...[
                  () {
                    final isSelected =
                        selectedDate != null &&
                        DateUtils.isSameDay(selectedDate, s.date);
                    return ChoiceChip(
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      visualDensity: const VisualDensity(vertical: 1),
                      selected: isSelected,
                      showCheckmark: false,
                      selectedColor: DesignTokens.studioYellow,
                      backgroundColor: const Color(0xFF2D2A24),
                      side: const BorderSide(color: DesignTokens.studioYellow),
                      label: Text(
                        fromGemini
                            ? '${dayLabel(s.date)}, ${s.recommendedTime} · ${s.reason}'
                            : '${dayLabel(s.date)} · ${s.reason}',
                        style: TextStyle(
                          color: isSelected
                              ? DesignTokens.cardText
                              : Colors.white,
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      onSelected: (_) => onSuggestionSelected?.call(s),
                    );
                  }(),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TimeSlotPicker extends StatelessWidget {
  const _TimeSlotPicker({
    required this.slotMinutes,
    required this.periodName,
    required this.selectedMinutes,
    required this.hasSelectedDate,
    required this.isAvailable,
    required this.onSelected,
  });

  final List<int> slotMinutes;
  final String periodName;
  final int? selectedMinutes;
  final bool hasSelectedDate;
  final bool Function(int minutes) isAvailable;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final openSlots = slotMinutes.where(isAvailable).toList();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF4A463D),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.access_time_rounded,
                color: DesignTokens.studioYellow,
              ),
              const SizedBox(width: 8),
              Text(
                'Select a time',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: Colors.white, fontSize: 20),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hasSelectedDate
                ? 'Available ${periodName.toLowerCase()} slots'
                : 'Choose a date to check availability',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 14),
          if (openSlots.isEmpty)
            const Text(
              'No time slots are available for this date. Choose another date or time of day.',
              style: TextStyle(color: Colors.white70),
            )
          else
            for (final minutes in slotMinutes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  height: 49,
                  child: OutlinedButton(
                    onPressed: isAvailable(minutes)
                        ? () => onSelected(minutes)
                        : null,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: selectedMinutes == minutes
                          ? DesignTokens.studioYellow
                          : const Color(0xFF2D2A24),
                      foregroundColor: selectedMinutes == minutes
                          ? DesignTokens.cardText
                          : Colors.white,
                      disabledForegroundColor: Colors.white38,
                      side: BorderSide(
                        color: selectedMinutes == minutes
                            ? DesignTokens.studioYellow
                            : isAvailable(minutes)
                            ? Colors.white30
                            : Colors.white12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      TimeOfDay(
                        hour: minutes ~/ 60,
                        minute: minutes % 60,
                      ).format(context),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _BookingConfirmationBar extends StatelessWidget {
  const _BookingConfirmationBar({
    required this.selectedDate,
    required this.onConfirm,
    required this.canConfirm,
    required this.hasLocation,
    required this.selectedMinutes,
  });

  final DateTime? selectedDate;
  final VoidCallback onConfirm;
  final bool canConfirm;
  final bool hasLocation;
  final int? selectedMinutes;

  @override
  Widget build(BuildContext context) {
    final dateLabel = !hasLocation
        ? 'Choose a location to continue'
        : selectedDate == null
        ? 'Choose a date to continue'
        : selectedMinutes == null
        ? 'Choose a time to continue'
        : '${dayLabel(selectedDate!)} · ${TimeOfDay(hour: selectedMinutes! ~/ 60, minute: selectedMinutes! % 60).format(context)}';

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(24, 8, 24, 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Your booking',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(color: DesignTokens.cardText, fontSize: 20),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dateLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: canConfirm
                          ? DesignTokens.cardText
                          : const Color(0xFF595959),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 130,
              height: 54,
              child: FilledButton(
                onPressed: canConfirm ? onConfirm : null,
                style: FilledButton.styleFrom(
                  backgroundColor: DesignTokens.studioYellow,
                  foregroundColor: DesignTokens.cardText,
                  disabledBackgroundColor: const Color(0xFFD8D8D8),
                  disabledForegroundColor: Colors.white,
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  'Confirm',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
