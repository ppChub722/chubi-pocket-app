import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/shell/app_page.dart';
import '../../../../app/shell/app_top_bar.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../../ui/ui.dart';
import '../../data/contacts_repository.dart';
import '../../domain/contact.dart';
import '../cubit/contacts_cubit.dart';

class ContactFormPage extends StatefulWidget {
  const ContactFormPage({
    required this.linkRequestId,
    this.editingId,
    this.lockedDisplayName,
    this.lockedEmail,
    super.key,
  });

  final String? editingId;

  final String linkRequestId;

  final String? lockedDisplayName;
  final String? lockedEmail;

  @override
  State<ContactFormPage> createState() => _ContactFormPageState();
}

enum _Field { phone, description, note }

class _ContactFormPageState extends State<ContactFormPage>
    with EditModeMixin<ContactFormPage, _LinkDraft> {
  final _phone = TextEditingController();
  final _description = TextEditingController();
  final _note = TextEditingController();

  /// Name and email come from the other person's account: shown, locked.
  String _name = '';
  String _email = '';

  bool _loading = false;

  Contact? _existing;

  bool get _isLinkExisting => widget.editingId != null;
  bool get _isLinkCreate => !_isLinkExisting;

  @override
  void initState() {
    super.initState();
    initDraft(const _LinkDraft(), editing: true);
    if (_isLinkExisting) {
      _loadExisting();
    } else {
      _name = widget.lockedDisplayName ?? '';
      _email = widget.lockedEmail ?? '';
    }
  }

  @override
  bool get leaveOnCancel => true;

  @override
  void onDraftRestored() {
    _sync(_phone, working.phone);
    _sync(_description, working.description);
    _sync(_note, working.note);
  }

  void _sync(TextEditingController c, String v) {
    if (c.text != v) c.text = v;
  }

  void _onText(_Field f, String v) => applyTextChange(f, switch (f) {
    _Field.phone => working.copyWith(phone: v),
    _Field.description => working.copyWith(description: v),
    _Field.note => working.copyWith(note: v),
  });

  Future<void> _loadExisting() async {
    setState(() => _loading = true);
    try {
      final c = (await context.read<ContactsRepository>().get(
        widget.editingId!,
      )).contact;
      if (!mounted) return;
      _existing = c;
      _name = c.name;
      _email = c.email ?? '';
      final d = _LinkDraft(
        phone: c.phone ?? '',
        description: c.description ?? '',
        note: c.note ?? '',
      );
      rebaseEdit(original: d, working: d);
    } on ApiException catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    commitTextSession();
    if (_name.trim().isEmpty) {
      showPpForgeSnackBar(
        context,
        AppLocalizations.of(context)!.contactNameRequired,
        tone: Tone.danger,
      );
      return;
    }
    final cubit = context.read<ContactsCubit>();
    final w = working;
    setSaving(true);
    String? orNull(String v) => v.trim().isEmpty ? null : v.trim();
    final phone = orNull(w.phone);
    final description = orNull(w.description);
    final note = orNull(w.note);
    try {
      if (_isLinkExisting) {
        await cubit.linkExistingFromRequest(
          widget.linkRequestId,
          widget.editingId!,
          phone: phone,
          description: description,
          note: note,
        );
        if (!mounted) return;
        commitSaved(w);
        context.pushReplacement('/contacts/${widget.editingId!}');
      } else {
        final res = await cubit.createLinkedFromRequest(
          widget.linkRequestId,
          phone: phone,
          description: description,
          note: note,
        );
        if (!mounted) return;
        commitSaved(w);
        final id = res.contact?.id;
        if (id != null) context.pushReplacement('/contacts/$id');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setSaving(false);
      final m = pageMessenger;
      m != null ? showErrorSnackBarOn(m, e) : showErrorSnackBar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final title = _isLinkCreate
        ? l.contactLinkCreateTitle
        : l.contactLinkExistingTitle;
    final lockedHelper = l.contactLinkedLockedHint;
    final loadingExisting = _loading && _isLinkExisting && _existing == null;
    final name2 = _name.isEmpty ? '…' : _name;
    return editScope(
      AppPage(
        topBar: AppTopBar(
          title: title,
          showBack: true,
          editing: isEditing,
          onBack: handleBack,
        ),
        // First load (linking an existing contact): the template's detail
        // skeleton, never a spinner; it clears the floating bar itself.
        body: loadingExisting
            ? const DetailPageSkeleton()
            : Builder(
                builder: (context) => DetailPageBody(
                  // a form over a link request: nothing to reload
                  onRefresh: null,
                  bottomInset:
                      PpForgeSpacing.huge +
                      MediaQuery.paddingOf(context).bottom,
                  hero: PpForgeMessage(
                    tone: Tone.info,
                    message: _isLinkExisting
                        ? l.contactLinkBannerExisting(name2)
                        : l.contactLinkBannerNew(name2),
                  ),
                  sections: [
                    (first) => SectionCard(
                      first: first,
                      children: [
                        PpForgeDetailRow(
                          label: l.commonName,
                          locked: true,
                          helper: lockedHelper,
                          trailing: PpForgeText(_name),
                        ),
                        DetailStacked(
                          label: l.commonDescription,
                          child: PpForgeInput.inline(
                            editing: true,
                            controller: _description,
                            hint: l.contactDescriptionHint,
                            maxLines: 3,
                            maxLength: TextLimits.description,
                            onChanged: (v) => _onText(_Field.description, v),
                          ),
                        ),
                        PpForgeDetailRow(
                          label: l.contactEmailLabel,
                          locked: true,
                          helper: lockedHelper,
                          trailing: _email.isEmpty
                              ? DetailPlaceholder(l.contactFieldNotSet)
                              : PpForgeText(_email),
                        ),
                        DetailStacked(
                          label: l.contactPhoneLabel,
                          child: PpForgeInput.inline(
                            editing: true,
                            controller: _phone,
                            maxLength: TextLimits.phone,
                            keyboardType: TextInputType.phone,
                            onChanged: (v) => _onText(_Field.phone, v),
                          ),
                        ),
                        DetailStacked(
                          label: l.commonNote,
                          child: PpForgeInput.inline(
                            editing: true,
                            controller: _note,
                            hint: l.contactNoteHint,
                            maxLines: 3,
                            maxLength: TextLimits.note,
                            onChanged: (v) => _onText(_Field.note, v),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        bottomBar: loadingExisting
            ? null
            : editActionBar(
                onSave: _submit,
                needsChange: false,
                saveLabel: l.contactLinkSave,
              ),
      ),
    );
  }

  @override
  void dispose() {
    _phone.dispose();
    _description.dispose();
    _note.dispose();
    super.dispose();
  }
}

/// The fields this page writes (name and email are the other account's).
class _LinkDraft extends Equatable {
  const _LinkDraft({this.phone = '', this.description = '', this.note = ''});

  final String phone;
  final String description;
  final String note;

  _LinkDraft copyWith({String? phone, String? description, String? note}) =>
      _LinkDraft(
        phone: phone ?? this.phone,
        description: description ?? this.description,
        note: note ?? this.note,
      );

  @override
  List<Object?> get props => [phone, description, note];
}
