import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/country_names.dart';
import '../../../core/models/json.dart';
import '../../../core/reference.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../data/account_repository.dart';
import 'account_screen.dart' show genders;

/// B6 (ProfileSettings.tsx + AddressFields.tsx). Autofill never overwrites what the user typed.
class EditDetailsScreen extends ConsumerStatefulWidget {
  const EditDetailsScreen({super.key});
  @override
  ConsumerState<EditDetailsScreen> createState() => _EditDetailsScreenState();
}

class _EditDetailsScreenState extends ConsumerState<EditDetailsScreen> {
  late final J _orig = ref.read(sessionProvider).value!.personalDetails;
  late final _c = {
    for (final k in const [
      'full_name',
      'address_line1',
      'address_line2',
      'landmark',
      'city',
      'state',
      'postal_code',
      'emergency_contact_name',
    ])
      k: TextEditingController(text: _orig[k] as String? ?? ''),
  };
  late final _ecSplit = rules.splitPhone(_orig['emergency_contact_phone'] as String?);
  late final _ecPhone = TextEditingController(text: _ecSplit.national);
  late String _ecCountry = _ecSplit.country;
  late String _country = _orig['country'] as String? ?? 'IN';
  late String? _dob = _orig['date_of_birth'] as String?;
  late String? _gender = _orig['gender'] as String?;
  final _typed = <String>{};
  List<String> _localities = [];
  String? _lastPin;
  ({String text, bool error})? _note;
  bool _osm = false, _locating = false;
  String? _error;

  bool get _india => _country == 'IN';

