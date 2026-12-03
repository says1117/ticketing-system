// live job details. all writes go through the repository so permissions, stock
// reservations and history follow the same rules as the main page.
import 'dart:async';

// lsicompapp imports material.dart in all of its pages; staying consistent.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/ticketing_repository.dart';
import '../models/comment.dart';
import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/job.dart';
import '../rules/permissions.dart';
import 'closed_job_logic.dart';
import 'form_fields.dart';
import 'job_form.dart';
import 'page_logic.dart';
import 'remake_form.dart';
import 'remake_logic.dart';

Future<void> showJobPopup(
  BuildContext context, {
  required TicketingRepository repository,
  required NameOf nameOf,
  required String jobId,
  Map<String, String> people = const {},
  void Function(Job)? onEditJob,
  Future<void> Function(Job)? onCreateRemake,
  String notice = '',
}) =>
    showDialog<void>(
      context: context,
      builder: (context) {
        final phone = MediaQuery.sizeOf(context).width < 900;
        final popup = _JobPopupHost(
            repository: repository,
            nameOf: nameOf,
            jobId: jobId,
            people: people,
            onEditJob: onEditJob,
            onCreateRemake: onCreateRemake,
            notice: notice);
        return phone
            ? Dialog.fullscreen(child: popup)
            : Dialog(
                insetPadding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: 620, maxHeight: 820),
                  child: popup,
                ),
              );
      },
    );

// opens another job inside the same popup, with a message for its footer
typedef OpenJobInPopup = void Function(String jobId, String notice);

// one popup for the whole visit. following "Remake of" / "Remade as", or
// creating a remake, swaps the job shown here instead of stacking another
// dialog on top, and a back arrow returns to the job before. the X closes the
// popup in one go; the phone's back gesture steps back through the jobs first.
class _JobPopupHost extends StatefulWidget {
  const _JobPopupHost({
    required this.repository,
    required this.nameOf,
    required this.jobId,
    required this.people,
    required this.onEditJob,
    required this.onCreateRemake,
    required this.notice,
  });

  final TicketingRepository repository;
  final NameOf nameOf;
  final String jobId;
  final Map<String, String> people;
  final void Function(Job)? onEditJob;
  final Future<void> Function(Job)? onCreateRemake;
  final String notice;

  @override
  State<_JobPopupHost> createState() => _JobPopupHostState();
}

// one step in the popup: a job, or the Edit / Create remake form for one
class _View {
  const _View(this.jobId, {this.notice = '', this.form, this.remake = false});
  final String jobId;
  final String notice;
  // the job being edited or remade; null for the job's own view
  final Job? form;
  final bool remake;

  _View withNotice(String notice) =>
      _View(jobId, notice: notice, form: form, remake: remake);
}

class _JobPopupHostState extends State<_JobPopupHost> {
  // what was shown in this popup, oldest first
  late final List<_View> _trail = [_View(widget.jobId, notice: widget.notice)];

  TicketingRepository get repo => widget.repository;

  void _open(String jobId, String notice) => setState(() {
        // a message belongs to the moment it was shown; don't replay it on back
        _trail[_trail.length - 1] = _trail.last.withNotice('');
        // going to a job already on the trail goes back to it rather than
        // stacking it again (e.g. Remade as -> Remake of -> the same job)
        final seen =
            _trail.indexWhere((v) => v.form == null && v.jobId == jobId);
        if (seen >= 0) {
          _trail.removeRange(seen + 1, _trail.length);
          _trail[seen] = _View(jobId, notice: notice);
        } else {
          _trail.add(_View(jobId, notice: notice));
        }
      });

  // Edit and Create remake replace the job's details with the form
  void _showForm(Job job, bool remake) => setState(() {
        _trail[_trail.length - 1] = _trail.last.withNotice('');
        _trail.add(_View(job.jobId, form: job, remake: remake));
      });

  // back from a form to its job, with what happened
  void _closeForm(String notice) => setState(() {
        _trail.removeLast();
        _trail[_trail.length - 1] = _trail.last.withNotice(notice);
      });

  Future<void> _remakeSaved(Job remake) async {
    var message = 'Created remake ${remake.jobId}.';
    try {
      message = RemakeDraft.outcomeMessage(remake, await repo.stockFor(remake));
    } catch (_) {
      // the remake is saved either way; its view shows the live state
    }
    if (!mounted) return;
    setState(() => _trail.removeLast());
    _open(remake.jobId, message);
  }

