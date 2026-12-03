// live job details. all writes go through the repository so permissions, stock
// reservations and history follow the same rules as the main page.
import 'dart:async';

// lsicompapp imports material.dart in all of its pages; staying consistent.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/ticketing_repository.dart';
import '../models/comment.dart';
import '../models/enums.dart';
import '../models/inventory_item.dart';
import '../models/job.dart';
import '../rules/permissions.dart';
import 'closed_job_logic.dart';
import 'form_fields.dart';
import 'job_form.dart' show JobForm, showJobForm;
import 'live_ticketing_state.dart';
import 'page_logic.dart';
import 'remake_form.dart';
import 'remake_logic.dart';
import 'ticket_presentation.dart';
import 'ticketing_actions.dart';

part 'job_popup_actions.dart';
part 'job_popup_host.dart';
part 'job_popup_parts.dart';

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

class _JobPopupState extends State<JobPopup> with LiveTicketingState<JobPopup> {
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
    void loadFailed() {
      _error = 'Couldn\'t load job details. Close and reopen to try again.';
    }

    watchLive(repo.watchJob(widget.jobId), (job) {
      _job = job;
      _loaded = true;
      _watchRemake(job?.remadeAs);
    }, onError: loadFailed);
    watchLive(repo.watchInventory(), (items) {
      _inventory = {for (final item in items) item.id: item};
      _inventoryLoaded = true;
    }, onError: loadFailed);
    watchLive(repo.watchCommentsForJob(widget.jobId), (comments) {
      _comments = comments;
      _commentsLoaded = true;
    }, onError: loadFailed);
  }

  @override
  void dispose() {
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

  Future<void> _run(Future<void> Function() action, String notice, {bool showProgress = true}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _showProgress = showProgress;
      _error = '';
      _notice = '';
    });
    final error = await ticketingActionError(action);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error == null) {
        _notice = notice;
      } else {
        _error = error;
      }
    });
  }

  Future<bool> _confirm(String title, String message, String action,
          {String? subject, IconData? icon, bool danger = false}) =>
      showTicketingConfirm(context,
          title: title, message: message, action: action, subject: subject, icon: icon, danger: danger);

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
      final picked = await pickTicketingScholar(
        context,
        title: 'Choose a claimer to remove',
        scholars: job.claimers.keys,
        nameOf: widget.nameOf,
        optionKey: (uid) => Key('popup-unclaim-$uid'),
      );
      if (picked == null || !mounted) return;
      uid = picked;
    }
    await _unclaim(job, uid);
  }

  // claimers bring teammates onto the job. people is every active scholar;
  // there can be many, so the list is searchable.
  Future<void> _addClaimer(Job job) async {
    final choices = (widget.people.entries.where((e) => !job.isClaimedBy(e.key)).toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase())));
    var query = '';
    final picked = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(builder: (context, setDialog) {
              final shown = choices.where((e) => e.value.toLowerCase().contains(query.trim().toLowerCase())).toList();
              return AlertDialog(
                title: const Text('Add a scholar to this job'),
                content: SizedBox(
                    width: 400,
                    height: 360,
                    child: Column(children: [
                      TextField(
                          key: const Key('popup-add-claimer-search'),
                          autofocus: true,
                          decoration: const InputDecoration(hintText: 'Search by name', prefixIcon: Icon(Icons.search)),
                          onChanged: (v) => setDialog(() => query = v)),
                      const SizedBox(height: 8),
                      Expanded(
                          child: shown.isEmpty
                              ? const Center(child: Text('No other scholars match.'))
                              : ListView(children: [
                                  for (final e in shown)
                                    ListTile(
                                        key: Key('popup-add-claimer-${e.key}'),
                                        minVerticalPadding: 12,
                                        title: Text(e.value),
                                        onTap: () => Navigator.pop(context, e.key)),
                                ])),
                    ])),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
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
    if (!await _confirm('Complete ${job.jobId}?',
            'Mark the assembly as completed. Its parts stay with the arm; inventory does not change.', 'Complete',
            subject: job.jobName, icon: Icons.check_circle_outline) ||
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
      await showJobForm(context, repository: repo, nameOf: widget.nameOf, people: widget.people, job: job);
    }, '', showProgress: false);
  }

  // the remake form by default; onCreateRemake replaces it. after saving, the
  // popup switches to the remake with the result (claimed by you, or waiting
  // in Requested and what's short); back returns to this job, now Failed.
  Future<void> _createRemake(Job job) async {
    if (widget.onCreateRemake != null) return widget.onCreateRemake!(job);
    if (widget.onShowForm != null) return widget.onShowForm!(job, true);
    final remake =
        await showRemakeForm(context, repository: repo, nameOf: widget.nameOf, people: widget.people, job: job);
    if (remake == null || !mounted) return;
    // the navigator outlives this popup, so the next one opens from it
    final navigator = Navigator.of(context);
    final message = await RemakeDraft.savedOutcomeMessage(remake, repo.stockFor);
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
  TextStyle get _label => (theme.primaryTextTheme.labelMedium ?? _text).copyWith(fontSize: 13, color: accent);
  Color get _line => theme.dividerColor.withValues(alpha: 0.14);

  // a titled group. trailing sits on the title line (e.g. "Add scholar").
  Widget _section(String title, {required Widget child, Widget? trailing, Key? key}) => Padding(
        key: key,
        padding: const EdgeInsets.only(top: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 36,
            child: Row(children: [
              Expanded(child: Text(title, style: _text.copyWith(fontSize: 15, fontWeight: FontWeight.w700))),
              if (trailing != null) trailing,
            ]),
          ),
          const SizedBox(height: 6),
          child,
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
              Flexible(child: Text(label, style: _label, overflow: TextOverflow.ellipsis)),
            ]),
          ),
          Expanded(child: value),
        ]),
      );

  Widget _value(String text, {Color? color}) => Text(text, style: _text.copyWith(color: color));

  Widget _pill(String text, Color color, {IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.7)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 5)],
          Text(text, style: _text.copyWith(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ]),
      );

  (IconData, Color) _statusLook(JobStatus s) => switch (s) {
        JobStatus.requested => (Icons.hourglass_empty, theme.hintColor),
        JobStatus.inProgress => (Icons.build_outlined, accent),
        JobStatus.completed => (Icons.check_circle_outline, Colors.green),
        JobStatus.cancelled => (Icons.block, theme.hintColor),
        JobStatus.remade => (Icons.error_outline, Colors.redAccent),
        JobStatus.unknown => (Icons.help_outline, theme.hintColor),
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
      decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withValues(alpha: 0.22)),
      child: Text(initials.isEmpty ? '?' : initials,
          style: _text.copyWith(fontSize: size * 0.4, fontWeight: FontWeight.w700, color: accent)),
    );
  }

  Widget _person(String uid) => Row(mainAxisSize: MainAxisSize.min, children: [
        _avatar(uid),
        const SizedBox(width: 8),
        Flexible(child: Text(widget.nameOf(uid), style: _text, overflow: TextOverflow.ellipsis)),
      ]);

  Widget _button(String label, String key, VoidCallback action, {String? reason, IconData? icon}) =>
      _PopupActionButton(label, key, action, busy: _busy, reason: reason, icon: icon);

  Widget _iconButton(IconData icon, String tooltip, String key, VoidCallback action) => IconButton(
        key: Key(key),
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        iconSize: 18,
        color: theme.hintColor,
        onPressed: _busy ? null : action,
        icon: Icon(icon),
      );

  Widget _commentTile(Comment comment) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 4), child: _avatar(comment.author, size: 30)),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 12),
              decoration: BoxDecoration(
                color: theme.canvasColor.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _line),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(widget.nameOf(comment.author), style: _text.copyWith(fontWeight: FontWeight.w700)),
                      Text('${formatTicketTime(comment.timestamp)}${comment.editedAt == null ? '' : ' (edited)'}',
                          style: _muted.copyWith(fontSize: 12)),
                    ]),
                  ),
                  if (Permissions.canEditComment(repo.user, comment) == null)
                    _iconButton(Icons.edit_outlined, 'Edit comment', 'comment-edit-${comment.id}', () {
                      setState(() {
                        _editingId = comment.id;
                        _comment.text = comment.text;
                      });
                    }),
                  if (Permissions.canDeleteComment(repo.user, comment) == null)
                    _iconButton(Icons.delete_outline, 'Delete comment', 'comment-delete-${comment.id}', () async {
                      if (!await _confirm('Delete comment?', 'This removes the comment permanently.', 'Delete',
                              icon: Icons.delete_outline, danger: true) ||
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
                onChanged: (_) => setState(() {})),
            Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 4, children: [
              if (editing)
                _button('Discard edit', 'popup-discard-comment', () {
                  setState(() {
                    _editingId = null;
                    _comment.clear();
                  });
                }),
              _button(editing ? 'Save comment' : 'Post comment', 'popup-post-comment', () async {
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
              }, icon: Icons.send_outlined, reason: _comment.text.trim().isEmpty ? 'Write a comment first.' : null),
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
            child: _PopupPanel([
              _row(Icons.person_outline, 'Requested by',
                  Align(alignment: Alignment.centerLeft, child: _person(job.requestedBy))),
              _row(Icons.schedule, 'Date requested', _value(formatTicketTime(job.createdAt))),
              _row(
                  Icons.event_outlined,
                  'Due date',
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    _value(ticketDayFormat().format(job.neededBy), color: overdue ? Colors.redAccent : null),
                    if (overdue) _pill('Overdue', Colors.redAccent),
                  ])),
              _row(
                  Icons.flag_outlined,
                  'Priority',
                  Align(
                      alignment: Alignment.centerLeft,
                      child: priority == null
                          ? _value(PageLogic.priorityLabel(null), color: theme.hintColor)
                          : _pill(PageLogic.priorityLabel(priority), ticketPriorityColor(priority)))),
              if (job.status != JobStatus.requested)
                _row(Icons.how_to_reg_outlined, 'Date claimed', _value(formatTicketTime(job.claimedAt))),
              // when it closed. a failed job's date comes from its remake ticket
              if (ClosedJobLogic.closedOn(job, FailureDetails.of(job, _remake)) case (final label, final date))
                _row(_statusLook(job.status).$1, label, _value(formatTicketTime(date))),
            ])),
        // a failed job leads with what failed, right under its details
        if (job.status == JobStatus.remade) _failureSection(job),
        if (job.status != JobStatus.requested)
          // "Claimed by" while open, "Scholars" once closed (closed_job_logic.dart)
          _section(ClosedJobLogic.peopleHeading(job),
              trailing: job.status == JobStatus.inProgress && Permissions.canAddClaimer(repo.user, job, '') == null
                  ? _button('Add scholar', 'popup-add-claimer', () => _addClaimer(job),
                      icon: Icons.person_add_alt_1_outlined,
                      reason: widget.people.keys.every(job.isClaimedBy)
                          ? 'Everyone on the scholar list is already on this job.'
                          : null)
                  : null,
              child: job.claimers.isEmpty
                  ? Text(job.isOpen ? 'No claimers.' : 'Nobody was on this job.', style: _muted)
                  : Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final uid in job.claimers.keys)
                        Container(
                          padding: const EdgeInsets.fromLTRB(4, 4, 14, 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: theme.dividerColor.withValues(alpha: 0.22)),
                          ),
                          child: _person(uid),
                        ),
                    ])),
        _section(ClosedJobLogic.partsHeading(job),
            child: !_inventoryLoaded
                ? const LinearProgressIndicator()
                : _PopupParts(
                    quantities: {for (final line in job.lines.values) line.itemId: line.quantity},
                    inventory: _inventory,
                  )),
        if (job.isRemake) ...[
          _section('Parts used by the original', child: _PopupParts(quantities: job.usedParts, inventory: _inventory)),
          _section('Defects',
              child: _PopupPanel([
                for (final defect in job.defects.entries)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_inventory[defect.key]?.name ?? defect.key} × ${defect.value.count}',
                          style: _text.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(defect.value.reason.isEmpty ? 'No reason provided.' : defect.value.reason, style: _muted),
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
            ? _PopupPanel([
                _row(Icons.error_outline, 'Parts failed', _value('${failure.partsFailed}')),
                for (final line
                    in ClosedJobLogic.failureLines(failure, (id) => _inventory[id]?.name ?? 'Unavailable part ($id)'))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Text(line, style: _text),
                  ),
              ], tint: Colors.redAccent)
            : !_remakeLoaded && job.remadeAs != null
                ? const LinearProgressIndicator()
                : Text('The failure details are on remake ${job.remadeAs ?? '(unknown)'}, which couldn\'t be found.',
                    style: _muted));
  }

  Widget _actions(Job job) => _PopupActions(
        job: job,
        user: repo.user,
        inventory: _inventory,
        inventoryLoaded: _inventoryLoaded,
        busy: _busy,
        onEdit: () => _edit(job),
        onUnclaim: () => _chooseUnclaim(job),
        onRemake: () => _run(() => _createRemake(job), '', showProgress: false),
        onComplete: () => _complete(job),
        onClaim: () => _run(
          () async {
            await repo.claim(job.jobId);
          },
          job.status == JobStatus.requested ? 'Job claimed. Parts were taken from inventory.' : 'You joined this job.',
        ),
        onCancel: () => _cancel(job),
      );

  // a tinted line above the actions: what just happened, or what's blocking
  Widget _message(String text, Key key, Color color, IconData icon) => Container(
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
          Expanded(child: Text(text, key: key, style: _text.copyWith(fontSize: 13))),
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (job != null) Text(job.jobId, style: _muted.copyWith(fontSize: 12, letterSpacing: 0.4)),
            const SizedBox(height: 2),
            Text(job?.jobName ?? 'Job details',
                style: _text.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
                maxLines: 3,
                overflow: TextOverflow.ellipsis),
            if (job != null && look != null) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _pill(PageLogic.statusLabel(job.status), look.$2, icon: look.$1),
                if (job.isRemake) _pill('Remake', Colors.deepPurpleAccent, icon: Icons.replay),
                if (job.isRemake)
                  _button('Remake of ${job.remakeOf}', 'popup-remake-of', () => _related(job.remakeOf!),
                      icon: Icons.link),
                if (job.remadeAs != null)
                  _button('Remade as ${job.remadeAs}', 'popup-remade-as', () => _related(job.remadeAs!),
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
    final short =
        job?.status == JobStatus.requested && _inventoryLoaded ? Permissions.shortParts(job!, _inventory) : <String>[];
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
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                if (_error.isNotEmpty)
                  _message(_error, const Key('popup-error'), theme.colorScheme.error, Icons.error_outline),
                if (_notice.isNotEmpty)
                  _message(_notice, const Key('popup-notice'), accent, Icons.check_circle_outline),
                if (short.isNotEmpty)
                  _message('Not enough in inventory: ${short.join(', ')}.', const Key('popup-short-stock'),
                      Colors.orangeAccent, Icons.inventory_2_outlined),
                if (_busy && _showProgress)
                  const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator()),
                if (job != null) _actions(job),
              ])),
        ])));
  }
}
