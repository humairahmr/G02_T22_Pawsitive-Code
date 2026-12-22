import 'package:flutter/material.dart';

import '../../core/domain/studio_rules.dart';
import '../../core/domain/validators.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';

// ─── Data model ──────────────────────────────────────────────────────────────

enum OfferStatus { scheduled, live, ended }

enum DiscountType { percent, fixedRM }

class StudioOffer {
  StudioOffer({
    required this.id,
    required this.name,
    required this.discountType,
    required this.discountValue,
    required this.appliesTo,
    required this.launches,
    required this.closes,
    this.packageId,
    this.offerPrice,
    this.photoBytes,
  });

  final String id;
  String name;
  DiscountType discountType;
  double discountValue;
  String appliesTo; // 'All packages', 'Wedding', etc.
  DateTime launches;
  DateTime closes;
  String? packageId;
  double? offerPrice;
  Object? photoBytes; // placeholder – bytes from image picker

  OfferStatus get status {
    final now = DateTime.now();
    if (now.isBefore(launches)) return OfferStatus.scheduled;
    if (now.isAfter(closes)) return OfferStatus.ended;
    return OfferStatus.live;
  }

  bool isLiveAt(DateTime now) => !now.isBefore(launches) && !now.isAfter(closes);

  double applyToPrice(double normalPrice) {
    if (offerPrice != null && offerPrice! > 0 && offerPrice! < normalPrice) {
      return offerPrice!;
    }
    if (discountType == DiscountType.percent) {
      if (discountValue > 100) {
        throw const DomainRuleException(
          'Percentage discount cannot exceed 100%.',
        );
      }
      final discounted = normalPrice * (1 - discountValue / 100);
      return discounted <= 0 ? 0 : discounted.roundToDouble();
    }
    final discounted = normalPrice - discountValue;
    return discounted <= 0 ? 0 : discounted;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'discountType': discountType.name,
    'discountValue': discountValue,
    'appliesTo': appliesTo,
    'launches': launches.toIso8601String(),
    'closes': closes.toIso8601String(),
    'packageId': packageId,
    'offerPrice': offerPrice,
  };

  factory StudioOffer.fromJson(Map<String, Object?> json) => StudioOffer(
    id: json['id'] as String? ?? 'o-${DateTime.now().microsecondsSinceEpoch}',
    name: json['name'] as String? ?? 'Studio Offer',
    discountType: json['discountType'] == DiscountType.fixedRM.name
        ? DiscountType.fixedRM
        : DiscountType.percent,
    discountValue: (json['discountValue'] as num?)?.toDouble() ?? 10,
    appliesTo: json['appliesTo'] as String? ?? 'All packages',
    launches:
        DateTime.tryParse(json['launches'] as String? ?? '') ?? DateTime.now(),
    closes:
        DateTime.tryParse(json['closes'] as String? ?? '') ??
        DateTime.now().add(const Duration(days: 7)),
    packageId: json['packageId'] as String?,
    offerPrice: (json['offerPrice'] as num?)?.toDouble(),
  );

  String get discountLabel {
    if (offerPrice != null) {
      return 'RM ${offerPrice!.toStringAsFixed(0)} promo';
    }
    if (discountType == DiscountType.percent) {
      return '${discountValue.toStringAsFixed(0)}% off';
    }
    return 'RM ${discountValue.toStringAsFixed(0)} off';
  }

  Duration get runFor => closes.difference(launches);

  String get runsForLabel {
    final d = runFor.inDays;
    final h = runFor.inHours % 24;
    if (h == 0) return '$d day${d == 1 ? '' : 's'}';
    return '$d day${d == 1 ? '' : 's'} $h hr${h == 1 ? '' : 's'}';
  }
}

// ─── Global store ─────────────────────────────────────────────────────────────

class OfferStore extends ChangeNotifier {
  static final OfferStore instance = OfferStore._();
  OfferStore._();