  void _back() {
    if (_trail.length > 1) setState(() => _trail.removeLast());
  }

  String? get _backTo {
    if (_trail.length < 2) return null;
    final before = _trail[_trail.length - 2];
    return before.jobId;
  }

  @override
  Widget build(BuildContext context) {
    final view = _trail.last;
    final canGoBack = _trail.length > 1;
    final Widget body;
    if (view.form != null && view.remake) {
      body = RemakeForm(
        key: ValueKey('remake-${view.jobId}'),
        repository: repo,
        nameOf: widget.nameOf,
        people: widget.people,
        job: view.form!,
        fullScreen: true,
        onDone: (remake) =>
            remake == null ? _closeForm('') : _remakeSaved(remake),
      );
    } else if (view.form != null) {
      body = JobForm(
        key: ValueKey('edit-${view.jobId}'),
        repository: repo,
        nameOf: widget.nameOf,
        people: widget.people,
        job: view.form,
        fullScreen: true,
        onDone: (saved) =>
            _closeForm(saved == null ? '' : 'Saved your changes.'),
      );
    } else {
      body = JobPopup(
        key: ValueKey(view.jobId),
        repository: repo,
        nameOf: widget.nameOf,
        jobId: view.jobId,
        people: widget.people,
        onEditJob: widget.onEditJob,
        onCreateRemake: widget.onCreateRemake,
        notice: view.notice,
        onOpenJob: _open,
        onShowForm: _showForm,
        onBack: canGoBack ? _back : null,
        backTo: _backTo,
      );
    }
    return PopScope(
      canPop: !canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: body,
    );
  }
}

class JobPopup extends StatefulWidget {
  const JobPopup(
      {super.key,
      required this.repository,
      required this.nameOf,
      required this.jobId,
      this.people = const {},
      this.onEditJob,
      this.onCreateRemake,
      this.notice = '',
      this.onOpenJob,
      this.onShowForm,
      this.onBack,
      this.backTo});

  final TicketingRepository repository;
  final NameOf nameOf;
  final String jobId;
  final Map<String, String> people;
  final void Function(Job)? onEditJob;
  // replaces the built-in remake form; permissions still decide if it shows.
  final Future<void> Function(Job)? onCreateRemake;
  // shown in the footer when the popup opens, e.g. the result of a remake
  final String notice;
  // set by the popup's host: open a related job in place, and go back to the
  // job before (backTo is its id, for the back button's tooltip)
  final OpenJobInPopup? onOpenJob;
  // set by the host: show the Edit (remake: false) or Create remake form in
  // place of this job's details
  final void Function(Job job, bool remake)? onShowForm;
  final VoidCallback? onBack;
  final String? backTo;

  @override
  State<JobPopup> createState() => _JobPopupState();
}

class _JobPopupState extends State<JobPopup> {
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _comment = TextEditingController();
  Job? _job;
  List<Comment> _comments = [];
  Map<String, InventoryItem> _inventory = {};
  bool _loaded = false;
  bool _inventoryLoaded = false;
  bool _commentsLoaded = false;
  // a failed job's remake ticket, watched live for the Failure section
  StreamSubscription<Job?>? _remakeSubscription;
  String? _watchedRemakeId;
  Job? _remake;
  bool _remakeLoaded = false;
  bool _busy = false;
  bool _showProgress = false;
  String _error = '';
  String _notice = '';
  String? _editingId;

  TicketingRepository get repo => widget.repository;
  ThemeData get theme => Theme.of(context);
  Color get accent => theme.secondaryHeaderColor;

  @override
  void initState() {
    super.initState();
    _notice = widget.notice;
    void error(Object _) {
      if (mounted) {
        setState(() => _error =
            'Couldn\'t load job details. Close and reopen to try again.');
      }
    }

    _subscriptions.add(repo.watchJob(widget.jobId).listen((job) {
      if (mounted) {
        setState(() {
          _job = job;
          _loaded = true;
        });
        _watchRemake(job?.remadeAs);
      }
    }, onError: error));
    _subscriptions.add(repo.watchInventory().listen((items) {
      if (mounted) {
        setState(() {
          _inventory = {for (final item in items) item.id: item};
          _inventoryLoaded = true;
        });
      }
    }, onError: error));
    _subscriptions
        .add(repo.watchCommentsForJob(widget.jobId).listen((comments) {
      if (mounted) {
        setState(() {
          _comments = comments;
          _commentsLoaded = true;
        });
      }
    }, onError: error));
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _remakeSubscription?.cancel();
    _comment.dispose();
    super.dispose();
  }

