part of 'job_popup.dart';

// a small headed table: part, where it's kept, how many
class _PopupParts extends StatelessWidget {
  const _PopupParts({required this.quantities, required this.inventory});

  final Map<String, int> quantities;
  final Map<String, InventoryItem> inventory;

  @override
  Widget build(BuildContext context) {
    final style = FormStyle.of(context);
    final muted = style.muted.copyWith(fontSize: 12);
    final nameStyle = style.text.copyWith(fontWeight: FontWeight.w600);
    final quantityStyle = style.text.copyWith(fontWeight: FontWeight.w700);
    final head = muted.copyWith(fontWeight: FontWeight.w600);
    return _PopupPanel([
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: Row(children: [
          Expanded(child: Text('Part', style: head)),
          Text('Qty', style: head),
        ]),
      ),
      ...quantities.entries.map((entry) {
        final item = inventory[entry.key];
        final location = item?.location ?? '';
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(children: [
            PartThumbnail(url: item?.url ?? '', size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item?.name ?? 'Unavailable part (${entry.key})', style: nameStyle),
                const SizedBox(height: 2),
                Wrap(spacing: 14, children: [
                  Text('#${item?.itemNumber ?? '—'}', style: muted),
                  Text('Location: ${location.isEmpty ? '—' : location}', style: muted),
                ]),
              ]),
            ),
            const SizedBox(width: 8),
            Text('× ${entry.value}', style: quantityStyle),
          ]),
        );
      }),
    ]);
  }
}

// rows inside one outlined box, split by hairlines
class _PopupPanel extends StatelessWidget {
  const _PopupPanel(this.rows, {this.tint});

  final List<Widget> rows;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dividerColor = theme.dividerColor.withValues(alpha: 0.14);
    return Container(
      decoration: BoxDecoration(
        color: (tint ?? theme.canvasColor).withValues(alpha: tint == null ? 0.35 : 0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tint?.withValues(alpha: 0.5) ?? theme.dividerColor.withValues(alpha: 0.22)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: dividerColor),
          rows[i],
        ],
      ]),
    );
  }
}
