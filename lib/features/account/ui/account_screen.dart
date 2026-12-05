import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/country_names.dart';
import '../../../core/format.dart';
import '../../../core/models/clinic.dart';
import '../../../core/models/me.dart';
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../verification/ui/verification_banner.dart';
import '../data/account_repository.dart';
import 'security_widgets.dart';

const genders = {'female': 'Female', 'male': 'Male', 'other': 'Other', 'undisclosed': 'Prefer not to say'};

/// Settings, pushed from the profile's gear: Account (details, registration) | Security & settings.
class AccountSettingsScreen extends ConsumerStatefulWidget {
  const AccountSettingsScreen({super.key, this.tab});
  final String? tab;
  @override
  ConsumerState<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends ConsumerState<AccountSettingsScreen> {
  late int _tab = widget.tab == 'security' ? 1 : 0;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value;
    if (me == null) return const SizedBox.shrink();
    return PushedPage(
      title: 'Settings',
      children: [
        const VerificationBanner(),
        Segmented(
          tabs: const ['Account', 'Security & settings'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const Gap(16),
        TabSwitch(
          index: _tab,
          child: _tab == 0 ? _AccountTab(me) : SecurityTab(me: me),
        ),
      ],
    );
  }
}

class _AccountTab extends ConsumerWidget {
  const _AccountTab(this.me);
  final Me me;

  String _address() {
    if (!me.hasAddress) return '';
    final region = [
      me.city,
      me.country == 'IN' ? me.stateName : me.state,
    ].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    return [
      me.addressLine1,
      me.addressLine2,
      me.landmark,
      '$region${me.postalCode != null ? ' ${me.postalCode}' : ''}',
      countryNames[me.country] ?? me.country,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join('\n');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dp = me.dentistProfile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle(
                'Personal details',
                trailing: Text('Member since ${fmtMonth(me.createdAt)}', style: T.small),
              ),
              Text('Clinics you book with see your name and mobile number on their bookings.', style: T.bodyMuted),
              const Gap(14),
              ProfilePhotoRow(me: me),
              const Gap(10),
              InfoRow('Full name', me.fullName),
              InfoRow(
                'Date of birth',
                me.dateOfBirth != null
                    ? DateFormat('d MMMM y').format(DateTime.parse(me.dateOfBirth!))
                    : me.raw['year_of_birth']?.toString(),
              ),
              InfoRow('Gender', genders[me.gender]),
              InfoRow('Address', _address()),
              InfoRow(
                'Emergency contact',
                me.emergencyName != null ? '${me.emergencyName} · ${me.emergencyPhone}' : null,
              ),
              LinkText('Edit details', onTap: () => context.push('/account/edit')),
            ],
          ),
        ),
        if (dp != null) ...[
          const Gap(12),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Professional registration', style: T.h3.copyWith(fontSize: 16)),
                    statusBadge(dp.verificationStatus),
                  ],
                ),
                const Gap(10),
                if (dp.council != null) ...[
                  InfoRow('FMD Dentist ID', dp.publicId),
                  InfoRow('Council', dp.councilName),
                  InfoRow(
                    'Registration no.',
                    '${dp.registrationNo}${dp.registrationYear != null ? ' · since ${dp.registrationYear}' : ''}',
                  ),
                  if (dp.degrees.isNotEmpty)
                    InfoRow(
                      'Verified degrees',
                      dp.degrees
                          .map(
                            (d) =>
                                '${d.specialtyName != null ? '${d.degree} · ${d.specialtyName}' : d.degree}, ${d.institute} (${d.year})',
                          )
                          .join(' · '),
                    ),
                  if (dp.specialties.isNotEmpty) InfoRow('Specialties', dp.specialties.join(' · ')),
                ] else
                  Text(
                    "You haven't added your State Dental Council registration yet. It's the first step of verification.",
                    style: T.bodyMuted,
                  ),
                const Gap(12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Btn.small(
                      dp.verified ? 'View verification' : 'Go to verification',
                      kind: BtnKind.primary,
                      onPressed: () => context.go('/verify'),
                    ),
                    LinkText('Edit your dentist profile', onTap: () => context.go('/profile')),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (me.workspaces.isNotEmpty) ...[
          const Gap(12),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('Clinic workspaces', sub: 'Clinics you can manage in FMD Clinic OS.'),
                for (final w in me.workspaces)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(w.clinicName, style: T.body.copyWith(fontWeight: FontWeight.w600)),
                              Text(roleLabels[w.role] ?? w.role, style: T.small),
                            ],
                          ),
                        ),
                        LinkText(
                          'Open in Clinic OS',
                          onTap: () {
                            ref.read(activeClinicProvider.notifier).open(w.clinicId);
                            context.go('/clinic/home');
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const Gap(16),
        Btn.secondary(
          'Sign out',
          icon: 'out',
          busyLabel: 'Signing out…',
          onPressed: () async {
            await ref.read(sessionProvider.notifier).signOut();
            if (context.mounted) context.go('/welcome');
          },
        ),
      ],
    );
  }
}

