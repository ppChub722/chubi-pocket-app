import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../core/network/api_client.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../../app_version/presentation/cubit/app_version_cubit.dart';
import '../../../app_version/presentation/pages/update_required_page.dart';
import '../../../auth/domain/user.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../connections/presentation/connection_view.dart';
import '../../../connections/presentation/cubit/connections_cubit.dart';
import '../../../preferences/page_prefs.dart';
import '../../../users/presentation/refresh_me.dart';
import '../settings_labels.dart';
import 'settings_money_page.dart' show signedInUser;

/// The settings home (0.4.1-2 P7; owner 2026-10-28 mock): the profile card,
/// "ตั้งค่า" (the four groups, each with one line of its current values),
/// "ข้อมูล" (archive, CSV export, version), then logout.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    // The card's linked-app logos (0.4.2 1b); once, then the profile /
    // connection pages keep the rows fresh.
    context.read<ConnectionsCubit>().ensureLoaded();
  }

  Future<void> _refresh() async {
    final connections = context.read<ConnectionsCubit>();
    await Future.wait([refreshMe(context), connections.load()]);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return AppPage(
      topBar: AppTopBar(title: l.settingsTitle),
      body: BlocBuilder<AuthCubit, AuthState>(
        builder: (context, state) {
          final user = signedInUser(state);
          if (user == null) return const SizedBox.shrink();
          final inset = MediaQuery.paddingOf(context);
          final changedPages = pagePrefPages
              .where((p) => p.changed(user.pagePref(p.id)))
              .length;
          return DetailPageBody(
            onRefresh: _refresh,
            physics: const AlwaysScrollableScrollPhysics(),
            topInset: inset.top + PpForgeSpacing.sm,
            bottomInset: PpForgeSpacing.huge + inset.bottom,
            hero: _profileCard(context, user),
            sections: [
              (first) => SectionCard(
                first: first,
                title: l.settingsSectionSettings,
                children: [
                  SettingsGroupRow(
                    icon: AppIcons.colorPicker,
                    label: l.settingsSectionApp,
                    summary: appSummary(context, l),
                    onTap: () => context.push('/settings/app'),
                  ),
                  SettingsGroupRow(
                    icon: AppIcons.currency,
                    label: l.settingsSectionMoney,
                    summary: moneySummary(l, user),
                    onTap: () => context.push('/settings/money'),
                  ),
                  SettingsGroupRow(
                    icon: AppIcons.notifications,
                    label: l.settingsNotifications,
                    summary: notificationsSummary(l, user),
                    onTap: () => context.push('/settings/notifications'),
                  ),
                  SettingsGroupRow(
                    icon: AppIcons.filter,
                    label: l.settingsGroupPagePrefs,
                    summary: l.settingsPagePrefsChangedSummary(changedPages),
                    onTap: () => context.push('/settings/page-prefs'),
                  ),
                ],
              ),
              (first) => SectionCard(
                first: first,
                title: l.settingsSectionData,
                children: [
                  PpForgeDetailRow(
                    leading: const PpForgeIcon(AppIcons.archive),
                    label: l.settingsArchived,
                    helper: l.settingsArchivedHint,
                    showChevron: true,
                    // Inside the settings tab, like the other groups.
                    onTap: () => context.push('/archived'),
                  ),
                  PpForgeDetailRow(
                    leading: const PpForgeIcon(AppIcons.download),
                    label: l.settingsExportCsv,
                    comingSoon: true,
                  ),
                  const _VersionRow(),
                  const _UpdateRow(),
                ],
              ),
            ],
            manage: DangerRow(
              icon: AppIcons.logout,
              label: l.settingsLogout,
              onTap: () => _confirmLogout(context),
            ),
          );
        },
      ),
    );
  }

  Widget _profileCard(BuildContext context, User user) {
    // Tint = my colour 1 (0.4.2 1b profile colours).
    final tint = ProfileColors.main(
      user.avatar,
      palette: Theme.of(context).extension<PpForgeColors>()!,
      surface: Theme.of(context).colorScheme.surface,
    );
    return PpForgeHeroCard(
      style: HeroStyle.tinted(color: tint, glyph: AppIcons.profile),
      onTap: () => context.push('/settings/profile'),
      content: [
        HeroIdentity(
          icon: Avatar(user.avatar, size: 40),
          name: Text(user.displayName),
          fact: Text(
            [
              '@${user.username}',
              if (user.email?.isNotEmpty ?? false) user.email!,
            ].join(' | '),
          ),
          // Third line: the logos of the linked apps only.
          description: BlocBuilder<ConnectionsCubit, ConnectionsState>(
            buildWhen: (a, b) => a.items != b.items,
            builder: (context, s) {
              final logos = linkedLogos(s.items ?? const []);
              return logos.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: PpForgeSpacing.xs),
                      child: ProviderLogoStrip(logos: logos),
                    );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final l = AppLocalizations.of(context)!;
    final ok = await showConfirmDialog(
      context,
      title: l.settingsLogoutDialogTitle,
      message: l.settingsLogoutDialogBody,
      confirmLabel: l.settingsLogout,
      destructive: true,
    );
    if (ok && context.mounted) await context.read<AuthCubit>().logout();
  }
}

/// Only while a newer build is out: the way to update after the snack's ✕.
class _UpdateRow extends StatelessWidget {
  const _UpdateRow();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppVersionCubit?>()?.state;
    if (state?.status != AppVersionStatus.updateAvailable) {
      return const SizedBox.shrink();
    }
    final l = AppLocalizations.of(context)!;
    void update() => openAppDownload(context, state!.info.downloadUrl);
    return PpForgeDetailRow(
      leading: const PpForgeIcon(AppIcons.download),
      label: l.appUpdateAvailable,
      trailing: PpForgeButton(
        label: l.appUpdateAvailableAction,
        onPressed: update,
        variant: PpForgeButtonVariant.text,
        size: PpForgeButtonSize.control,
      ),
      onTap: update,
    );
  }
}

class _VersionRow extends StatefulWidget {
  const _VersionRow();

  @override
  State<_VersionRow> createState() => _VersionRowState();
}

class _VersionRowState extends State<_VersionRow> {
  final _counter = TapUnlockCounter();
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform()
        .then((info) {
          if (mounted) {
            setState(
              () => _version =
                  '${info.version} (${ApiClient.releaseBuild(info.buildNumber)})',
            );
          }
        })
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return PpForgeDetailRow(
      leading: const PpForgeIcon(AppIcons.info),
      label: l.settingsAppVersion,
      trailing: Text(_version),
      onTap: () {
        if (_counter.register()) context.push('/dev');
      },
    );
  }
}
