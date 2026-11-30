// Flutter Web admin portal: CSV downloads use the browser.
import 'dart:convert';
// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'package:flutter/material.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/auth_storage.dart';

class BookMarathonPage extends StatefulWidget {
  const BookMarathonPage({super.key});
  @override
  State<BookMarathonPage> createState() => _BookMarathonPageState();
}

class _BookMarathonPageState extends State<BookMarathonPage> {
  static const root = '/book-distribution/campaigns';
  final api = ApiClient(authStorage: AuthStorage());
  List<Map<String, dynamic>> campaigns = [];
  Map<String, dynamic>? overview;
  Map<String, dynamic>? report;
  String? campaignId, groupId;
  String from = '', to = '';
  bool busy = false;
  String? error, notice;

  List<Map<String, dynamic>> rows(dynamic v) =>
      (v as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
  String day(dynamic v) => v.toString().split('T').first;
  String get path => '$root/$campaignId';
  Map<String, dynamic> get campaign => Map<String, dynamic>.from(overview!['campaign'] as Map);
  List<Map<String, dynamic>> get groups => rows(overview?['reportGroups']);
  bool get canReportAll => overview?['canReportAll'] == true;
  bool get canReport => canReportAll || groups.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _run(_loadCampaigns);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() { busy = true; error = null; notice = null; });
    try { await action(); }
    catch (e) { if (mounted) setState(() => error = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _loadCampaigns({String? preferred}) async {
    final response = await api.dio.get(root);
    if (!mounted) return;
    campaigns = rows(response.data);
    final desired = preferred ?? campaignId;
    campaignId = campaigns.any((c) => c['id'] == desired)
        ? desired : campaigns.isEmpty ? null : campaigns.first['id'].toString();
    overview = null; report = null;
    if (campaignId != null) await _loadOverview();
  }

  Future<void> _loadOverview() async {
    final response = await api.dio.get(path);
    if (!mounted) return;
    overview = Map<String, dynamic>.from(response.data as Map);
    report = null;
    groupId = canReportAll || groups.isEmpty ? null : groups.first['id'].toString();
    from = day(campaign['startDate']);
    to = day(campaign['endDate']);
  }

  Future<void> _loadReport() async {
    report = null;
    final response = await api.dio.get('$path/report', queryParameters: {
      'fromDate': from, 'toDate': to, if (groupId != null) 'groupId': groupId,
    });
    if (mounted) report = Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> _pick(bool start) async {
    final result = await showDatePicker(
      context: context, initialDate: DateTime.parse(start ? from : to),
      firstDate: DateTime.parse(day(campaign['startDate'])),
      lastDate: DateTime.parse(day(campaign['endDate'])),
    );
    if (result == null || !mounted) return;
    setState(() {
      final value = day(result.toIso8601String());
      if (start) { from = value; if (from.compareTo(to) > 0) to = from; }
      else { to = value; if (to.compareTo(from) < 0) from = to; }
      report = null;
    });
  }

  Future<void> _createCampaign() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context, builder: (_) => const _CampaignDialog(),
    );
    if (result == null || !mounted) return;
    await _run(() async {
      final response = await api.dio.post(root, data: result);
      if (!mounted) return;
      await _loadCampaigns(preferred: response.data['id'].toString());
      if (mounted) notice = 'Campaign created. Add the book catalogue.';
    });
  }

  Future<void> _addBook() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context, builder: (_) => const _BookDialog(),
    );
    if (result == null || !mounted) return;
    await _run(() async {
      await api.dio.post('$path/books', data: result);
      if (!mounted) return;
      await _loadOverview();
      if (mounted) notice = 'Book added to catalogue.';
    });
  }

  String _csvCell(Object? v) {
    var s = v?.toString() ?? '';
    // Protect spreadsheet users against formula injection.
    if (v is String && RegExp(r'^\s*[=+\-@\t\r]').hasMatch(s)) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  List<Object?> _entryValues(Map<String, dynamic> e) => [
    day(e['entryDate']), e['user']['fullName'], e['group']?['name'] ?? 'Individual',
    e['book']['title'], e['book']['language'], e['quantity'],
  ];

  void _export() {
    if (report == null) return;
    final data = <List<Object?>>[
      ['Date', 'Devotee', 'Group', 'Book', 'Language', 'Copies'],
      ...rows(report!['entries']).map(_entryValues),
    ];
    final csv = data.map((r) => r.map(_csvCell).join(',')).join('\r\n');
    final blob = html.Blob([utf8.encode('\ufeff$csv')], 'text/csv;charset=utf-8');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..download = 'book-marathon-$from-to-$to.csv'
      ..click();
    Future<void>.delayed(const Duration(seconds: 1), () => html.Url.revokeObjectUrl(url));
  }

  Widget _dropdown(String label, String? value, List<Map<String, dynamic>> items,
      ValueChanged<String?> change, {String? all}) => SizedBox(width: 310,
    child: InputDecorator(
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      child: DropdownButtonHideUnderline(child: DropdownButton<String>(
        isExpanded: true, value: value ?? (all == null ? null : ''),
        items: [
          if (all != null) DropdownMenuItem(value: '', child: Text(all)),
          ...items.map((e) => DropdownMenuItem(value: e['id'].toString(),
            child: Text(e['name'].toString(), overflow: TextOverflow.ellipsis))),
        ],
        onChanged: busy ? null : (v) => change(v == '' ? null : v),
      )),
    ));

  Widget _panel(List<Widget> children) => Card(child: Padding(
    padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
  ));

  @override
  Widget build(BuildContext context) {
    final data = overview;
    return SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(child: Text('Book Marathon', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
        OutlinedButton.icon(onPressed: busy ? null : () => _run(_loadCampaigns), icon: const Icon(Icons.refresh), label: const Text('Refresh')),
        if (canReportAll || (!busy && campaigns.isEmpty)) ...[
          const SizedBox(width: 12),
          FilledButton.icon(onPressed: busy ? null : _createCampaign, icon: const Icon(Icons.add), label: const Text('Create Campaign')),
        ],
      ]),
      const Text('Manage campaigns and book titles; view distribution and export reports.'),
      const SizedBox(height: 12),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      if (notice != null) Padding(padding: const EdgeInsets.all(12), child: Text(notice!, style: const TextStyle(color: Colors.green))),
      if (campaigns.isEmpty && !busy) const Text('No campaigns available.'),
      if (campaigns.isNotEmpty) _dropdown('Campaign', campaignId, campaigns, (v) {
        if (v != null) _run(() async { campaignId = v; overview = null; report = null; await _loadOverview(); });
      }),
      if (data != null) ...[
        const SizedBox(height: 16),
        _panel([
          Row(children: [
            Expanded(child: Text(campaign['name'].toString(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
            if (canReportAll) FilledButton.icon(onPressed: busy ? null : _addBook, icon: const Icon(Icons.add), label: const Text('Add Book')),
          ]),
          Text("${day(campaign['startDate'])} to ${day(campaign['endDate'])} · ${campaign['isActive'] == true ? 'Active' : 'Inactive'}"),
          const SizedBox(height: 12),
          const Text('Book catalogue', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final b in rows(data['books'])) Chip(label: Text("${b['title']} · ${b['language']}")),
          ]),
          if (rows(data['books']).isEmpty) const Text('No titles yet.'),
        ]),
        if (canReport) ...[
          const SizedBox(height: 16),
          _panel([
            const Text('Distribution report', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              _dropdown('Group', groupId, groups, (v) => setState(() { groupId = v; report = null; }), all: canReportAll ? 'All groups and individuals' : null),
              OutlinedButton.icon(onPressed: busy ? null : () => _pick(true), icon: const Icon(Icons.calendar_today), label: Text('From: $from')),
              OutlinedButton.icon(onPressed: busy ? null : () => _pick(false), icon: const Icon(Icons.calendar_today), label: Text('To: $to')),
              FilledButton(onPressed: busy ? null : () => _run(_loadReport), child: const Text('Load Report')),
              OutlinedButton.icon(onPressed: busy || report == null ? null : _export, icon: const Icon(Icons.download), label: const Text('Export CSV')),
            ]),
            const SizedBox(height: 16),
            if (report == null) const Text('Choose a group and date range, then load the report.'),
            if (report != null) ...[
              Text("${report!['totalBooks']} books · ${report!['participants']} participants",
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              if (rows(report!['entries']).isEmpty) const Text('No distribution entries for these filters.'),
              if (rows(report!['entries']).isNotEmpty)
                SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Date')), DataColumn(label: Text('Devotee')),
                    DataColumn(label: Text('Group')), DataColumn(label: Text('Book')),
                    DataColumn(label: Text('Language')), DataColumn(label: Text('Copies'), numeric: true),
                  ],
                  rows: rows(report!['entries']).map((e) => DataRow(
                    cells: _entryValues(e).map((v) => DataCell(Text(v?.toString() ?? ''))).toList(),
                  )).toList(),
                )),
            ],
          ]),
        ] else const Text('Reporting is available only to authorized leaders and super admins.'),
      ],
    ]));
  }
}