  // follows the job's remadeAs. it's set once, when the job fails, which can
  // happen while this popup is open, so the watch starts whenever it appears.
  void _watchRemake(String? remakeId) {
    if (remakeId == _watchedRemakeId) return;
    _remakeSubscription?.cancel();
    _watchedRemakeId = remakeId;
    _remake = null;
    _remakeLoaded = false;
    if (remakeId == null) return;
    _remakeSubscription = repo.watchJob(remakeId).listen((remake) {
      if (mounted) {
        setState(() {
          _remake = remake;
          _remakeLoaded = true;
        });
      }
    }, onError: (Object _) {
      if (mounted) setState(() => _remakeLoaded = true);
    });
  }

  String _time(DateTime? value) => value == null
      ? '—'
      : DateFormat('MMM d, y, h:mm a').format(value.toLocal());

  Future<void> _run(Future<void> Function() action, String notice,
      {bool showProgress = true}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _showProgress = showProgress;
      _error = '';
      _notice = '';
    });
    try {
      await action();
      if (mounted) setState(() => _notice = notice);
    } on TicketingException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Something went wrong. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String message, String action,
          {String? subject, IconData? icon, bool danger = false}) =>
      showTicketingConfirm(context,
          title: title,
          message: message,
          action: action,
          subject: subject,
          icon: icon,
          danger: danger);

  Future<void> _unclaim(Job job, String uid) async {
    final last = job.claimers.length == 1;
    if (!await _confirm(
            'Unclaim ${widget.nameOf(uid)}?',
            last
                ? 'Nobody else is on this job. It returns to Requested and its parts go back to inventory.'
                : 'The job stays in progress with the other claimers.',
            'Unclaim',
            subject: job.jobName,
            icon: Icons.person_remove_outlined) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await repo.unclaim(job.jobId, claimerUid: uid);
    },
        last
            ? 'Returned to Requested. Parts were returned to inventory.'
            : 'Removed ${widget.nameOf(uid)} from the job.');
  }

  Future<void> _chooseUnclaim(Job job) async {
    var uid = repo.user.uid;
    if (repo.user.isAdmin) {
      final picked = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
                title: const Text('Choose a claimer to remove'),
                children: [
                  for (final claimer in job.claimers.keys)
                    SimpleDialogOption(
                        key: Key('popup-unclaim-$claimer'),
                        onPressed: () => Navigator.pop(context, claimer),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(widget.nameOf(claimer)))),
                ],
              ));
      if (picked == null || !mounted) return;
      uid = picked;
    }
    await _unclaim(job, uid);
  }

  // claimers bring teammates onto the job. people is every active scholar;
  // there can be many, so the list is searchable.
  Future<void> _addClaimer(Job job) async {
    final choices = (widget.people.entries
        .where((e) => !job.isClaimedBy(e.key))
        .toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase())));
    var query = '';
    final picked = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(builder: (context, setDialog) {
              final shown = choices
                  .where((e) => e.value
                      .toLowerCase()
                      .contains(query.trim().toLowerCase()))
                  .toList();
              return AlertDialog(
                title: const Text('Add a scholar to this job'),
                content: SizedBox(
                    width: 400,
                    height: 360,
                    child: Column(children: [
                      TextField(
                          key: const Key('popup-add-claimer-search'),
                          autofocus: true,
                          decoration: const InputDecoration(
                              hintText: 'Search by name',
                              prefixIcon: Icon(Icons.search)),
                          onChanged: (v) => setDialog(() => query = v)),
                      const SizedBox(height: 8),
                      Expanded(
                          child: shown.isEmpty
                              ? const Center(
                                  child: Text('No other scholars match.'))
                              : ListView(children: [
                                  for (final e in shown)
                                    ListTile(
                                        key: Key('popup-add-claimer-${e.key}'),
                                        minVerticalPadding: 12,
                                        title: Text(e.value),
                                        onTap: () =>
                                            Navigator.pop(context, e.key)),
                                ])),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close')),
                ],
              );
            }));
    if (picked == null || !mounted) return;
    await _run(() async {
      await repo.addClaimer(job.jobId, picked);
    }, 'Added ${widget.nameOf(picked)} to the job.');
  }

  Future<void> _cancel(Job job) async {
    if (!await _confirm(
            'Cancel ${job.jobId}?',
            job.status == JobStatus.inProgress
                ? 'This closes the job and returns all its held parts to inventory.'
                : 'This closes the request. No parts have been taken from inventory.',
            'Cancel job',
            subject: job.jobName,
            icon: Icons.block,
            danger: true) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await repo.cancel(job.jobId);
    }, 'Job cancelled. Any held parts were returned to inventory.');
  }

  Future<void> _complete(Job job) async {
    if (!await _confirm(
            'Complete ${job.jobId}?',
            'Mark the assembly as completed. Its parts stay with the arm; inventory does not change.',
            'Complete',
            subject: job.jobName,
            icon: Icons.check_circle_outline) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await repo.complete(job.jobId);
    }, 'Job completed.');
  }

  Future<void> _edit(Job job) async {
    if (widget.onEditJob != null) {
      widget.onEditJob!(job);
      return;
    }
    if (widget.onShowForm != null) return widget.onShowForm!(job, false);
    await _run(() async {
      await showJobForm(context,
          repository: repo,
          nameOf: widget.nameOf,
          people: widget.people,
          job: job);
    }, '', showProgress: false);
  }

  // the remake form by default; onCreateRemake replaces it. after saving, the
  // popup switches to the remake with the result (claimed by you, or waiting
  // in Requested and what's short); back returns to this job, now Failed.
  Future<void> _createRemake(Job job) async {
    if (widget.onCreateRemake != null) return widget.onCreateRemake!(job);
    if (widget.onShowForm != null) return widget.onShowForm!(job, true);
    final remake = await showRemakeForm(context,
        repository: repo,
        nameOf: widget.nameOf,
        people: widget.people,
        job: job);
    if (remake == null || !mounted) return;
    // the navigator outlives this popup, so the next one opens from it
    final navigator = Navigator.of(context);
    var message = 'Created remake ${remake.jobId}.';
    try {
      message = RemakeDraft.outcomeMessage(remake, await repo.stockFor(remake));
    } catch (_) {
      // the remake is saved either way; its popup shows the live state
    }
    if (!mounted) return;
    if (widget.onOpenJob != null) {
      return widget.onOpenJob!(remake.jobId, message);
    }
    navigator.pop();
    showJobPopup(navigator.context,
        repository: repo,
        nameOf: widget.nameOf,
        people: widget.people,
        jobId: remake.jobId,
        onEditJob: widget.onEditJob,
        notice: message);
  }

  void _related(String id) => widget.onOpenJob != null
      ? widget.onOpenJob!(id, '')
      : showJobPopup(context,
          repository: repo,
          nameOf: widget.nameOf,
          people: widget.people,
          jobId: id,
          onEditJob: widget.onEditJob,
          onCreateRemake: widget.onCreateRemake);

  // ---- look ----
  // laid out like lsicompapp's inventory item sheet: a label column with a
  // blue icon, the value beside it, and a hairline between rows. colors come
  // from the theme only, so every lsicompapp theme works.

  FormStyle get _style => FormStyle.of(context);
  TextStyle get _text => _style.text;
  TextStyle get _muted => _style.muted;
  TextStyle get _label => (theme.primaryTextTheme.labelMedium ?? _text)
      .copyWith(fontSize: 13, color: accent);
  Color get _line => theme.dividerColor.withValues(alpha: 0.14);

  // a titled group. trailing sits on the title line (e.g. "Add scholar").
  Widget _section(String title,
          {required Widget child, Widget? trailing, Key? key}) =>
      Padding(
        key: key,
        padding: const EdgeInsets.only(top: 22),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 36,
            child: Row(children: [
              Expanded(
                  child: Text(title,
                      style: _text.copyWith(
                          fontSize: 15, fontWeight: FontWeight.w700))),
              if (trailing != null) trailing,
            ]),
          ),
          const SizedBox(height: 6),
          child,
        ]),
      );

  // rows inside one outlined box, split by hairlines
  Widget _panel(List<Widget> rows, {Color? tint}) => Container(
        decoration: BoxDecoration(
          color: (tint ?? theme.canvasColor)
              .withValues(alpha: tint == null ? 0.35 : 0.07),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: tint?.withValues(alpha: 0.5) ??
                  theme.dividerColor.withValues(alpha: 0.22)),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: _line),
            rows[i],
          ],
        ]),
      );

  // icon + label on the left, value on the right
  Widget _row(IconData icon, String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          SizedBox(
            width: MediaQuery.sizeOf(context).width < 500 ? 132 : 150,
            child: Row(children: [
              Icon(icon, size: 17, color: accent),
              const SizedBox(width: 10),
              Flexible(
                  child: Text(label,
                      style: _label, overflow: TextOverflow.ellipsis)),
            ]),
          ),
          Expanded(child: value),
        ]),
      );

  Widget _value(String text, {Color? color}) =>
      Text(text, style: _text.copyWith(color: color));

  Widget _pill(String text, Color color, {IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.7)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5)
          ],
          Text(text,
              style: _text.copyWith(
                  fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ]),
      );

  (IconData, Color) _statusLook(JobStatus s) => switch (s) {
        JobStatus.requested => (Icons.hourglass_empty, theme.hintColor),
        JobStatus.inProgress => (Icons.build_outlined, accent),
        JobStatus.completed => (Icons.check_circle_outline, Colors.green),
        JobStatus.cancelled => (Icons.block, theme.hintColor),
        JobStatus.remade => (Icons.error_outline, Colors.redAccent),
      };

  // same colors as the Priority column on the main page
  Color _priorityColor(JobPriority p) => switch (p) {
        JobPriority.high => Colors.redAccent,
        JobPriority.medium => Colors.orangeAccent,
        JobPriority.low => Colors.green,
      };

  Widget _avatar(String uid, {double size = 24}) {
    final initials = widget
        .nameOf(uid)
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w[0]))
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          shape: BoxShape.circle, color: accent.withValues(alpha: 0.22)),
      child: Text(initials.isEmpty ? '?' : initials,
          style: _text.copyWith(
              fontSize: size * 0.4,
              fontWeight: FontWeight.w700,
              color: accent)),
    );
  }

  Widget _person(String uid) => Row(mainAxisSize: MainAxisSize.min, children: [
        _avatar(uid),
        const SizedBox(width: 8),
        Flexible(
            child: Text(widget.nameOf(uid),
                style: _text, overflow: TextOverflow.ellipsis)),
      ]);

  // primary: filled accent (lsicompapp's main button). danger: red text.
  Widget _button(String label, String key, VoidCallback action,
      {String? reason,
      bool primary = false,
      bool danger = false,
      IconData? icon}) {
    final onPressed = _busy || reason != null ? null : action;
    final child = Text(label);
    final Widget button = primary
        ? FilledButton(
            key: Key(key),
            style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
                textStyle: _text.copyWith(fontWeight: FontWeight.w600)),
            onPressed: onPressed,
            child: child)
        : icon != null
            ? TextButton.icon(
                key: Key(key),
                style: TextButton.styleFrom(
                    foregroundColor: danger ? Colors.redAccent : accent,
                    minimumSize: const Size(44, 36),
                    textStyle: _text.copyWith(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                onPressed: onPressed,
                icon: Icon(icon, size: 17),
                label: child)
            : TextButton(
                key: Key(key),
                style: TextButton.styleFrom(
                    foregroundColor: danger ? Colors.redAccent : accent,
                    minimumSize: const Size(44, 44),
                    textStyle: _text.copyWith(fontWeight: FontWeight.w600)),
                onPressed: onPressed,
                child: child);
    return Tooltip(message: reason ?? label, child: button);
  }

  Widget _iconButton(
          IconData icon, String tooltip, String key, VoidCallback action) =>
      IconButton(
        key: Key(key),
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        iconSize: 18,
        color: theme.hintColor,
        onPressed: _busy ? null : action,
        icon: Icon(icon),
      );

  // a small headed table: part, where it's kept, how many
  Widget _parts(Map<String, int> parts) {
    final head = _muted.copyWith(fontSize: 12, fontWeight: FontWeight.w600);
    return _panel([
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: Row(children: [
          Expanded(child: Text('Part', style: head)),
          Text('Qty', style: head),
        ]),
      ),
      for (final entry in parts.entries)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(children: [
            PartThumbnail(url: _inventory[entry.key]?.url ?? '', size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        _inventory[entry.key]?.name ??
                            'Unavailable part (${entry.key})',
                        style: _text.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Wrap(spacing: 14, children: [
                      Text('#${_inventory[entry.key]?.itemNumber ?? '—'}',
                          style: _muted.copyWith(fontSize: 12)),
                      Text(
                          'Location: ${_inventory[entry.key]?.location.isNotEmpty == true ? _inventory[entry.key]!.location : '—'}',
                          style: _muted.copyWith(fontSize: 12)),
                    ]),
                  ]),
            ),
            const SizedBox(width: 8),
            Text('× ${entry.value}',
                style: _text.copyWith(fontWeight: FontWeight.w700)),
          ]),
        ),
    ]);
  }

  Widget _commentTile(Comment comment) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _avatar(comment.author, size: 30)),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 12),
              decoration: BoxDecoration(
                color: theme.canvasColor.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _line),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Wrap(
                            spacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(widget.nameOf(comment.author),
                                  style: _text.copyWith(
                                      fontWeight: FontWeight.w700)),
                              Text(
                                  '${_time(comment.timestamp)}${comment.editedAt == null ? '' : ' (edited)'}',
                                  style: _muted.copyWith(fontSize: 12)),
                            ]),
                      ),
                      if (Permissions.canEditComment(repo.user, comment) ==
                          null)
                        _iconButton(Icons.edit_outlined, 'Edit comment',
                            'comment-edit-${comment.id}', () {
                          setState(() {
                            _editingId = comment.id;
                            _comment.text = comment.text;
                          });
                        }),
                      if (Permissions.canDeleteComment(repo.user, comment) ==
                          null)
                        _iconButton(Icons.delete_outline, 'Delete comment',
                            'comment-delete-${comment.id}', () async {
                          if (!await _confirm(
                                  'Delete comment?',
                                  'This removes the comment permanently.',
                                  'Delete',
                                  icon: Icons.delete_outline,
                                  danger: true) ||
                              !mounted) {
                            return;
                          }
                          await _run(() async {
                            await repo.deleteComment(comment.id);
                            if (mounted && _editingId == comment.id) {
                              _editingId = null;
                              _comment.clear();
                            }
                          }, 'Comment deleted.');
                        }),
                    ]),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: SelectableText(comment.text, style: _text),
                    ),
                  ]),
            ),
          ),
        ]),
      );

  Widget _commentsSection(Job job) {
    final reason = Permissions.canComment(repo.user, job);
    final editing = _editingId != null;
    // an author's existing comment remains editable even if job membership changes.
    final canWrite = editing || reason == null;
    return _section('Comments',
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!_commentsLoaded)
            const LinearProgressIndicator()
          else if (_comments.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('No comments yet.', style: _muted),
            ),
          for (final comment in _comments) _commentTile(comment),
          if (canWrite) ...[
            const SizedBox(height: 4),
            TextField(
                key: const Key('popup-comment'),
                controller: _comment,
                enabled: !_busy,
                minLines: 2,
                maxLines: 5,
                maxLength: Comment.maxLength,
                style: _text,
                decoration: InputDecoration(
                    labelText: editing ? 'Edit your comment' : 'Add a comment',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8))),
                onChanged: (_) => setState(() {})),
            Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (editing)
                    _button('Discard edit', 'popup-discard-comment', () {
                      setState(() {
                        _editingId = null;
                        _comment.clear();
                      });
                    }),
                  _button(editing ? 'Save comment' : 'Post comment',
                      'popup-post-comment', () async {
                    final text = _comment.text;
                    final id = _editingId;
                    await _run(() async {
                      if (id == null) {
                        await repo.addComment(job.jobId, text);
                      } else {
                        await repo.editComment(id, text);
                      }
                      if (mounted) {
                        _comment.clear();
                        _editingId = null;
                      }
                    }, editing ? 'Comment saved.' : 'Comment posted.');
                  },
                      icon: Icons.send_outlined,
                      reason: _comment.text.trim().isEmpty
                          ? 'Write a comment first.'
                          : null),
                ]),
          ] else
            Text(reason, style: _muted),
        ]));
  }

  Widget _details(Job job) {
    final overdue = PageLogic.isOverdue(job, DateTime.now());
    final priority = job.priority;
    return ListView(
      key: const Key('popup-details'),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      children: [
        _section('Details',
            child: _panel([
              _row(
                  Icons.person_outline,
                  'Requested by',
                  Align(
                      alignment: Alignment.centerLeft,
                      child: _person(job.requestedBy))),
              _row(Icons.schedule, 'Date requested',
                  _value(_time(job.createdAt))),
              _row(
                  Icons.event_outlined,
                  'Due date',
                  Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _value(DateFormat('MMM d, y').format(job.neededBy),
                            color: overdue ? Colors.redAccent : null),
                        if (overdue) _pill('Overdue', Colors.redAccent),
                      ])),
              _row(
                  Icons.flag_outlined,
                  'Priority',
                  Align(
                      alignment: Alignment.centerLeft,
                      child: priority == null
                          ? _value(PageLogic.priorityLabel(null),
                              color: theme.hintColor)
                          : _pill(PageLogic.priorityLabel(priority),
                              _priorityColor(priority)))),
              if (job.status != JobStatus.requested)
                _row(Icons.how_to_reg_outlined, 'Date claimed',
                    _value(_time(job.claimedAt))),
              // when it closed. a failed job's date comes from its remake ticket
              if (ClosedJobLogic.closedOn(job, FailureDetails.of(job, _remake))
                  case (final label, final date))
                _row(_statusLook(job.status).$1, label, _value(_time(date))),
            ])),
        // a failed job leads with what failed, right under its details
        if (job.status == JobStatus.remade) _failureSection(job),
        if (job.status != JobStatus.requested)
          // "Claimed by" while open, "Scholars" once closed (closed_job_logic.dart)
          _section(ClosedJobLogic.peopleHeading(job),
              trailing: job.status == JobStatus.inProgress &&
                      Permissions.canAddClaimer(repo.user, job, '') == null
                  ? _button('Add scholar', 'popup-add-claimer',
                      () => _addClaimer(job),
                      icon: Icons.person_add_alt_1_outlined,
                      reason: widget.people.keys.every(job.isClaimedBy)
                          ? 'Everyone on the scholar list is already on this job.'
                          : null)
                  : null,
              child: job.claimers.isEmpty
                  ? Text(
                      job.isOpen ? 'No claimers.' : 'Nobody was on this job.',
                      style: _muted)
                  : Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final uid in job.claimers.keys)
                        Container(
                          padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color:
                                    theme.dividerColor.withValues(alpha: 0.22)),
                          ),
                          child: _person(uid),
                        ),
                    ])),
        _section(ClosedJobLogic.partsHeading(job),
            child: !_inventoryLoaded
                ? const LinearProgressIndicator()
                : _parts({
                    for (final line in job.lines.values)
                      line.itemId: line.quantity
                  })),
        if (job.isRemake) ...[
          _section('Parts used by the original', child: _parts(job.usedParts)),
          _section('Defects',
              child: _panel([
                for (final defect in job.defects.entries)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${_inventory[defect.key]?.name ?? defect.key} × ${defect.value.count}',
                              style:
                                  _text.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                              defect.value.reason.isEmpty
                                  ? 'No reason provided.'
                                  : defect.value.reason,
                              style: _muted),
                        ]),
                  ),
              ], tint: Colors.redAccent)),
        ],
        _commentsSection(job),
      ],
    );
  }

  // what failed and why, from the remake ticket (see FailureDetails)
  Widget _failureSection(Job job) {
    final failure = FailureDetails.of(job, _remake);
    return _section('Failure',
        key: const Key('popup-failure'),
        child: failure != null
            ? _panel([
                _row(Icons.error_outline, 'Parts failed',
                    _value('${failure.partsFailed}')),
                for (final line in ClosedJobLogic.failureLines(failure,
                    (id) => _inventory[id]?.name ?? 'Unavailable part ($id)'))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Text(line, style: _text),
                  ),
              ], tint: Colors.redAccent)
            : !_remakeLoaded && job.remadeAs != null
                ? const LinearProgressIndicator()
                : Text(
                    'The failure details are on remake ${job.remadeAs ?? '(unknown)'}, which couldn\'t be found.',
                    style: _muted));
  }

  // Cancel job on the left, away from the rest; the main action is filled, on the right
  Widget _actions(Job job) {
    final canClaim = job.isOpen && !job.isClaimedBy(repo.user.uid);
    final canComplete = Permissions.canComplete(repo.user, job) == null;
    final others = <Widget>[
      if (Permissions.canEdit(repo.user, job) == null)
        _button('Edit', 'popup-edit', () => _edit(job)),
      if (job.status == JobStatus.inProgress &&
          job.claimers.keys.any(
              (uid) => Permissions.canUnclaim(repo.user, job, uid) == null))
        _button('Unclaim', 'popup-unclaim', () => _chooseUnclaim(job)),
      if (Permissions.canCreateRemake(repo.user, job) == null)
        _button('Create remake', 'popup-create-remake',
            () => _run(() => _createRemake(job), '', showProgress: false)),
      if (canComplete)
        _button('Complete', 'popup-complete', () => _complete(job),
            primary: !canClaim),
      if (canClaim)
        _button(
            'Claim',
            'popup-claim',
            () => _run(() async {
                  await repo.claim(job.jobId);
                },
                    job.status == JobStatus.requested
                        ? 'Job claimed. Parts were taken from inventory.'
                        : 'You joined this job.'),
            primary: true,
            reason: !_inventoryLoaded
                ? 'Loading inventory.'
                : Permissions.canClaim(repo.user, job, _inventory)),
    ];
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (Permissions.canCancel(repo.user, job) == null)
        _button('Cancel job', 'popup-cancel', () => _cancel(job), danger: true),
      const SizedBox(width: 8),
      Expanded(
        child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: others),
      ),
    ]);
  }

  // a tinted line above the actions: what just happened, or what's blocking
  Widget _message(String text, Key key, Color color, IconData icon) =>
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border(left: BorderSide(color: color, width: 3)),
        ),
        child: Row(children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
              child: Text(text, key: key, style: _text.copyWith(fontSize: 13))),
        ]),
      );

  Widget _header(Job? job) {
    final look = job == null ? null : _statusLook(job.status);
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.onBack != null ? 8 : 24, 18, 12, 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (widget.onBack != null)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: IconButton(
                key: const Key('popup-back'),
                tooltip: 'Back to ${widget.backTo ?? 'the previous job'}',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: _busy ? null : widget.onBack,
                icon: const Icon(Icons.arrow_back)),
          ),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (job != null)
              Text(job.jobId,
                  style: _muted.copyWith(fontSize: 12, letterSpacing: 0.4)),
            const SizedBox(height: 2),
            Text(job?.jobName ?? 'Job details',
                style:
                    _text.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
                maxLines: 3,
                overflow: TextOverflow.ellipsis),
            if (job != null && look != null) ...[
              const SizedBox(height: 10),
              Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _pill(PageLogic.statusLabel(job.status), look.$2,
                        icon: look.$1),
                    if (job.isRemake)
                      _pill('Remake', Colors.deepPurpleAccent,
                          icon: Icons.replay),
                    if (job.isRemake)
                      _button('Remake of ${job.remakeOf}', 'popup-remake-of',
                          () => _related(job.remakeOf!),
                          icon: Icons.link),
                    if (job.remadeAs != null)
                      _button('Remade as ${job.remadeAs}', 'popup-remade-as',
                          () => _related(job.remadeAs!),
                          icon: Icons.link),
                  ]),
            ],
          ]),
        ),
        IconButton(
            key: const Key('popup-close'),
            tooltip: 'Close',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: _busy ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.close)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    final short = job?.status == JobStatus.requested && _inventoryLoaded
        ? Permissions.shortParts(job!, _inventory)
        : <String>[];
    return Material(
        color: theme.cardColor,
        child: SafeArea(
            child: Column(children: [
          _header(job),
          Divider(height: 1, thickness: 1, color: _line),
          Expanded(
              child: job != null
                  ? _details(job)
                  : Center(
                      child: _loaded
                          ? Text('This job was not found.', style: _text)
                          : _error.isEmpty
                              ? const CircularProgressIndicator()
                              : const SizedBox.shrink())),
          Divider(height: 1, thickness: 1, color: _line),
          Padding(
              key: const Key('popup-footer'),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error.isNotEmpty)
                      _message(_error, const Key('popup-error'),
                          theme.colorScheme.error, Icons.error_outline),
                    if (_notice.isNotEmpty)
                      _message(_notice, const Key('popup-notice'), accent,
                          Icons.check_circle_outline),
                    if (short.isNotEmpty)
                      _message(
                          'Not enough in inventory: ${short.join(', ')}.',
                          const Key('popup-short-stock'),
                          Colors.orangeAccent,
                          Icons.inventory_2_outlined),
                    if (_busy && _showProgress)
                      const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: LinearProgressIndicator()),
                    if (job != null) _actions(job),
                  ])),
        ])));
  }
}
