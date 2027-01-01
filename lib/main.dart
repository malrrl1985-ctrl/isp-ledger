import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const IspLedgerApp());
}

class IspLedgerApp extends StatelessWidget {
  const IspLedgerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'جرد حسابات المشتركين',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
          useMaterial3: true,
        ),
        home: const SubscribersHomePage(),
      ),
    );
  }
}

class Subscriber {
  final int? id;
  final String name;
  final String phone;
  final String sector;
  final double monthlyFee;
  final double paidAmount;
  final String status;
  final String notes;
  final String updatedAt;

  Subscriber({
    this.id,
    required this.name,
    this.phone = '',
    this.sector = '',
    required this.monthlyFee,
    required this.paidAmount,
    this.status = 'نشط',
    this.notes = '',
    required this.updatedAt,
  });

  double get remaining => monthlyFee - paidAmount;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'sector': sector,
      'monthly_fee': monthlyFee,
      'paid_amount': paidAmount,
      'status': status,
      'notes': notes,
      'updated_at': updatedAt,
    };
  }

  factory Subscriber.fromMap(Map<String, dynamic> map) {
    return Subscriber(
      id: map['id'] as int?,
      name: (map['name'] ?? '').toString(),
      phone: (map['phone'] ?? '').toString(),
      sector: (map['sector'] ?? '').toString(),
      monthlyFee: (map['monthly_fee'] as num?)?.toDouble() ?? 0.0,
      paidAmount: (map['paid_amount'] as num?)?.toDouble() ?? 0.0,
      status: (map['status'] ?? 'نشط').toString(),
      notes: (map['notes'] ?? '').toString(),
      updatedAt: (map['updated_at'] ?? '').toString(),
    );
  }
}

class LedgerDatabase {
  static final LedgerDatabase instance = LedgerDatabase._init();
  static Database? _database;

  LedgerDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('isp_ledger.db');
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, fileName);
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE subscribers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            phone TEXT DEFAULT '',
            sector TEXT DEFAULT '',
            monthly_fee REAL NOT NULL DEFAULT 0,
            paid_amount REAL NOT NULL DEFAULT 0,
            status TEXT DEFAULT 'نشط',
            notes TEXT DEFAULT '',
            updated_at TEXT NOT NULL
          )
        ''');
      },
    );
  }

  Future<List<Subscriber>> getAllSubscribers() async {
    final db = await database;
    final rows = await db.query('subscribers', orderBy: 'id DESC');
    return rows.map(Subscriber.fromMap).toList();
  }

  Future<int> insertSubscriber(Subscriber s) async {
    final db = await database;
    final map = s.toMap()..remove('id');
    return db.insert('subscribers', map);
  }

  Future<int> updateSubscriber(Subscriber s) async {
    final db = await database;
    return db.update(
      'subscribers',
      s.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [s.id],
    );
  }

  Future<int> deleteSubscriber(int id) async {
    final db = await database;
    return db.delete('subscribers', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> replaceAllFromBackup(List<Subscriber> list) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('subscribers');
      for (final s in list) {
        await txn.insert('subscribers', s.toMap()..remove('id'));
      }
    });
  }
}

class SubscribersHomePage extends StatefulWidget {
  const SubscribersHomePage({super.key});

  @override
  State<SubscribersHomePage> createState() => _SubscribersHomePageState();
}

class _SubscribersHomePageState extends State<SubscribersHomePage> {
  List<Subscriber> _all = [];
  List<Subscriber> _filtered = [];
  bool _loading = true;
  String _query = '';
  String _filter = 'الكل';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final items = await LedgerDatabase.instance.getAllSubscribers();
    if (!mounted) return;
    setState(() {
      _all = items;
      _applyFilter();
      _loading = false;
    });
  }

  void _applyFilter() {
    final q = _query.trim().toLowerCase();
    _filtered = _all.where((s) {
      final matchesQuery = q.isEmpty ||
          s.name.toLowerCase().contains(q) ||
          s.phone.toLowerCase().contains(q) ||
          s.sector.toLowerCase().contains(q);
      if (!matchesQuery) return false;
      if (_filter == 'عليهم متبقي') return s.remaining > 0;
      if (_filter == 'خالص') return s.remaining <= 0;
      return true;
    }).toList();
  }

  double get _totalFees => _all.fold(0, (sum, s) => sum + s.monthlyFee);
  double get _totalPaid => _all.fold(0, (sum, s) => sum + s.paidAmount);
  double get _totalRemaining =>
      _all.fold(0, (sum, s) => sum + (s.remaining > 0 ? s.remaining : 0));

  Future<void> _openSubscriberDialog({Subscriber? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final sectorCtrl = TextEditingController(text: existing?.sector ?? '');
    final feeCtrl = TextEditingController(
      text: existing != null ? existing.monthlyFee.toString() : '',
    );
    final paidCtrl = TextEditingController(
      text: existing != null ? existing.paidAmount.toString() : '0',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String status = existing?.status ?? 'نشط';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(existing == null ? 'إضافة مشترك' : 'تعديل مشترك'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'الاسم *'),
                ),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'رقم الهاتف'),
                ),
                TextField(
                  controller: sectorCtrl,
                  decoration: const InputDecoration(labelText: 'القطاع / البرج'),
                ),
                TextField(
                  controller: feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'قيمة الاشتراك *'),
                ),
                TextField(
                  controller: paidCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المدفوع'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: 'الحالة'),
                  items: const ['نشط', 'متوقف', 'مفصول']
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (v) => status = v ?? 'نشط',
                ),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'ملاحظات'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final fee = double.tryParse(feeCtrl.text.trim()) ?? 0;
                final paid = double.tryParse(paidCtrl.text.trim()) ?? 0;
                if (name.isEmpty) return;

                final item = Subscriber(
                  id: existing?.id,
                  name: name,
                  phone: phoneCtrl.text.trim(),
                  sector: sectorCtrl.text.trim(),
                  monthlyFee: fee,
                  paidAmount: paid,
                  status: status,
                  notes: notesCtrl.text.trim(),
                  updatedAt: DateTime.now().toIso8601String(),
                );

                if (existing == null) {
                  await LedgerDatabase.instance.insertSubscriber(item);
                } else {
                  await LedgerDatabase.instance.updateSubscriber(item);
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) _loadData();
  }

  Future<void> _addPayment(Subscriber s) async {
    final amountCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تسجيل دفعة — ${s.name}'),
          content: TextField(
            controller: amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ المدفوع'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final add = double.tryParse(amountCtrl.text.trim()) ?? 0;
                if (add <= 0) return;
                final updated = Subscriber(
                  id: s.id,
                  name: s.name,
                  phone: s.phone,
                  sector: s.sector,
                  monthlyFee: s.monthlyFee,
                  paidAmount: s.paidAmount + add,
                  status: s.status,
                  notes: s.notes,
                  updatedAt: DateTime.now().toIso8601String(),
                );
                await LedgerDatabase.instance.updateSubscriber(updated);
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) _loadData();
  }

  Future<void> _exportBackup() async {
    final payload = {
      'exported_at': DateTime.now().toIso8601String(),
      'count': _all.length,
      'subscribers': _all.map((e) => e.toMap()).toList(),
    };
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'isp_ledger_backup.json'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    await Share.shareXFiles([XFile(file.path)], text: 'نسخة احتياطية لحسابات المشتركين');
  }

  Future<void> _importBackup() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (res == null || res.files.single.path == null) return;
    final content = await File(res.files.single.path!).readAsString();
    final decoded = jsonDecode(content) as Map<String, dynamic>;
    final list = (decoded['subscribers'] as List<dynamic>? ?? [])
        .map((e) => Subscriber.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();

    await LedgerDatabase.instance.replaceAllFromBackup(list);
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم استيراد ${list.length} مشترك بنجاح')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('جرد حسابات المشتركين'),
        actions: [
          IconButton(
            tooltip: 'تصدير نسخة احتياطية',
            onPressed: _all.isEmpty ? null : _exportBackup,
            icon: const Icon(Icons.upload_file),
          ),
          IconButton(
            tooltip: 'استيراد نسخة احتياطية',
            onPressed: _importBackup,
            icon: const Icon(Icons.download),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openSubscriberDialog(),
        icon: const Icon(Icons.add),
        label: const Text('مشترك جديد'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _StatBox(label: 'العدد', value: '${_all.length}'),
                    _StatBox(label: 'الاشتراكات', value: _totalFees.toStringAsFixed(0)),
                    _StatBox(label: 'المقبوض', value: _totalPaid.toStringAsFixed(0)),
                    _StatBox(
                      label: 'المتبقي',
                      value: _totalRemaining.toStringAsFixed(0),
                      color: Colors.red.shade700,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'بحث بالاسم، الهاتف، أو القطاع...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) {
                _query = v;
                setState(_applyFilter);
              },
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: ['الكل', 'عليهم متبقي', 'خالص'].map((label) {
              return ChoiceChip(
                label: Text(label),
                selected: _filter == label,
                onSelected: (_) {
                  _filter = label;
                  setState(_applyFilter);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filtered.isEmpty
                    ? const Center(child: Text('لا توجد سجلات مطابقة'))
                    : ListView.builder(
                        itemCount: _filtered.length,
                        itemBuilder: (ctx, i) {
                          final s = _filtered[i];
                          final rem = s.remaining;
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            child: ListTile(
                              title: Text(
                                s.name,
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(
                                '${s.sector.isEmpty ? 'بدون قطاع' : s.sector}'
                                '${s.phone.isEmpty ? '' : ' • ${s.phone}'}\n'
                                'اشتراك: ${s.monthlyFee.toStringAsFixed(0)} | مدفوع: ${s.paidAmount.toStringAsFixed(0)} | متبقي: ${rem.toStringAsFixed(0)}',
                              ),
                              isThreeLine: true,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'تسجيل دفعة',
                                    icon: const Icon(Icons.payments, color: Colors.teal),
                                    onPressed: () => _addPayment(s),
                                  ),
                                  IconButton(
                                    tooltip: 'تعديل',
                                    icon: const Icon(Icons.edit),
                                    onPressed: () => _openSubscriberDialog(existing: s),
                                  ),
                                  IconButton(
                                    tooltip: 'حذف',
                                    icon: const Icon(Icons.delete, color: Colors.red),
                                    onPressed: () async {
                                      if (s.id != null) {
                                        await LedgerDatabase.instance.deleteSubscriber(s.id!);
                                        _loadData();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _StatBox({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
