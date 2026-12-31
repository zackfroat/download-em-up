import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../auth/models/user_profile.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow, formatDate;
import '../../subcontractors/widgets/record_form.dart';
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';
import '../services/budget_api.dart';
import '../widgets/receipt_view.dart';

/// One claim with its receipt, history and the Finance actions. Pops true when
/// the claim changed; [onEdit] opens the form.
class ClaimDetailScreen extends StatefulWidget {
  final Claim claim;
  final UserProfile user;
  final Future<bool> Function(BuildContext context) onEdit;

  const ClaimDetailScreen({super.key, required this.claim, required this.user, required this.onEdit});

  @override
  State<ClaimDetailScreen> createState() => _ClaimDetailScreenState();
}

class _ClaimDetailScreenState extends State<ClaimDetailScreen> {
  Uint8List? _receipt;
  String? _receiptError;
  List<DbRow>? _history;
  bool _isBusy = false;
  String? _error;

  Claim get _claim => widget.claim;

  @override
  void initState() {
    super.initState();
    _loadReceipt();
    _loadHistory();
  }

  Future<void> _loadReceipt() async {
    try {
      final bytes = await BudgetApi.download(_claim.receiptPath);
      if (mounted) setState(() => _receipt = bytes);
    } on ProjectException catch (e) {
      if (mounted) setState(() => _receiptError = e.message);
    }
  }

