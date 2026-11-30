import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/impulse_item.dart';
import '../models/transaction_entry.dart';
import '../screens/add_edit_entry_screen.dart';
import '../services/storage_service.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';

class QuickLogBottomSheet extends StatefulWidget {
  final StorageService storageService;

  const QuickLogBottomSheet({super.key, required this.storageService});

  static Future<void> show(BuildContext context, {required StorageService storageService}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => QuickLogBottomSheet(storageService: storageService),
    );
  }

  @override
  State<QuickLogBottomSheet> createState() => _QuickLogBottomSheetState();
}

class _QuickLogBottomSheetState extends State<QuickLogBottomSheet> {
  String _type = 'expense'; // 'expense', 'income', 'save'
  ExpenseCategory _selectedCategory = ExpenseCategory.makanan;
  late DateTime _selectedDate;
  bool _showExistingDetails = false;

  final TextEditingController _itemTitleController = TextEditingController();
  final List<ExpenseItem> _stagedExpenseItems = [];

  // Independent isolated amounts per tab so amounts never leak across categories
  String _expenseAmountStr = '0';
  String _incomeAmountStr = '0';
  String _saveAmountStr = '0';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _itemTitleController.dispose();
    super.dispose();
  }

  String get _currentAmountStr {
    switch (_type) {
      case 'income':
        return _incomeAmountStr;
      case 'save':
        return _saveAmountStr;
      case 'expense':
      default:
        return _expenseAmountStr;
    }
  }

  set _currentAmountStr(String val) {
    switch (_type) {
      case 'income':
        _incomeAmountStr = val;
        break;
      case 'save':
        _saveAmountStr = val;
        break;
      case 'expense':
      default:
        _expenseAmountStr = val;
        break;
    }
  }

  double get _expenseAmount => double.tryParse(_expenseAmountStr) ?? 0.0;
  double get _incomeAmount => double.tryParse(_incomeAmountStr) ?? 0.0;
  double get _saveAmount => double.tryParse(_saveAmountStr) ?? 0.0;
  double get _amount => double.tryParse(_currentAmountStr) ?? 0.0;

  double get _stagedExpenseTotal =>
      _stagedExpenseItems.fold(0.0, (sum, item) => sum + item.amount);

  double get _totalExpenseThisSession => _stagedExpenseTotal + _expenseAmount;

  void _onDigit(String d) {
    setState(() {
      var cur = _currentAmountStr;
      if (cur == '0') {
        cur = d;
      } else if (cur.length < 9) {
        cur += d;
      }
      _currentAmountStr = cur;
    });
  }

  void _onBackspace() {
    setState(() {
      var cur = _currentAmountStr;
      if (cur.length <= 1) {
        cur = '0';
      } else {
        cur = cur.substring(0, cur.length - 1);
      }
      _currentAmountStr = cur;
    });
  }

  void _onClear() {
    setState(() {
      _currentAmountStr = '0';
    });
  }

  void _addQuick(int val) {
    setState(() {
      final current = double.tryParse(_currentAmountStr) ?? 0.0;
      _currentAmountStr = (current + val).toInt().toString();
    });
  }

  void _stageCurrentExpenseItem() {
    if (_expenseAmount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masukkan nominal item terlebih dahulu'),
          backgroundColor: AppTheme.neonCoral,
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    const uuid = Uuid();
    final customTitle = _itemTitleController.text.trim();
    final itemTitle = customTitle.isNotEmpty
        ? customTitle
        : _selectedCategory.displayName;

    setState(() {
      _stagedExpenseItems.add(ExpenseItem(
        id: uuid.v4(),
        title: itemTitle,
        amount: _expenseAmount,
        category: _selectedCategory,
        isEssential: _selectedCategory.isEssential,
      ));
      _expenseAmountStr = '0';
      _itemTitleController.clear();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Item "$itemTitle" ditambahkan ke daftar'),
        backgroundColor: AppTheme.cyberMint,
        duration: const Duration(milliseconds: 900),
      ),
    );
  }

  void _removeStagedItem(int index) {
    setState(() {
      _stagedExpenseItems.removeAt(index);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _submit() async {
    final exp = _expenseAmount;
    final inc = _incomeAmount;
    final sav = _saveAmount;
    final totalExp = _totalExpenseThisSession;

    if (totalExp <= 0 && inc <= 0 && sav <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masukkan nominal lebih dari 0'),
          backgroundColor: AppTheme.neonCoral,
        ),
      );
      return;
    }

    const uuid = Uuid();
    final targetDate = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final existing = widget.storageService.getEntryByDate(targetDate);

    final List<ExpenseItem> updatedExpenses = existing != null
        ? List<ExpenseItem>.from(existing.expenses)
        : <ExpenseItem>[];

    // 1. Add all staged items
    updatedExpenses.addAll(_stagedExpenseItems);

    // 2. If user currently has an amount typed on numpad without explicitly tapping "Tambah Rincian", include it as well
    if (exp > 0) {
      final customTitle = _itemTitleController.text.trim();
      final itemTitle = customTitle.isNotEmpty
          ? customTitle
          : _selectedCategory.displayName;

      updatedExpenses.add(ExpenseItem(
        id: uuid.v4(),
        title: itemTitle,
        amount: exp,
        category: _selectedCategory,
        isEssential: _selectedCategory.isEssential,
      ));
    }

    final double newIncome = (existing?.income ?? 0.0) + (inc > 0 ? inc : 0.0);
    final double newSave = (existing?.saveAmount ?? 0.0) + (sav > 0 ? sav : 0.0);

    final newEntry = DayEntry(
      id: existing?.id ?? uuid.v4(),
      date: targetDate,
      income: newIncome,
      incomeNote: existing?.incomeNote ?? '',
      saveAmount: newSave,
      saveNote: existing?.saveNote ?? '',
      expenses: updatedExpenses,
      directExpense: 0.0,
    );

    await widget.storageService.saveOrUpdateEntry(newEntry);

    if (mounted) {
      Navigator.pop(context);
      final List<String> summaryParts = [];
      final int newlyAddedExpenseCount = _stagedExpenseItems.length + (exp > 0 ? 1 : 0);
      if (totalExp > 0) {
        summaryParts.add('Keluar: ${CurrencyFormatter.formatRp(totalExp)} ($newlyAddedExpenseCount item)');
      }
      if (inc > 0) summaryParts.add('Masuk: ${CurrencyFormatter.formatRp(inc)}');
      if (sav > 0) summaryParts.add('Nabung: ${CurrencyFormatter.formatRp(sav)}');

      final dateStr = CurrencyFormatter.formatDate(targetDate);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tercatat ($dateStr): ${summaryParts.join(' • ')}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.cyberMint,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _quarantine() async {
    final amount = _expenseAmount;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Masukkan nominal pengeluaran di tab Keluar terlebih dahulu'),
          backgroundColor: AppTheme.neonCoral,
        ),
      );
      return;
    }
    final customTitle = _itemTitleController.text.trim();
    final itemTitle = customTitle.isNotEmpty
        ? customTitle
        : _selectedCategory.displayName;

    final item = ImpulseItem(
      id: const Uuid().v4(),
      title: itemTitle,
      amount: amount,
      createdAt: DateTime.now(),
      durationHours: 48,
      category: _selectedCategory.displayName,
    );
    await widget.storageService.addImpulseItem(item);
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF6366F1),
          content: Row(
            children: [
              const Icon(Icons.shield_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '🛡️ Berhasil ditahan 48 Jam di Kotak Pending! Anda mengamankan ${CurrencyFormatter.formatRp(amount)}.',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingEntry = widget.storageService.getEntryByDate(_selectedDate);
    final hasExisting = existingEntry != null &&
        (existingEntry.expenses.isNotEmpty || existingEntry.income > 0 || existingEntry.saveAmount > 0);

    final totalStagedCount = _stagedExpenseItems.length + (_expenseAmount > 0 ? 1 : 0);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceCard,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: AppTheme.borderLight, width: 1.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top Header Bar: Date Selector & Drag Handle & Close
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.calendar_today_rounded, size: 12, color: AppTheme.cyberMint),
                          const SizedBox(width: 6),
                          Text(
                            CurrencyFormatter.formatDate(_selectedDate),
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                          const SizedBox(width: 2),
                          const Icon(Icons.arrow_drop_down_rounded, size: 16, color: Colors.white60),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                    ),
                  ),
                ],
              ),

              // Existing Entries on this day indicator (Reassures user about single unified day record)
              if (hasExisting) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.electricCyan.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.electricCyan.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => setState(() => _showExistingDetails = !_showExistingDetails),
                        child: Row(
                          children: [
                            const Icon(Icons.receipt_long_rounded, size: 14, color: AppTheme.electricCyan),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Sudah ada catatan di hari ini (${existingEntry.expenses.length} item pengeluaran • Total: ${CurrencyFormatter.formatShort(existingEntry.totalExpense)})',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.electricCyan),
                              ),
                            ),
                            Icon(
                              _showExistingDetails ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                              size: 16,
                              color: AppTheme.electricCyan,
                            ),
                          ],
                        ),
                      ),
                      if (_showExistingDetails && existingEntry.expenses.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: existingEntry.expenses.map((e) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceCardElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.borderLight),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(e.category.icon, size: 10, color: e.category.color),
                                const SizedBox(width: 4),
                                Text(
                                  '${e.title}: ${CurrencyFormatter.formatShort(e.amount)}',
                                  style: const TextStyle(fontSize: 10.5, color: Colors.white70),
                                ),
                              ],
                            ),
                          )).toList(),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Catatan baru otomatis digabungkan ke tanggal ini tanpa membuka edit.',
                          style: TextStyle(fontSize: 9.5, color: Colors.white54, fontStyle: FontStyle.italic),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Type Selector: Keluar | Masuk | Save
              Row(
                children: [
                  _buildTypeTab('Keluar', 'expense', AppTheme.neonCoral, Icons.arrow_downward_rounded),
                  const SizedBox(width: 8),
                  _buildTypeTab('Masuk', 'income', AppTheme.cyberMint, Icons.arrow_upward_rounded),
                  const SizedBox(width: 8),
                  _buildTypeTab('Nabung', 'save', AppTheme.electricCyan, Icons.savings_rounded),
                ],
              ),

              const SizedBox(height: 12),

              // Amount Display
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: AppTheme.obsidianBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.borderLight),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Nominal Item:', style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold)),
                        if (_stagedExpenseItems.isNotEmpty && _type == 'expense') ...[
                          const SizedBox(height: 2),
                          Text(
                            'Total Sesi: ${CurrencyFormatter.formatShort(_totalExpenseThisSession)} ($totalStagedCount item)',
                            style: const TextStyle(color: AppTheme.cyberMint, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      CurrencyFormatter.formatRp(_amount),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
              ),

              // Staged Expense Items Queue (Shows all items ready to be saved in one go)
              if (_type == 'expense' && _stagedExpenseItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceCardElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.borderLight),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Item Siap Disimpan (${_stagedExpenseItems.length} item):',
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white70),
                          ),
                          Text(
                            'Subtotal: ${CurrencyFormatter.formatRp(_stagedExpenseTotal)}',
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.neonCoral),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: List.generate(_stagedExpenseItems.length, (idx) {
                          final item = _stagedExpenseItems[idx];
                          return Container(
                            padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
                            decoration: BoxDecoration(
                              color: item.category.color.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: item.category.color.withValues(alpha: 0.4)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(item.category.icon, size: 11, color: item.category.color),
                                const SizedBox(width: 4),
                                Text(
                                  '${item.title}: ${CurrencyFormatter.formatShort(item.amount)}',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: () => _removeStagedItem(idx),
                                  child: const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: Icon(Icons.close_rounded, size: 12, color: Colors.white60),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ],

              if (_type == 'expense' && _amount > 0) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.solarAmber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.solarAmber.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bolt_rounded, size: 12, color: AppTheme.solarAmber),
                      const SizedBox(width: 5),
                      Text(
                        'Setara ~${widget.storageService.calculateLifeDaysEquivalent(_amount).toStringAsFixed(1)} Hari Uang Saku / Jatah Hidup',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.solarAmber,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 8),

              // Quick Amount Increment Chips (+5k, +10k, +20k, +50k, +100k)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildQuickChip('+5k', 5000),
                    _buildQuickChip('+10k', 10000),
                    _buildQuickChip('+20k', 20000),
                    _buildQuickChip('+50k', 50000),
                    _buildQuickChip('+100k', 100000),
                    InkWell(
                      onTap: _onClear,
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text('Reset', style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),

              if (_type == 'expense') ...[
                const SizedBox(height: 10),
                // Category avatar selector
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ExpenseCategory.values.map((cat) {
                      final isSel = _selectedCategory == cat;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedCategory = cat),
                        child: Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: isSel ? cat.color.withValues(alpha: 0.25) : AppTheme.surfaceCardElevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSel ? cat.color : AppTheme.borderLight,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(cat.icon, size: 14, color: cat.color),
                              const SizedBox(width: 5),
                              Text(
                                cat.displayName,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
                                  color: isSel ? Colors.white : Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 8),

                // Optional Custom Item Title / Note Input
                Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceCardElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.borderLight),
                  ),
                  child: TextField(
                    controller: _itemTitleController,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Nama item opsional (misal: Bensin, Nasi Padang, Kopi)',
                      hintStyle: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.35)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: InputBorder.none,
                      prefixIcon: const Icon(Icons.edit_note_rounded, size: 16, color: Colors.white38),
                    ),
                  ),
                ),

                // Button: + Tambah Rincian Item (Allows inputting multiple distinct items in 1 session)
                if (_expenseAmount > 0) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 36,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.cyberMint,
                        side: const BorderSide(color: AppTheme.cyberMint, width: 1.1),
                        backgroundColor: AppTheme.cyberMint.withValues(alpha: 0.08),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: _stageCurrentExpenseItem,
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                      label: Text(
                        '+ Tambah Rincian Item (${CurrencyFormatter.formatShort(_expenseAmount)})',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 12),

              // Custom Numpad Grid
              Column(
                children: [
                  _buildPadRow(['1', '2', '3']),
                  const SizedBox(height: 5),
                  _buildPadRow(['4', '5', '6']),
                  const SizedBox(height: 5),
                  _buildPadRow(['7', '8', '9']),
                  const SizedBox(height: 5),
                  _buildPadRow(['000', '0', '⌫']),
                ],
              ),

              const SizedBox(height: 12),

              // Submit / Quarantine Actions
              if (_type == 'expense' && _expenseAmount > 0) ...[
                Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF818CF8),
                            side: const BorderSide(color: Color(0xFF6366F1), width: 1.2),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: _quarantine,
                          icon: const Icon(Icons.shield_outlined, size: 16),
                          label: const Text(
                            'Tahan 48 Jam',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 5,
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.cyberMint,
                            foregroundColor: Colors.black87,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: _submit,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.bolt_rounded, size: 18, color: Colors.black87),
                              const SizedBox(width: 6),
                              Text(
                                totalStagedCount > 1
                                    ? 'Simpan ($totalStagedCount Item)'
                                    : 'Simpan Instan',
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.cyberMint,
                      foregroundColor: Colors.black87,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _submit,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.bolt_rounded, size: 18, color: Colors.black87),
                        const SizedBox(width: 8),
                        Text(
                          totalStagedCount > 0
                              ? 'Simpan ($totalStagedCount Item - ${CurrencyFormatter.formatShort(_totalExpenseThisSession)})'
                              : 'Simpan Instan (3 Detik)',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 8),

              // Link to full detail form
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddEditEntryScreen(
                        storageService: widget.storageService,
                        existingEntry: existingEntry,
                      ),
                    ),
                  );
                },
                child: const Text(
                  'Buka Formulir Detail Lengkap ›',
                  style: TextStyle(color: Colors.white54, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeTab(String label, String type, Color color, IconData icon) {
    final isSel = _type == type;
    double tabAmount = 0.0;
    if (type == 'expense') tabAmount = _totalExpenseThisSession;
    if (type == 'income') tabAmount = _incomeAmount;
    if (type == 'save') tabAmount = _saveAmount;

    final count = type == 'expense' ? (_stagedExpenseItems.length + (_expenseAmount > 0 ? 1 : 0)) : 0;

    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _type = type),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSel ? color.withValues(alpha: 0.2) : AppTheme.surfaceCardElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSel
                  ? color
                  : (tabAmount > 0 ? color.withValues(alpha: 0.5) : AppTheme.borderLight),
              width: isSel ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 14, color: isSel ? color : (tabAmount > 0 ? color : Colors.white60)),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                      color: isSel ? Colors.white : (tabAmount > 0 ? Colors.white70 : Colors.white60),
                    ),
                  ),
                ],
              ),
              if (tabAmount > 0) ...[
                const SizedBox(height: 2),
                Text(
                  count > 1
                      ? '${CurrencyFormatter.formatShort(tabAmount)} ($count)'
                      : CurrencyFormatter.formatShort(tabAmount),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickChip(String label, int val) {
    return GestureDetector(
      onTap: () => _addQuick(val),
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppTheme.surfaceCardElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.borderLight),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.cyberMint),
        ),
      ),
    );
  }

  Widget _buildPadRow(List<String> items) {
    return Row(
      children: items.map((item) {
        return Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            height: 42,
            child: Material(
              color: AppTheme.surfaceCardElevated,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (item == '⌫') {
                    _onBackspace();
                  } else {
                    _onDigit(item);
                  }
                },
                child: Center(
                  child: Text(
                    item,
                    style: TextStyle(
                      fontSize: item == '000' ? 14 : 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