  final List<StudioOffer> _offers = [
    StudioOffer(
      id: 'o1',
      name: 'Year end special',
      discountType: DiscountType.percent,
      discountValue: 20,
      appliesTo: 'All packages',
      launches: DateTime(2026, 12, 1, 9),
      closes: DateTime(2026, 12, 8, 9),
    ),
    StudioOffer(
      id: 'o2',
      name: 'Weekend treat',
      discountType: DiscountType.fixedRM,
      discountValue: 30,
      appliesTo: 'Package 1, Package 2',
      launches: DateTime(2026, 11, 28, 9),
      closes: DateTime(2026, 12, 2, 21),
    ),
    StudioOffer(
      id: 'o3',
      name: 'Back to school',
      discountType: DiscountType.percent,
      discountValue: 10,
      appliesTo: 'Package 3',
      launches: DateTime(2026, 11, 2, 9),
      closes: DateTime(2026, 11, 8, 21),
    ),
  ];

  List<StudioOffer> get all => List.unmodifiable(_offers);

  void add(StudioOffer offer) {
    _offers.insert(0, offer);
    notifyListeners();
  }

  void remove(String id) {
    _offers.removeWhere((o) => o.id == id);
    notifyListeners();
  }

  void replaceAll(List<StudioOffer> offers) {
    _offers
      ..clear()
      ..addAll(offers);
    notifyListeners();
  }
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

const _shortMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _fmtDateTime(DateTime d) {
  final wd = _weekdays[d.weekday - 1];
  final mon = _shortMonths[d.month - 1];
  final h = d.hour == 0 ? 12 : (d.hour > 12 ? d.hour - 12 : d.hour);
  final m = d.minute.toString().padLeft(2, '0');
  final ap = d.hour < 12 ? 'AM' : 'PM';
  return '$wd, ${d.day} $mon, $h:$m $ap';
}

// ─── Offers list screen ───────────────────────────────────────────────────────

class AdminOffersScreen extends StatefulWidget {
  const AdminOffersScreen({super.key, this.onScheduleNew});
  final VoidCallback? onScheduleNew;