  @override
  void dispose() {
    for (final c in [..._c.values, _ecPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Map<String, String?> guess) {
    for (final MapEntry(:key, :value) in guess.entries) {
      if (value != null && value.isNotEmpty && !(_typed.contains(key) && _c[key]!.text.trim().isNotEmpty)) {
        _c[key]!.text = value;
      }
    }
  }

  Future<void> _pin(String v) async {
    _typed.add('postal_code');
    final pin = v.trim();
    if (!_india || !RegExp(r'^[1-9][0-9]{5}$').hasMatch(pin) || pin == _lastPin) return;
    _lastPin = pin;
    setState(() => _note = null);
    try {
      final r = await ref.read(accountRepoProvider).pincode(pin);
      setState(() {
        _localities = (r['localities'] as List? ?? []).cast<String>();
        _fill({'city': r['city'] as String?, 'state': r['state'] as String?});
      });
    } catch (e) {
      setState(() {
        _localities = [];
        _note = (text: ApiError.from(e).message, error: true);
      });
    }
  }

  /// Asks for location only now, when the user tapped the button.
  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _note = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return setState(() => _note = (text: "We couldn't find your location. Type the address instead.", error: true));
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return setState(
          () => _note = (
            text: "Location access is blocked. Allow it for FMD in your phone's settings, or type the address.",
            error: true,
          ),
        );
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      final r = await ref
          .read(accountRepoProvider)
          .reverse(double.parse(pos.latitude.toStringAsFixed(6)), double.parse(pos.longitude.toStringAsFixed(6)));
      setState(() {
        final country = r['country'] as String? ?? _country;
        if (country != _country) {
          _country = country;
          _c['state']!.clear();
          _typed.remove('state');
        }
        _fill({
          'address_line2': r['address_line2'] as String?,
          'city': r['city'] as String?,
          'state': r['state'] as String?,
          'postal_code': r['postal_code'] as String?,
        });
        _lastPin = _c['postal_code']!.text;
        _osm = r['source'] == 'openstreetmap';
        _note = (text: 'Filled from your location. Add your flat / house number and check the rest.', error: false);
      });
    } on ApiError catch (e) {
      setState(() => _note = (text: e.message, error: true));
    } catch (e) {
      setState(
        () => _note = (
          text: e.toString().contains('Timeout')
              ? 'Finding your location took too long. Try again, or type the address.'
              : "We couldn't find your location. Type the address instead.",
          error: true,
        ),
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    String? t(String k) => _c[k]!.text.trim().isEmpty ? null : _c[k]!.text.trim();
    if (t('full_name') == null) return setState(() => _error = 'Please fill out this field: Full name.');
    final address = {
      'address_line1': t('address_line1'),
      'address_line2': t('address_line2'),
      'landmark': t('landmark'),
      'city': t('city'),
      'state': t('state'),
      'postal_code': t('postal_code'),
      'country': _country,
    };
    final ecName = t('emergency_contact_name');
    final ecPhone = _ecPhone.text.trim().isEmpty ? null : _ecPhone.text;
    final problem =
        rules.addressProblem(address) ??
        ((ecName == null) != (ecPhone == null)
            ? 'Add both a name and a mobile number for your emergency contact, or leave both empty.'
            : null) ??
        (ecPhone != null ? rules.phoneProblem(ecPhone, _ecCountry) : null);
    if (problem != null) return setState(() => _error = problem);
    setState(() => _error = null);
    try {
      // PATCH /me replaces every field: send them all.
      final me = await ref.read(accountRepoProvider).updateDetails({
        'full_name': t('full_name'),
        'date_of_birth': _dob,
        'year_of_birth': _dob == null ? _orig['year_of_birth'] : int.parse(_dob!.substring(0, 4)),
        'gender': _gender,
        ...address,
        'emergency_contact_name': ecName,
        'emergency_contact_phone': ecPhone == null ? null : rules.toPhone(ecPhone, _ecCountry),
      });
      ref.read(sessionProvider.notifier).set(me);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    }
  }

  Widget _f(
    String key,
    String label, {
    bool optional = false,
    String? hint,
    int max = 200,
    TextInputType? kb,
    Iterable<String>? autofill,
  }) => Field(
    label: label,
    optional: optional,
    controller: _c[key],
    hint: hint,
    maxLength: max,
    keyboard: kb,
    autofill: autofill,
    onChanged: (_) => _typed.add(key),
  );

  @override
  Widget build(BuildContext context) {
    final states = ref.watch(statesProvider).value ?? const {};
    final countries = ref.watch(countriesProvider).value ?? const ['IN'];
    final countryItems = {
      'IN': countryNames['IN'] ?? 'India',
      for (final c
          in ([...countries]
            ..remove('IN')
            ..sort((a, b) => (countryNames[a] ?? a).compareTo(countryNames[b] ?? b))))
        c: countryNames[c] ?? c,
    };
    return PushedPage(
      title: 'Personal details',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ErrorBox(_error),
          Row(
            children: [
              Expanded(
                child: Btn('Save changes', busyLabel: 'Saving…', onPressed: _save),
              ),
              const SizedBox(width: 10),
              Expanded(child: Btn.secondary('Cancel', onPressed: () => Navigator.of(context).pop())),
            ],
          ),
        ],
      ),
      children: [
        Text('About you', style: T.h3),
        const Gap(12),
        _f('full_name', 'Full name', autofill: const [AutofillHints.name]),
        const FieldLabel('Date of birth', optional: true),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            children: [
              Expanded(
                child: Btn.small(
                  _dob == null ? 'Not set' : DateFormat('d MMMM y').format(DateTime.parse(_dob!)),
                  icon: 'cal',
                  expand: true,
                  onPressed: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                      context: context,
                      firstDate: DateTime(1900),
                      lastDate: now,
                      initialDate: _dob != null ? DateTime.parse(_dob!) : DateTime(now.year - 30),
                    );
                    if (d != null) setState(() => _dob = DateFormat('yyyy-MM-dd').format(d));
                  },
                ),
              ),
              if (_dob != null) LinkText('  Clear', onTap: () => setState(() => _dob = null)),
            ],
          ),
        ),
        SelectField<String?>(
          label: 'Gender',
          optional: true,
          items: {null: 'Not set', ...genders},
          value: _gender,
          onChanged: (v) => setState(() => _gender = v),
        ),
        const Divider(),
        const Gap(16),
        Text.rich(
          TextSpan(
            text: 'Address',
            style: T.h3,
            children: [
              TextSpan(
                text: ' (optional)',
                style: T.h3.copyWith(color: T.muted, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        const Gap(10),
        Btn.small(
          _locating ? 'Finding you…' : 'Use my current location',
          icon: 'pin',
          onPressed: _locating ? null : _locate,
        ),
        const Gap(6),
        Text("Your location is used once to fill the form and isn't saved.", style: T.small),
        const Gap(12),
        if (_note != null) _note!.error ? ErrorBox(_note!.text) : Notice(_note!.text),
        SelectField<String>(
          key: ValueKey('country-$_country'),
          label: 'Country',
          items: countryItems,
          value: _country,
          onChanged: (v) => setState(() {
            if (v == null || v == _country) return;
            _country = v;
            _c['state']!.clear();
            _typed.remove('state');
            _localities = [];
          }),
        ),
        Field(
          label: _india ? 'PIN code' : 'Postal code',
          controller: _c['postal_code'],
          hint: _india ? '400001' : null,
          keyboard: _india ? TextInputType.number : TextInputType.text,
          maxLength: _india ? 6 : 10,
          autofill: const [AutofillHints.postalCode],
          onChanged: _pin,
        ),
        _f('address_line1', 'Flat, house no., building, apartment', hint: 'Flat 4B, Shanti Apartments'),
        _f('address_line2', 'Area, street, sector, village', optional: true, hint: '12 MG Road, Palasia'),
        if (_localities.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final l in _localities)
                  ActionChip(
                    label: Text(l, style: const TextStyle(fontSize: 12)),
                    backgroundColor: T.surface2,
                    side: BorderSide.none,
                    onPressed: () => setState(() {
                      _c['address_line2']!.text = l;
                      _typed.add('address_line2');
                    }),
                  ),
              ],
            ),
          ),
        _f('landmark', 'Landmark', optional: true, max: 100, hint: 'Near City Hospital'),
        _f('city', 'Town / city', max: 100, autofill: const [AutofillHints.addressCity]),
        if (_india)
          SelectField<String>(
            key: ValueKey('state-${_c['state']!.text}'), // autofill changes it
            label: 'State / union territory',
            items: states,
            value: _c['state']!.text.isEmpty ? null : _c['state']!.text,
            onChanged: (v) => setState(() {
              _c['state']!.text = v ?? '';
              _typed.add('state');
            }),
          )
        else
          _f('state', 'State / province / region', max: 100),
        if (_osm)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Location data © OpenStreetMap contributors', style: T.small),
          ),
        const Divider(),
        const Gap(16),
        Text('Emergency contact', style: T.h3),
        const Gap(4),
        Text('Someone a clinic can call if something goes wrong during a visit.', style: T.small),
        const Gap(12),
        _f('emergency_contact_name', 'Name', optional: true),
        PhoneField(
          controller: _ecPhone,
          country: _ecCountry,
          onCountry: (c) => setState(() => _ecCountry = c),
          label: 'Mobile',
          optional: true,
        ),
      ],
    );
  }
}