  Future<void> _loadHistory() async {
    try {
      final history = await BudgetApi.history(_claim.id);
      if (mounted) setState(() => _history = history);
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(String function, DbRow params) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await BudgetApi.rpc(function, {'p_claim': _claim.id, ...params});
      if (mounted) Navigator.pop(context, true);
    } on ProjectException catch (e) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _withReason(String title, String step, String note) async {
    final saved = await showRecordForm(
      context,
      title: title,
      note: note,
      fields: const [FormFieldSpec('reason', 'Reason', type: FieldType.multiline)],
      submitLabel: title,
      onSubmit: (v) => BudgetApi.rpc('budget_decide_claim', {'p_claim': _claim.id, 'p_step': step, 'p_reason': v['reason']}),
    );
    if (saved && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final details = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_details(), _finance(), _historyCard()]);
    final receipt = SubCard(title: 'Receipt', children: [
      if (_receiptError != null)
        Text(_receiptError!, style: const TextStyle(color: AppColors.errorRed))
      else if (_receipt == null)
        const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
      else
        ReceiptView(name: _claim.receiptName, bytes: _receipt!),
    ]);
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: AppBar(backgroundColor: Colors.white, title: Text(_claim.number)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            // Side by side on a wide screen, so Finance can compare them.
            child: LayoutBuilder(
              builder: (context, box) => box.maxWidth > 760
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: details),
                      const SizedBox(width: 16),
                      Expanded(child: receipt),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [details, receipt]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _details() {
    final c = _claim;
    return SubCard(children: [
      Wrap(spacing: 8, runSpacing: 6, children: [SubBadge(c.status.label, c.status.color)]),
      const SizedBox(height: 8),
      Text(formatRm(c.sen), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.darkText)),
      const SizedBox(height: 8),
      for (final (label, value) in [
        ('Project', c.project),
        ('Category', '${c.category} Claim'),
        ('Subcategory', c.subcategory),
        ('Description', c.description),
        ('Claim date', formatDate(c.date)),
        ('Claimant', c.claimant),
        ('Approval', c.approvalLabel),
        ('Finance verification', c.financeLabel),
        (
          'Paper receipt',
          c.hasHardcopy
              ? 'Received ${formatDate(c.row['receipt_received_at'])} by ${c.row['receipt_received_by']}'
              : 'Not received yet',
        ),
        if (c.row['decided_at'] != null)
          (c.status == ClaimStatus.rejected ? 'Rejected' : 'Verified', '${formatDate(c.row['decided_at'])} by ${c.row['decided_by']}'),
        if (c.financeNote != null) ('Finance note', c.financeNote!),
      ])
        Padding(padding: const EdgeInsets.only(bottom: 5), child: Text('$label: $value')),
      if (c.canEdit)
        TextButton(
          onPressed: () async {
            if (await widget.onEdit(context) && mounted) Navigator.pop(context, true);
          },
          child: Text(c.status == ClaimStatus.rejected ? 'Correct and Send Again' : 'Edit Claim'),
        ),
    ]);
  }

  Widget _finance() {
    final c = _claim;
    final canAct = widget.user.role.isFinance;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) SubNotice(_error!),
      if (canAct && c.similar.isNotEmpty)
        SubNotice(
          'Possible duplicate: same date, amount and type as '
          '${c.similar.map((n) => 'CLM-${'$n'.padLeft(5, '0')}').join(', ')}.',
          color: const Color(0xFFB45309),
        ),
      if (canAct && c.status != ClaimStatus.rejected)
        SubCard(title: 'Finance', children: [
          if (c.isMine)
            const Text('This is your own claim. Another Finance user must check it.', style: subMuted)
          else ...[
            Text(
              switch (c.status) {
                ClaimStatus.pendingReceipt => 'Record the paper receipt when the claimant hands it to you.',
                ClaimStatus.pendingFinance => 'Compare the paper receipt with the attachment and the details. '
                    'Verifying adds ${formatRm(c.sen)} to ${monthNames[c.date.month - 1]} ${c.date.year} expenses.',
                _ => 'Counted in ${monthNames[c.date.month - 1]} ${c.date.year} expenses.',
              },
              style: subMuted,
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (c.status == ClaimStatus.pendingReceipt)
                ElevatedButton(
                  onPressed: _isBusy ? null : () => _run('budget_receive_receipt', const {}),
                  child: const Text('Paper Receipt Received'),
                ),
              if (c.status == ClaimStatus.pendingFinance)
                ElevatedButton(
                  onPressed: _isBusy ? null : () => _run('budget_decide_claim', const {'p_step': 'verify', 'p_reason': null}),
                  child: const Text('Verify Claim'),
                ),
              if (c.status.isWaiting)
                OutlinedButton(
                  onPressed: _isBusy ? null : () => _withReason('Reject Claim', 'reject', 'The claimant sees this reason and can correct the claim.'),
                  child: const Text('Reject'),
                ),
              if (c.status == ClaimStatus.verified)
                OutlinedButton(
                  onPressed: _isBusy ? null : () => _withReason('Undo Verification', 'undo', 'The claim leaves the expenses and waits for Finance again. Both steps stay in the history.'),
                  child: const Text('Undo Verification'),
                ),
            ]),
          ],
        ]),
    ]);
  }

  Widget _historyCard() => SubCard(title: 'History', children: [
        if (_history == null && _error == null) const Text('Loading...', style: subMuted),
        for (final e in _history ?? const <DbRow>[])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(historyLabel(e), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              Text(
                '${_dateTime(e['changed_at'])} by ${e['user_name'] ?? 'the database'}'
                '${(e['new_values'] as DbRow)['finance_note'] == null ? '' : ': ${(e['new_values'] as DbRow)['finance_note']}'}',
                style: subMuted,
              ),
            ]),
          ),
      ]);

  static String _dateTime(Object? value) {
    final at = DateTime.parse(value as String).toLocal();
    return '${formatDate(at)} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  }
}

String historyLabel(DbRow e) {
  final after = e['new_values'] as DbRow;
  if (e['action'] == 'INSERT') return 'Submitted';
  return switch (after['status']) {
    'pending_finance' when (e['old_values'] as DbRow)['status'] == 'verified' => 'Verification undone',
    'pending_finance' => 'Paper receipt received',
    'verified' => 'Verified',
    'rejected' => 'Rejected',
    'pending_receipt' => 'Corrected and sent again',
    _ => 'Edited',
  };
}
