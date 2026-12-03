part of 'job_popup.dart';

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
        final phone = MediaQuery.sizeOf(context).width < ticketingWideBreakpoint;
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
                  constraints: const BoxConstraints(maxWidth: 620, maxHeight: 820),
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

  _View withNotice(String notice) => _View(jobId, notice: notice, form: form, remake: remake);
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
        final seen = _trail.indexWhere((v) => v.form == null && v.jobId == jobId);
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
    final message = await RemakeDraft.savedOutcomeMessage(remake, repo.stockFor);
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
        onDone: (remake) => remake == null ? _closeForm('') : _remakeSaved(remake),
      );
    } else if (view.form != null) {
      body = JobForm(
        key: ValueKey('edit-${view.jobId}'),
        repository: repo,
        nameOf: widget.nameOf,
        people: widget.people,
        job: view.form,
        fullScreen: true,
        onDone: (saved) => _closeForm(saved == null ? '' : 'Saved your changes.'),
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