/// The user's own photo with Add/Change and Remove (ProfilePhoto.tsx).
class ProfilePhotoRow extends ConsumerStatefulWidget {
  const ProfilePhotoRow({super.key, required this.me});
  final Me me;
  @override
  ConsumerState<ProfilePhotoRow> createState() => _ProfilePhotoRowState();
}

class _ProfilePhotoRowState extends ConsumerState<ProfilePhotoRow> {
  String? _error;
  bool _busy = false;

  Future<void> _pick() async {
    final source = await showModalBottomSheet<ImageSource>(
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Profile photo', style: T.cardTitle),
              const Gap(14),
              Btn('Take a photo', icon: 'camera', onPressed: () => Navigator.pop(c, ImageSource.camera)),
              const Gap(10),
              Btn.secondary('Choose from gallery', onPressed: () => Navigator.pop(c, ImageSource.gallery)),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2048, maxHeight: 2048);
    if (file == null) return;
    final name = file.name.toLowerCase();
    if (!RegExp(r'\.(jpe?g|png|webp)$').hasMatch(name)) {
      return setState(() => _error = 'Choose a photo (JPG, PNG or WebP).');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > 10 * 1024 * 1024) return setState(() => _error = 'That photo is over 10 MB. Try a smaller one.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final square = await compute(_squareJpeg, bytes);
      ref.read(sessionProvider.notifier).set(await ref.read(accountRepoProvider).uploadPhoto(square, 'photo.jpg'));
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      ref.read(sessionProvider.notifier).set(await ref.read(accountRepoProvider).removePhoto());
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.me.photoUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            OwnAvatar(me: widget.me, size: 72),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Btn.small(
                        _busy ? 'Uploading…' : (url != null ? 'Change photo' : 'Add photo'),
                        onPressed: _busy ? null : _pick,
                      ),
                      if (url != null && !_busy) LinkText('Remove', onTap: _remove),
                    ],
                  ),
                  const Gap(4),
                  Text('A square crop of a JPG, PNG or WebP, up to 10 MB.', style: T.small),
                ],
              ),
            ),
          ],
        ),
        if (_error != null) ...[const Gap(10), ErrorBox(_error)],
      ],
    );
  }
}

/// Centre square, re-encoded as JPEG (the server re-encodes again and strips EXIF/GPS).
Uint8List _squareJpeg(Uint8List bytes) {
  final src = img.decodeImage(bytes);
  if (src == null) return bytes;
  final o = img.bakeOrientation(src);
  final side = o.width < o.height ? o.width : o.height;
  final crop = img.copyCrop(o, x: (o.width - side) ~/ 2, y: (o.height - side) ~/ 2, width: side, height: side);
  return Uint8List.fromList(img.encodeJpg(side > 1024 ? img.copyResize(crop, width: 1024) : crop, quality: 88));
}

class OwnAvatar extends ConsumerWidget {
  const OwnAvatar({super.key, required this.me, this.size = 56});
  final Me me;
  final double size;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = me.photoUrl;
    final bytes = url == null ? null : ref.watch(ownPhotoProvider(url)).value;
    return Avatar(name: me.fullName, image: bytes == null ? null : MemoryImage(bytes), size: size);
  }
}
