part of 'job_popup.dart';

class _PopupActions extends StatelessWidget {
  const _PopupActions({
    required this.job,
    required this.user,
    required this.inventory,
    required this.inventoryLoaded,
    required this.busy,
    required this.onEdit,
    required this.onUnclaim,
    required this.onRemake,
    required this.onComplete,
    required this.onClaim,
    required this.onCancel,
  });

  final Job job;
  final TicketingUser user;
  final Map<String, InventoryItem> inventory;
  final bool inventoryLoaded;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onUnclaim;
  final VoidCallback onRemake;
  final VoidCallback onComplete;
  final VoidCallback onClaim;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final canClaim = job.isOpen && !job.isClaimedBy(user.uid);
    final canComplete = Permissions.canComplete(user, job) == null;
    // cancel is separated from the main action
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (Permissions.canCancel(user, job) == null)
        _PopupActionButton('Cancel job', 'popup-cancel', onCancel, busy: busy, danger: true),
      const SizedBox(width: 8),
      Expanded(
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 6,
          children: [
            if (Permissions.canEdit(user, job) == null) _PopupActionButton('Edit', 'popup-edit', onEdit, busy: busy),
            if (job.status == JobStatus.inProgress &&
                job.claimers.keys.any((uid) => Permissions.canUnclaim(user, job, uid) == null))
              _PopupActionButton('Unclaim', 'popup-unclaim', onUnclaim, busy: busy),
            if (Permissions.canCreateRemake(user, job) == null)
              _PopupActionButton('Create remake', 'popup-create-remake', onRemake, busy: busy),
            if (canComplete)
              _PopupActionButton('Complete', 'popup-complete', onComplete, busy: busy, primary: !canClaim),
            if (canClaim)
              _PopupActionButton(
                'Claim',
                'popup-claim',
                onClaim,
                busy: busy,
                primary: true,
                reason: inventoryLoaded ? Permissions.canClaim(user, job, inventory) : 'Loading inventory.',
              ),
          ],
        ),
      ),
    ]);
  }
}

// primary: filled accent (lsicompapp's main button). danger: red text.
class _PopupActionButton extends StatelessWidget {
  const _PopupActionButton(
    this.label,
    this.buttonKey,
    this.action, {
    required this.busy,
    this.reason,
    this.primary = false,
    this.danger = false,
    this.icon,
  });

  final String label;
  final String buttonKey;
  final VoidCallback action;
  final bool busy;
  final String? reason;
  final bool primary;
  final bool danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = FormStyle.of(context);
    final onPressed = busy || reason != null ? null : action;
    final child = Text(label);
    final Widget button = primary
        ? FilledButton(
            key: Key(buttonKey),
            style: FilledButton.styleFrom(
                backgroundColor: style.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                textStyle: style.text.copyWith(fontWeight: FontWeight.w600)),
            onPressed: onPressed,
            child: child)
        : icon != null
            ? TextButton.icon(
                key: Key(buttonKey),
                style: TextButton.styleFrom(
                    foregroundColor: danger ? Colors.redAccent : style.accent,
                    minimumSize: const Size(44, 36),
                    textStyle: style.text.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
                onPressed: onPressed,
                icon: Icon(icon, size: 17),
                label: child)
            : TextButton(
                key: Key(buttonKey),
                style: TextButton.styleFrom(
                    foregroundColor: danger ? Colors.redAccent : style.accent,
                    minimumSize: const Size(44, 44),
                    textStyle: style.text.copyWith(fontWeight: FontWeight.w600)),
                onPressed: onPressed,
                child: child);
    return Tooltip(message: reason ?? label, child: button);
  }
}
