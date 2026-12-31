import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../auth/models/user_profile.dart';
import '../../projects/models/project.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show formatDate;
import '../../subcontractors/widgets/record_form.dart' show isoDate, moneyPattern;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';
import '../services/budget_api.dart';
import '../widgets/receipt_view.dart';

/// Sends a claim, or corrects [claim]. Pops true once saved.
class ClaimFormScreen extends StatefulWidget {
  final UserProfile user;
  final List<Project> projects;
  final List<ClaimCategory> categories;
  final String? initialProject;
  final Claim? claim;

  const ClaimFormScreen({
    super.key,
    required this.user,
    required this.projects,
    required this.categories,
    this.initialProject,
    this.claim,
  });

  @override
  State<ClaimFormScreen> createState() => _ClaimFormScreenState();
}

class _ClaimFormScreenState extends State<ClaimFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _description = TextEditingController(text: widget.claim?.description);
  late final _amount = TextEditingController(text: widget.claim == null ? null : (widget.claim!.sen / 100).toStringAsFixed(2));
  late String? _project = widget.claim?.projectId ?? widget.initialProject;
  late int? _category = widget.claim?.categoryId;
  late int? _subcategory = widget.claim?.subcategoryId;
  late DateTime _date = widget.claim?.date ?? DateTime.now();
  ({String name, Uint8List bytes})? _receipt;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt() async {
    final file = await openFile(acceptedTypeGroups: [
      XTypeGroup(
        label: 'Receipts',
        extensions: BudgetApi.receiptTypes.keys.toList(),
        mimeTypes: BudgetApi.receiptTypes.values.toSet().toList(),
      ),
    ]);
    if (file == null) return;
    String? problem;
    if (!BudgetApi.receiptTypes.containsKey(BudgetApi.extensionOf(file.name))) {
      problem = 'Choose a JPG, PNG, WebP or PDF file.';
    } else if (await file.length() > BudgetApi.maxReceiptBytes) {
      problem = 'The receipt is larger than 10 MB.';
    }
    final bytes = problem == null ? await file.readAsBytes() : null;
    if (!mounted) return;
    setState(() {
      _error = problem;
      if (bytes != null) _receipt = (name: file.name, bytes: bytes);
    });
  }

  Future<bool> _confirmDuplicate(int sen) async {
    final same = (await BudgetApi.claims(_date.year)).where((c) =>
        c.isMine &&
        c.id != widget.claim?.id &&
        c.status != ClaimStatus.rejected &&
        c.sen == sen &&
        c.subcategoryId == _subcategory &&
        isoDate(c.date) == isoDate(_date));
    if (same.isEmpty) return true;
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: Colors.white,
            title: const Text('Possible duplicate', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            content: Text('You already sent ${same.first.number} for the same amount, date and type. Send this one too?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Go Back')),
              ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send Anyway')),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final isValid = _formKey.currentState!.validate();
    if (_receipt == null && widget.claim == null) {
      setState(() => _error = 'Attach the receipt.');
      return;
    }
    if (!isValid) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final amount = _amount.text.trim();
      if (await _confirmDuplicate(toSen(amount))) {
        await BudgetApi.saveClaim({
          'id': widget.claim?.id,
          'project_id': _project,
          'subcategory_id': _subcategory,
          'description': _description.text.trim(),
          'claim_date': isoDate(_date),
          'amount': amount,
          'receipt_path': widget.claim?.receiptPath,
          'receipt_name': widget.claim?.receiptName,
        }, userId: widget.user.id, receipt: _receipt);
        if (mounted) Navigator.pop(context, true);
        return;
      }
    } on ProjectException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _isSaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final claim = widget.claim;
    final chosen = widget.categories.where((c) => c.id == _category).firstOrNull;
    String? required(Object? v) => v == null ? 'Required' : null;
    const gap = SizedBox(height: 14);

    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: AppBar(backgroundColor: Colors.white, title: Text(claim == null ? 'New Claim' : 'Correct ${claim.number}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Form(
              key: _formKey,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (claim?.status == ClaimStatus.rejected) SubNotice('Finance rejected this claim: ${claim!.financeNote}'),
                SubCard(title: 'Claim Details', children: [
                  DropdownButtonFormField<String>(
                    initialValue: widget.projects.any((p) => p.id == _project) ? _project : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Project Name'),
                    items: [for (final p in widget.projects) DropdownMenuItem(value: p.id, child: Text(p.name))],
                    validator: required,
                    onChanged: (v) => _project = v,
                  ),
                  gap,
                  DropdownButtonFormField<int>(
                    initialValue: _category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Claim Category'),
                    items: [for (final c in widget.categories) DropdownMenuItem(value: c.id, child: Text('${c.name} Claim'))],
                    validator: required,
                    onChanged: (v) => setState(() {
                      _category = v;
                      _subcategory = null;
                    }),
                  ),
                  if (chosen != null) ...[
                    gap,
                    DropdownButtonFormField<int>(
                      key: ValueKey(_category),
                      initialValue: _subcategory,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Claim Subcategory'),
                      items: [for (final s in chosen.subcategories) DropdownMenuItem(value: s.id, child: Text(s.name))],
                      validator: required,
                      onChanged: (v) => _subcategory = v,
                    ),
                  ],
                  gap,
                  TextFormField(
                    controller: _description,
                    maxLines: 3,
                    maxLength: 1000,
                    decoration: const InputDecoration(labelText: 'Claim Description', counterText: ''),
                    validator: (v) => v!.trim().isEmpty ? 'Required' : null,
                  ),
                  gap,
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(DateTime.now().year - 4),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) setState(() => _date = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Claim Date',
                        helperText: 'The day the money was spent. It decides which month the claim counts in.',
                        helperMaxLines: 2,
                        suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                      ),
                      child: Text(formatDate(_date)),
                    ),
                  ),
                  gap,
                  TextFormField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Claim Amount (RM)'),
                    validator: (v) => !moneyPattern.hasMatch(v!.trim()) || toSen(v.trim()) == 0 ? 'Enter an amount such as 25.50' : null,
                  ),
                  gap,
                  Text('Claimant: ${widget.user.fullName}', style: subMuted),
                ]),
                SubCard(title: 'Receipt', children: [
                  if (_receipt != null)
                    ReceiptView(name: _receipt!.name, bytes: _receipt!.bytes)
                  else if (claim != null)
                    Text('Attached: ${claim.receiptName}', style: subMuted)
                  else
                    const Text('A photo or PDF, up to 10 MB. Keep the paper receipt and hand it to Finance.', style: subMuted),
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _pickReceipt,
                    icon: const Icon(Icons.attach_file_rounded, size: 18),
                    label: Text(_receipt == null && claim == null ? 'Attach Receipt' : 'Change Receipt'),
                  ),
                ]),
                if (_error != null) SubNotice(_error!),
                ElevatedButton(
                  onPressed: _isSaving ? null : _submit,
                  child: Text(_isSaving ? 'Sending...' : claim == null ? 'Submit Claim' : 'Send Again'),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