  @override
  State<AdminOffersScreen> createState() => _AdminOffersScreenState();
}

class _AdminOffersScreenState extends State<AdminOffersScreen> {
  _OfferFilter _filter = _OfferFilter.all;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: OfferStore.instance,
      builder: (context, _) {
        final all = OfferStore.instance.all;
        final shown = all.where((o) {
          return switch (_filter) {
            _OfferFilter.all => true,
            _OfferFilter.liveNow => o.status == OfferStatus.live,
            _OfferFilter.scheduled => o.status == OfferStatus.scheduled,
            _OfferFilter.ended => o.status == OfferStatus.ended,
          };
        }).toList();

        return Scaffold(
          backgroundColor: DesignTokens.background,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ScreenHeader(
                        title: 'Offer',
                        fallbackLocation: '/admin/settings',
                      ),
                      const SizedBox(height: 16),
                      _FilterRow(
                        value: _filter,
                        onChanged: (f) => setState(() => _filter = f),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: shown.isEmpty
                      ? const Center(
                          child: Text(
                            'No offers here yet.',
                            style: TextStyle(color: Colors.white54),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                          itemCount: shown.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 14),
                          itemBuilder: (_, i) => _OfferCard(
                            offer: shown[i],
                            onDelete: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: Colors.white,
                                  title: Text(
                                    'Delete "${shown[i].name}"?',
                                    style: const TextStyle(
                                      color: DesignTokens.cardText,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  content: const Text(
                                    'Customers will no longer see or book this offer.',
                                    style: TextStyle(color: DesignTokens.cardText),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.of(ctx).pop(false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFF9B2C1F),
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () => Navigator.of(ctx).pop(true),
                                      child: const Text('Delete offer'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true) {
                                OfferStore.instance.remove(shown[i].id);
                              }
                            },
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: SizedBox(
                    height: 52,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: DesignTokens.studioYellow,
                        foregroundColor: DesignTokens.cardText,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: widget.onScheduleNew,
                      child: const Text(
                        'Schedule new offer',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _OfferFilter { all, liveNow, scheduled, ended }

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.value, required this.onChanged});
  final _OfferFilter value;
  final ValueChanged<_OfferFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    const labels = {
      _OfferFilter.all: 'All',
      _OfferFilter.liveNow: 'Live now',
      _OfferFilter.scheduled: 'Scheduled',
      _OfferFilter.ended: 'Ended',
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: labels.entries.map((e) {
          final selected = e.key == value;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () => onChanged(e.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? DesignTokens.studioYellow
                      : const Color(0xFF2A2A2A),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(
                    color: selected ? DesignTokens.cardText : Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.onDelete});
  final StudioOffer offer;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (offer.status) {
      OfferStatus.scheduled => const Color(0xFF2A2A2A),
      OfferStatus.live => DesignTokens.confirmedGreen,
      OfferStatus.ended => const Color(0xFFBBBBBB),
    };
    final statusTextColor = offer.status == OfferStatus.live
        ? Colors.white
        : Colors.white;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // photo placeholder
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFF3A3A3A),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.camera_alt_outlined,
                  color: Colors.white38,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            offer.name,
                            style: const TextStyle(
                              color: DesignTokens.cardText,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            offer.status.name == 'live'
                                ? 'Live now'
                                : offer.status.name[0].toUpperCase() +
                                      offer.status.name.substring(1),
                            style: TextStyle(
                              color: statusTextColor,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: onDelete,
                          child: const Icon(
                            Icons.close,
                            color: Color(0xFF858585),
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${offer.discountLabel} · ${offer.appliesTo}',
                      style: const TextStyle(
                        color: Color(0xFF858585),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _OfferInfoRow(label: 'Launches', value: _fmtDateTime(offer.launches)),
          _OfferInfoRow(label: 'Closes', value: _fmtDateTime(offer.closes)),
          _OfferInfoRow(label: 'Runs for', value: offer.runsForLabel),
        ],
      ),
    );
  }
}

class _OfferInfoRow extends StatelessWidget {
  const _OfferInfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 12, color: DesignTokens.cardText),
          children: [
            TextSpan(
              text: '$label  ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }
}

// ─── New offer detail screen ──────────────────────────────────────────────────

class AdminOfferDetailScreen extends StatefulWidget {
  const AdminOfferDetailScreen({super.key, this.onScheduled});
  final VoidCallback? onScheduled;

  @override
  State<AdminOfferDetailScreen> createState() => _AdminOfferDetailScreenState();
}

class _AdminOfferDetailScreenState extends State<AdminOfferDetailScreen> {
  final _nameCtrl = TextEditingController();
  DiscountType _discountType = DiscountType.percent;
  final _discountCtrl = TextEditingController(text: '20');
  String _appliesTo = 'All packages';
  DateTime _launches = DateTime.now().add(const Duration(days: 1));
  DateTime _closes = DateTime.now().add(const Duration(days: 8));
  int _quickDays = 7;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isLaunch) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isLaunch ? _launches : _closes,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (ctx, child) => Theme(
        data: ThemeData.light().copyWith(
          colorScheme: const ColorScheme.light(
            primary: DesignTokens.studioYellow,
            onPrimary: DesignTokens.cardText,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      if (isLaunch) {
        _launches = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _launches.hour,
          _launches.minute,
        );
        // keep closes after launches
        if (_closes.isBefore(_launches)) {
          _closes = _launches.add(const Duration(days: 7));
        }
      } else {
        _closes = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _closes.hour,
          _closes.minute,
        );
      }
    });
  }

  void _applyQuickDays(int days) {
    setState(() {
      _quickDays = days;
      _closes = _launches.add(Duration(days: days));
    });
  }

  void _schedule() {
    final name = _nameCtrl.text.trim().isEmpty
        ? 'New offer'
        : _nameCtrl.text.trim();
    final discountError = StudioValidators.validateDiscount(
      _discountCtrl.text,
      isPercent: _discountType == DiscountType.percent,
    );
    if (discountError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(discountError)));
      return;
    }
    final windowError = StudioValidators.validateOfferWindow(
      _launches,
      _closes,
    );
    if (windowError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(windowError)));
      return;
    }
    final val = double.tryParse(_discountCtrl.text) ?? 0;
    final offer = StudioOffer(
      id: 'o${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      discountType: _discountType,
      discountValue: val,
      appliesTo: _appliesTo,
      launches: _launches,
      closes: _closes,
    );
    OfferStore.instance.add(offer);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Offer "$name" scheduled.')),
    );
    widget.onScheduled?.call();
  }

  String _fmtDate(DateTime d) {
    final mon = _shortMonths[d.month - 1];
    return '${d.day.toString().padLeft(2, '0')} $mon ${d.year}';
  }

  String _fmtTime(DateTime d) {
    final h = d.hour == 0 ? 12 : (d.hour > 12 ? d.hour - 12 : d.hour);
    final m = d.minute.toString().padLeft(2, '0');
    final ap = d.hour < 12 ? 'AM' : 'PM';
    return '$h:$m $ap';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DesignTokens.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const ScreenHeader(
              title: 'Offer details',
              fallbackLocation: '/admin/offers',
            ),
            const SizedBox(height: 20),
            // ── 1. The deal ───────────────────────────────────────────────
            _SectionCard(
              label: '1. The deal',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Offer name',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      hintText: 'Year-end special',
                      hintStyle: const TextStyle(color: Color(0xFF999999)),
                      filled: true,
                      fillColor: const Color(0xFFF5F5F5),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    style: const TextStyle(color: DesignTokens.cardText),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Discount',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = MediaQuery.textScalerOf(context).scale(1);
                      final stackField =
                          constraints.maxWidth < 260 || textScale > 1.1;
                      final chips = Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _ToggleChip(
                            label: '% off',
                            selected: _discountType == DiscountType.percent,
                            onTap: () => setState(
                              () => _discountType = DiscountType.percent,
                            ),
                          ),
                          _ToggleChip(
                            label: 'RM off',
                            selected: _discountType == DiscountType.fixedRM,
                            onTap: () => setState(
                              () => _discountType = DiscountType.fixedRM,
                            ),
                          ),
                        ],
                      );
                      final field = TextField(
                        controller: _discountCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: const Color(0xFFF5F5F5),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        style: const TextStyle(color: DesignTokens.cardText),
                      );
                      if (stackField) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            chips,
                            const SizedBox(height: 10),
                            field,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          chips,
                          const SizedBox(width: 10),
                          Expanded(child: field),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _discountType == DiscountType.percent
                        ? 'Example: RM 100 becomes RM ${(100 - (double.tryParse(_discountCtrl.text) ?? 20)).toStringAsFixed(0)}'
                        : 'Example: RM 100 becomes RM ${(100 - (double.tryParse(_discountCtrl.text) ?? 0)).toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: Color(0xFF858585),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Applies to',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children:
                        [
                          'All packages',
                          'Wedding',
                          'Graduation',
                          'Festival',
                        ].map((label) {
                          return _ToggleChip(
                            label: label,
                            selected: _appliesTo == label,
                            onTap: () => setState(() => _appliesTo = label),
                          );
                        }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // ── 2. When it runs ───────────────────────────────────────────
            _SectionCard(
              label: '2. When it runs',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Launches',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _DateBox(
                          text: _fmtDate(_launches),
                          onTap: () => _pickDate(true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _DateBox(
                          text: _fmtTime(_launches),
                          onTap: () {},
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Closes',
                    style: TextStyle(
                      color: DesignTokens.cardText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _DateBox(
                          text: _fmtDate(_closes),
                          onTap: () => _pickDate(false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _DateBox(text: _fmtTime(_closes), onTap: () {}),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Quick close: run for',
                    style: TextStyle(color: Color(0xFF858585), fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [1, 3, 7, 30].map((d) {
                      return _ToggleChip(
                        label: '$d day${d == 1 ? '' : 's'}',
                        selected: _quickDays == d,
                        onTap: () => _applyQuickDays(d),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // ── Photos ────────────────────────────────────────────────────
            Text(
              'Photos',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _PhotoBox(isAdd: true, onTap: () {}),
                _PhotoBox(onTap: () {}),
                _PhotoBox(onTap: () {}),
                _PhotoBox(onTap: () {}),
              ],
            ),
            const SizedBox(height: 28),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: DesignTokens.studioYellow,
                  foregroundColor: DesignTokens.cardText,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _schedule,
                child: const Text(
                  'Schedule offer',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Shared small widgets ─────────────────────────────────────────────────────

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: DesignTokens.cardText,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? DesignTokens.studioYellow : const Color(0xFFF0F0F0),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? DesignTokens.cardText : const Color(0xFF555555),
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
    );
  }
}

class _DateBox extends StatelessWidget {
  const _DateBox({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF5F5F5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          style: const TextStyle(color: DesignTokens.cardText, fontSize: 14),
        ),
      ),
    );
  }
}

class _PhotoBox extends StatelessWidget {
  const _PhotoBox({this.isAdd = false, required this.onTap});
  final bool isAdd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          color: const Color(0xFF3A3A3A),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          isAdd ? Icons.add : Icons.camera_alt_outlined,
          color: Colors.white54,
          size: 24,
        ),
      ),
    );
  }
}