class _CampaignDialog extends StatefulWidget {
  const _CampaignDialog();
  @override
  State<_CampaignDialog> createState() => _CampaignDialogState();
}
class _CampaignDialogState extends State<_CampaignDialog> {
  final name = TextEditingController();
  DateTime? start, end;
  String format(DateTime? d) => d == null ? 'Select date' : d.toIso8601String().split('T').first;
  @override
  void dispose() { name.dispose(); super.dispose(); }
  Future<void> pick(bool first) async {
    final date = await showDatePicker(context: context,
      initialDate: (first ? start : end) ?? DateTime.now(),
      firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (date == null || !mounted) return;
    setState(() { if (first) { start = date; if (end != null && end!.isBefore(date)) end = date; }
      else { end = date; if (start != null && start!.isAfter(date)) start = date; } });
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create Campaign'),
    content: SizedBox(width: 480, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: name, maxLength: 200, onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Campaign name')),
      OutlinedButton(onPressed: () => pick(true), child: Text('Start: ${format(start)}')),
      OutlinedButton(onPressed: () => pick(false), child: Text('End: ${format(end)}')),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: name.text.trim().isEmpty || start == null || end == null ? null
          : () => Navigator.pop(context, {'name': name.text.trim(), 'startDate': format(start), 'endDate': format(end)}),
        child: const Text('Create')),
    ],
  );
}

class _BookDialog extends StatefulWidget {
  const _BookDialog();
  @override
  State<_BookDialog> createState() => _BookDialogState();
}
class _BookDialogState extends State<_BookDialog> {
  final title = TextEditingController(), language = TextEditingController(text: 'English');
  @override
  void dispose() { title.dispose(); language.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Book'),
    content: SizedBox(width: 480, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: title, maxLength: 200, onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Book title')),
      TextField(controller: language, maxLength: 80, onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Language')),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: title.text.trim().isEmpty || language.text.trim().isEmpty ? null
        : () => Navigator.pop(context, {'title': title.text.trim(), 'language': language.text.trim()}),
        child: const Text('Add')),
    ],
  );
}
