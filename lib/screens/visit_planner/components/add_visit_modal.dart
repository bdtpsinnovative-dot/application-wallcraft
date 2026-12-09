import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:dropdown_search/dropdown_search.dart';
import '../../../services/api_service.dart';
import '../../../constants.dart';
import '../../../widgets/add_company_dialog.dart';
import 'custom_calendar_dialog.dart';

const Color kCardDark = Color(0xFF1C1C1E);
const Color kPrimaryColor = Color(0xFFFFFFFF);
const Color kLimeGreen = Color(0xFFD2E862);
const Color kDarkBg = Color(0xFF0F0F11);

class AddVisitModal extends StatefulWidget {
  final DateTime weekStart;
  final Future<void> Function(Map<String, dynamic> visitData) onSave;
  final Map<String, dynamic>? initialData;
  final List<dynamic> allPlans;
  final bool isAdmin;
  final List<dynamic> adminUsersList;

  const AddVisitModal({
    super.key,
    required this.weekStart,
    required this.onSave,
    this.initialData,
    this.allPlans = const [],
    this.isAdmin = false,
    this.adminUsersList = const [],
  });

  @override
  State<AddVisitModal> createState() => _AddVisitModalState();
}

class _AddVisitModalState extends State<AddVisitModal> {
  bool _isLoading = true;
  bool _isLoadingPipeline = false;
  int _pipelineRequestSeq = 0;
  bool _isReadOnly = false;
  bool _isSaving = false;

  List<dynamic> _pipelineData = [];
  List<dynamic> _allCompanies = [];
  List<dynamic> _allProjects = [];
  List<dynamic> _customerTypes = [];
  List<dynamic> _projectTypes = [];
  List<dynamic> _productCategories = [];

  DateTime _selectedDate = DateTime.now();
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 10, minute: 0);
  Map<String, dynamic>? _selectedCompany;
  Map<String, dynamic>? _selectedProject;
  String? _selectedProjectType;
  String? _selectedCategory;
  final _conceptCtrl = TextEditingController();

  String? _selectedAssignToUserId;
  String? _clientRequestId;
  String? _projectHistoryKey;
  List<dynamic> _companyProjectHistory = [];

  @override
  void initState() {
    super.initState();
    if (widget.isAdmin && widget.initialData != null) {
      _selectedAssignToUserId = widget.initialData!['user_id'];
    }
    if (widget.initialData != null) {
      _clientRequestId = widget.initialData!['client_request_id']?.toString();
      if (widget.initialData!['status'] == 'completed') {
        _isReadOnly = true;
      }
      // โหมดแก้ไข
      if (widget.initialData!['planned_date'] != null) {
        _selectedDate = DateTime.parse(widget.initialData!['planned_date']);
      }
      final savedStartTime = _parseTime(widget.initialData!['start_time']);
      final savedEndTime = _parseTime(widget.initialData!['end_time']);
      if (savedStartTime != null) _startTime = savedStartTime;
      if (savedEndTime != null) _endTime = savedEndTime;
      if (widget.initialData!['project_concept'] != null) {
        _conceptCtrl.text = widget.initialData!['project_concept'];
      }
      if (widget.initialData!['project_type_id'] != null) {
        _selectedProjectType = widget.initialData!['project_type_id']
            .toString();
      }
      if (widget.initialData!['product_category_id'] != null) {
        _selectedCategory = widget.initialData!['product_category_id']
            .toString();
      }
      // Note: _selectedCompany and _selectedProject will be matched after fetching data
    } else {
      // โหมดสร้างใหม่
      _selectedDate = widget.weekStart;
      if (_selectedDate.isBefore(DateTime.now()) &&
          widget.weekStart
              .add(const Duration(days: 6))
              .isAfter(DateTime.now())) {
        _selectedDate =
            DateTime.now(); // If it's current week, default to today
      }
    }
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final targetUserId = widget.isAdmin ? _selectedAssignToUserId : null;
      final responses = await Future.wait([
        ApiService.getPipeline(userId: targetUserId, mode: 'visit_plan'),
        ApiService.get(
          Uri.parse('${AppConfig.baseUrl}/orders'),
        ), // 🟢 ดึง project_types, product_categories และ initial projects รวดเดียว
      ]);

      if (responses[0].statusCode == 200) {
        var decoded = jsonDecode(responses[0].body);
        _pipelineData = decoded is List ? decoded : (decoded['pipeline'] ?? []);
      }
      if (responses[1].statusCode == 200) {
        var decoded = jsonDecode(responses[1].body);
        _customerTypes = decoded['customer_types'] ?? [];
        _projectTypes = decoded['project_types'] ?? [];
        _productCategories = decoded['product_categories'] ?? [];
        _allProjects = decoded['projects'] ?? [];
      }

      // Match selected company and project for edit mode
      if (widget.initialData != null) {
        if (widget.initialData!['companies'] != null) {
          final comp = widget.initialData!['companies'];
          _selectedCompany = {
            'id': comp['id'].toString(),
            'name': comp['name']?.toString() ?? 'Unknown',
            'isPipeline': false,
          };
        }

        if (widget.initialData!['projects'] != null) {
          final proj = widget.initialData!['projects'];
          _selectedProject = {
            'id': proj['id'].toString(),
            'project_name': proj['project_name']?.toString() ?? 'Unknown',
          };
        }
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error fetching modal data: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) => CustomCalendarDialog(
        initialDate: _selectedDate,
        allPlans: widget.allPlans,
      ),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  TimeOfDay? _parseTime(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  int _minutesSinceMidnight(TimeOfDay time) => time.hour * 60 + time.minute;

  String _timeForApi(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute:00';
  }

  String _timeLabel(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute น.';
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initialTime = isStart ? _startTime : _endTime;
    int selectedHour = initialTime.hour;
    int selectedMinute = initialTime.minute;

    final picked = await showDialog<TimeOfDay>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, dialogSetState) => AlertDialog(
          backgroundColor: kCardDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            isStart ? 'เลือกเวลาเริ่มเข้าพบ' : 'เลือกเวลาสิ้นสุดการเข้าพบ',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _timeDropdown(
                value: selectedHour,
                values: List<int>.generate(24, (index) => index),
                onChanged: (value) =>
                    dialogSetState(() => selectedHour = value),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  ':',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              _timeDropdown(
                value: selectedMinute,
                values: List<int>.generate(60, (index) => index),
                onChanged: (value) =>
                    dialogSetState(() => selectedMinute = value),
              ),
              const SizedBox(width: 8),
              const Text(
                'น.',
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'ยกเลิก',
                style: TextStyle(color: Colors.white70),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(TimeOfDay(hour: selectedHour, minute: selectedMinute)),
              style: ElevatedButton.styleFrom(
                backgroundColor: kLimeGreen,
                foregroundColor: Colors.black,
              ),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startTime = picked;
      } else {
        _endTime = picked;
      }
    });
  }

  Widget _timeDropdown({
    required int value,
    required List<int> values,
    required ValueChanged<int> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          dropdownColor: kDarkBg,
          iconEnabledColor: kLimeGreen,
          style: const TextStyle(color: Colors.white, fontSize: 24),
          items: values.map((item) {
            return DropdownMenuItem<int>(
              value: item,
              child: Text(item.toString().padLeft(2, '0')),
            );
          }).toList(),
          onChanged: (item) {
            if (item != null) onChanged(item);
          },
        ),
      ),
    );
  }

  Widget _timePickerField({
    required String label,
    required TimeOfDay time,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: _isReadOnly ? null : onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: kCardDark,
            border: Border.all(color: Colors.white12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _timeLabel(time),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ],
              ),
              const Icon(Icons.access_time, color: Colors.white54, size: 19),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitPlan() async {
    if (_isSaving) return;
    if (_minutesSinceMidnight(_endTime) <= _minutesSinceMidnight(_startTime)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('เวลาสิ้นสุดต้องมากกว่าเวลาเริ่มต้น')),
      );
      return;
    }

    final plannedDate = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );
    _clientRequestId ??=
        '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    final data = {
      'client_request_id': _clientRequestId,
      'planned_date': plannedDate.toIso8601String(),
      'start_time': _timeForApi(_startTime),
      'end_time': _timeForApi(_endTime),
      'company_id': _selectedCompany!['id'],
      'project_id': _selectedProject?['id'],
      'project_concept': _conceptCtrl.text.trim(),
      'project_type_id': _selectedProjectType,
      'product_category_id': _selectedCategory,
      if (widget.isAdmin && _selectedAssignToUserId != null)
        'user_id': _selectedAssignToUserId,
    };
    if (widget.initialData != null) {
      data['id'] = widget.initialData!['id'];
    }
    setState(() => _isSaving = true);
    try {
      await widget.onSave(data);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _fetchPipelineForUser(String? userId) async {
    final int reqSeq = ++_pipelineRequestSeq;
    setState(() => _isLoadingPipeline = true);
    try {
      final res = await ApiService.getPipeline(
        userId: userId,
        mode: 'visit_plan',
      );
      if (!mounted || reqSeq != _pipelineRequestSeq) return;
      if (res.statusCode == 200) {
        var decoded = jsonDecode(res.body);
        _pipelineData = decoded is List ? decoded : (decoded['pipeline'] ?? []);
      }
    } catch (e) {
      debugPrint("Error fetching pipeline for user: $e");
    } finally {
      if (mounted && reqSeq == _pipelineRequestSeq) {
        setState(() => _isLoadingPipeline = false);
      }
    }
  }

  bool _matchesCompactFilter(String value, String lowerFilter, String compactFilter) {
    if (lowerFilter.isEmpty) return true;
    final lowerVal = value.toLowerCase();
    if (lowerVal.contains(lowerFilter)) return true;
    if (compactFilter.length >= 2) {
      final compactVal = lowerVal.replaceAll(RegExp(r'[\s\-_.,()&/]+'), '');
      if (compactVal.contains(compactFilter)) return true;
    }
    return false;
  }

  // Helper to merge pipeline and search companies for DropdownSearch
  Future<List<dynamic>> _getCompanyOptions(String filter) async {
    // รอให้ Pipeline ของเซลที่เลือกโหลดเสร็จก่อนเปิดรายการ
    while (_isLoadingPipeline) {
      await Future.delayed(const Duration(milliseconds: 100));
    }

    final lowerFilter = filter.toLowerCase();
    final compactFilter = lowerFilter.replaceAll(RegExp(r'[\s\-_.,()&/]+'), '');

    final pipelineIds = <String>{};
    final List<dynamic> options = [];

    for (var p in _pipelineData) {
      if (p['company'] == null) continue;

      final cId = p['company']['id'].toString();
      pipelineIds.add(cId);
      final name = p['company']['name']?.toString() ?? '';
      if (_matchesCompactFilter(name, lowerFilter, compactFilter)) {
        options.add({
          'id': cId,
          'name': name,
          'isPipeline': true,
          'needsFollowup': p['needs_followup'] == true,
          'projects': p['projects'] ?? [],
        });
      }
    }

    // Add companies from API search
    try {
      final response = await ApiService.getCompanies(query: filter);
      if (response.statusCode == 200) {
        var decoded = jsonDecode(response.body);
        var apiCompanies = decoded is List
            ? decoded
            : (decoded['data'] ?? decoded['companies'] ?? []);

        for (var c in apiCompanies) {
          final cId = c['id'].toString();
          if (!pipelineIds.contains(cId)) {
            options.add({
              'id': cId,
              'name': c['name']?.toString() ?? '',
              'isPipeline': false,
            });
          }
        }
      }
    } catch (e) {
      debugPrint("Error fetching companies search: $e");
    }

    // Include the initial company if not present
    if (_selectedCompany != null) {
      final scId = _selectedCompany!['id'].toString();
      if (!options.any((o) => o['id'].toString() == scId)) {
        options.add(_selectedCompany!);
      }
    }

    return options;
  }

  Future<List<dynamic>> _getCompanyProjectHistory() async {
    if (_selectedCompany == null) return [];

    final companyId = _selectedCompany!['id']?.toString();
    if (companyId == null || companyId.isEmpty) return [];
    final targetUserId = widget.isAdmin ? _selectedAssignToUserId : null;
    final cacheKey = '${targetUserId ?? 'self'}|$companyId';
    if (_projectHistoryKey == cacheKey) return _companyProjectHistory;

    try {
      final response = await ApiService.getVisitPlanProjectHistory(
        companyId: companyId,
        userId: targetUserId,
      );
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        _companyProjectHistory = decoded is Map && decoded['projects'] is List
            ? List<dynamic>.from(decoded['projects'])
            : [];
        _projectHistoryKey = cacheKey;
      }
    } catch (e) {
      debugPrint("Error fetching company project history: $e");
    }
    return _companyProjectHistory;
  }

  // Helper to merge company history and API search projects
  Future<List<dynamic>> _getProjectOptions(String filter) async {
    final lowerFilter = filter.toLowerCase();
    final compactFilter = lowerFilter.replaceAll(RegExp(r'[\s\-_.,()&/]+'), '');

    final List<dynamic> options = [];
    final List<dynamic> historyOptions = [];
    final pipelineProjIds = <String>{};

    // ดึงประวัติโครงการเฉพาะของเซลและบริษัทที่เลือก (เรียงตาม Smart Score จาก Backend แล้ว)
    var companyProjects = await _getCompanyProjectHistory();
    if (companyProjects.isEmpty && _selectedCompany?['isPipeline'] == true) {
      companyProjects = List<dynamic>.from(_selectedCompany!['projects'] ?? []);
    }

    for (var p in companyProjects) {
      final pId = p['id'].toString();
      pipelineProjIds.add(pId);
      final name = p['project_name']?.toString() ?? '';
      if (_matchesCompactFilter(name, lowerFilter, compactFilter)) {
        historyOptions.add({
          'id': pId,
          'project_name': name,
          'isPipeline': true,
          'isMine': p['is_mine'] == true,
          'needsFollowup': p['needs_followup'] == true,
          'project_type_id': p['project_type_id'],
          'product_category_id': p['product_category_id'],
        });
      }
    }

    // Add projects from API search
    try {
      final response = await ApiService.getProjects(query: filter);
      if (response.statusCode == 200) {
        var decoded = jsonDecode(response.body);
        var apiProjects = decoded is List
            ? decoded
            : (decoded['data'] ?? decoded['projects'] ?? []);

        for (var p in apiProjects) {
          final pId = p['id'].toString();
          if (!pipelineProjIds.contains(pId)) {
            options.add({
              'id': pId,
              'project_name': p['project_name']?.toString() ?? '',
              'isPipeline': false,
              'needsFollowup': false,
              'project_type_id': p['project_type_id'],
              'product_category_id': p['product_category_id'],
            });
          }
        }
      }
    } catch (e) {
      debugPrint("Error fetching projects search: $e");
    }

    final orderedOptions = <dynamic>[
      ...historyOptions,
      ...options,
    ];

    // Include the initial project if not present
    if (_selectedProject != null) {
      final spId = _selectedProject!['id'].toString();
      if (!orderedOptions.any((o) => o['id'].toString() == spId)) {
        orderedOptions.insert(0, _selectedProject!);
      }
    }

    return orderedOptions;
  }

  void _onProjectSelected(dynamic val) {
    setState(() {
      _selectedProject = val;
      if (val != null) {
        if (val['project_type_id'] != null)
          _selectedProjectType = val['project_type_id'].toString();
        if (val['product_category_id'] != null)
          _selectedCategory = val['product_category_id'].toString();
      }
    });
  }

  Future<void> _addNewCompany(String name, String? customerTypeId) async {
    try {
      final response = await ApiService.post(
        Uri.parse('${AppConfig.baseUrl}/companies'),
        body: jsonEncode({'name': name, 'customer_type_id': customerTypeId}),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        final company = Map<String, dynamic>.from(jsonDecode(response.body));
        final alreadyExists = company['already_exists'] == true;
        if (!mounted) return;
        setState(() {
          _selectedCompany = {
            ...company,
            'isPipeline': false,
          };
          _selectedProject = null;
          _projectHistoryKey = null;
          _companyProjectHistory = [];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              alreadyExists
                  ? 'พบบริษัทนี้ในระบบแล้ว เลือกให้อัตโนมัติ'
                  : 'เพิ่มบริษัทสำเร็จ',
            ),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        throw Exception('เพิ่มบริษัทไม่สำเร็จ (${response.statusCode})');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<bool> _addNewProject(String name) async {
    try {
      final response = await ApiService.post(
        Uri.parse('${AppConfig.baseUrl}/projects'),
        body: jsonEncode({'project_name': name}),
      );
      if (response.statusCode != 200 && response.statusCode != 201)
        return false;
      final project = Map<String, dynamic>.from(jsonDecode(response.body));
      if (!mounted) return true;
      setState(() {
        _allProjects.add(project);
        _selectedProject = project;
      });
      return true;
    } catch (e) {
      debugPrint('Error adding project: $e');
      return false;
    }
  }

  InputDecoration _dialogInputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.grey[400]),
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: Colors.white24),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: kLimeGreen),
      ),
    );
  }

  Future<void> _showAddCompanyDialog() async {
    final result = await showAddCompanyDialog(
      context: context,
      customerTypes: _customerTypes,
    );
    if (result == null || !mounted) return;

    if (result.isExisting) {
      final existing = Map<String, dynamic>.from(result.existingCompany!);
      setState(() {
        _selectedCompany = {
          ...existing,
          'isPipeline': false,
        };
        _selectedProject = null;
        _projectHistoryKey = null;
        _companyProjectHistory = [];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('เลือกบริษัทที่มีอยู่แล้ว: ${existing['name']}'),
          backgroundColor: Colors.green,
        ),
      );
      return;
    }

    await _addNewCompany(result.newName!, result.customerTypeId);
  }

  void _showAddProjectDialog() {
    final projectNameCtrl = TextEditingController();
    bool isSaving = false;
    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: kCardDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            'เพิ่มโครงการใหม่',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: projectNameCtrl,
            autofocus: true,
            style: const TextStyle(color: Colors.white),
            decoration: _dialogInputDecoration('ชื่อโครงการ *'),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
              child: const Text(
                'ยกเลิก',
                style: TextStyle(color: Colors.white54),
              ),
            ),
            TextButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = projectNameCtrl.text.trim();
                      if (name.isEmpty) return;
                      setDialogState(() => isSaving = true);
                      final success = await _addNewProject(name);
                      if (success && mounted) Navigator.pop(dialogContext);
                      if (!success && mounted)
                        setDialogState(() => isSaving = false);
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: kLimeGreen,
                      ),
                    )
                  : const Text(
                      'บันทึก',
                      style: TextStyle(
                        color: kLimeGreen,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addInlineButton(VoidCallback onTap) {
    return SizedBox(
      width: 44,
      height: 44,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          foregroundColor: Colors.white70,
          side: const BorderSide(color: Colors.white30),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: const Icon(Icons.add, size: 24),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.only(
          top: 20,
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        decoration: const BoxDecoration(
          color: kDarkBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.initialData != null
                      ? "แก้ไขแผนงาน"
                      : "สร้างแผนการเข้าพบลูกค้า",
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (_isReadOnly)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.greenAccent.withOpacity(0.1),
                  border: Border.all(
                    color: Colors.greenAccent.withOpacity(0.3),
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: Colors.greenAccent,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "แผนนี้เสร็จสิ้นแล้ว ไม่สามารถแก้ไขได้",
                        style: TextStyle(
                          color: Colors.greenAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32.0),
                  child: CircularProgressIndicator(color: kLimeGreen),
                ),
              )
            else
              Flexible(
                child: Opacity(
                  opacity: _isReadOnly ? 0.6 : 1.0,
                  child: IgnorePointer(
                    ignoring: _isReadOnly,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // --- Date ---
                          const Text(
                            "วันที่เข้าพบ",
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: _pickDate,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: kCardDark,
                                border: Border.all(color: Colors.white12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const Icon(
                                    Icons.calendar_month,
                                    color: Colors.white54,
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          const Text(
                            "เวลาเข้าพบ",
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              _timePickerField(
                                label: 'ตั้งแต่',
                                time: _startTime,
                                onTap: () => _pickTime(isStart: true),
                              ),
                              const SizedBox(width: 12),
                              _timePickerField(
                                label: 'ถึง',
                                time: _endTime,
                                onTap: () => _pickTime(isStart: false),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          if (widget.isAdmin &&
                              widget.adminUsersList.isNotEmpty) ...[
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              value: _selectedAssignToUserId,
                              decoration: InputDecoration(
                                labelText: 'มอบหมายให้',
                                labelStyle: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 13,
                                ),
                                filled: true,
                                fillColor: Colors.black26,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              dropdownColor: kCardDark,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: null,
                                  child: Row(
                                    children: const [
                                      CircleAvatar(
                                        radius: 12,
                                        backgroundColor: Colors.white24,
                                        child: Icon(
                                          Icons.person,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        "ตัวเอง",
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                ...widget.adminUsersList.map((u) {
                                  final name =
                                      u['full_name']?.toString() ??
                                      'Unknown User';
                                  final shortName = name.split(' ')[0];
                                  final avatar = u['avatar_url']?.toString();
                                  return DropdownMenuItem(
                                    value: u['id'].toString(),
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          radius: 12,
                                          backgroundColor: Colors.white24,
                                          backgroundImage:
                                              (avatar != null &&
                                                  avatar.isNotEmpty)
                                              ? NetworkImage(avatar)
                                              : null,
                                          child:
                                              (avatar == null || avatar.isEmpty)
                                              ? const Icon(
                                                  Icons.person,
                                                  size: 16,
                                                  color: Colors.white,
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            shortName,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                              onChanged: _isReadOnly
                                  ? null
                                  : (v) {
                                      setState(() {
                                        _selectedAssignToUserId = v;
                                        _selectedCompany = null;
                                        _selectedProject = null;
                                        _companyProjectHistory = [];
                                        _projectHistoryKey = null;
                                        _selectedProjectType = null;
                                        _selectedCategory = null;
                                      });
                                      // ดึง Pipeline บริษัทของเซลที่เลือกใหม่ทันที (โหมดแผนงาน)
                                      _fetchPipelineForUser(v);
                                    },
                            ),
                            const SizedBox(height: 16),
                          ],
                          // --- Company ---
                          Row(
                            children: [
                              const Text(
                                "บริษัท *",
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_isLoadingPipeline) ...[
                                const SizedBox(width: 8),
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: kLimeGreen,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  "กำลังปรับอันดับตามเซล...",
                                  style: TextStyle(
                                    color: kLimeGreen,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: DropdownSearch<dynamic>(
                                  items: (filter, loadProps) async =>
                                      _getCompanyOptions(filter),
                                  itemAsString: (item) => item['name'] ?? '',
                                  selectedItem: _selectedCompany,
                                  onChanged: (val) {
                                    setState(() {
                                      _selectedCompany = val;
                                      _selectedProject = null;
                                    });
                                  },
                                  compareFn: (i1, i2) => i1?['id'] == i2?['id'],
                                  decoratorProps: DropDownDecoratorProps(
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: kCardDark,
                                      hintText: "ค้นหา/เลือกบริษัท",
                                      hintStyle: const TextStyle(
                                        color: Colors.white38,
                                        fontSize: 13,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide.none,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 10,
                                          ),
                                    ),
                                  ),
                                  popupProps: PopupProps.menu(
                                    showSearchBox: true,
                                    menuProps: MenuProps(
                                      backgroundColor: kCardDark,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    searchFieldProps: TextFieldProps(
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: kDarkBg,
                                        hintText: "ค้นหาบริษัท...",
                                        hintStyle: const TextStyle(
                                          color: Colors.white38,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide: BorderSide.none,
                                        ),
                                      ),
                                    ),
                                    itemBuilder: (context, item, isSelected, isFocused) {
                                      final bool isPipe = item['isPipeline'] == true;
                                      final bool needsFollowup =
                                          item['needsFollowup'] == true;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 11,
                                        ),
                                        decoration: BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: Colors.white.withValues(
                                                alpha: 0.05,
                                              ),
                                            ),
                                          ),
                                          color: isSelected
                                              ? kLimeGreen.withValues(alpha: 0.1)
                                              : Colors.transparent,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.business_outlined,
                                              color: isSelected
                                                  ? kLimeGreen
                                                  : Colors.white38,
                                              size: 16,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                item['name'] ?? '',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: isSelected
                                                      ? kLimeGreen
                                                      : Colors.white,
                                                  fontWeight: isPipe
                                                      ? FontWeight.w600
                                                      : FontWeight.normal,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ),
                                            if (needsFollowup) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.orangeAccent
                                                      .withValues(alpha: 0.16),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: const Text(
                                                  'นัดติดตาม',
                                                  style: TextStyle(
                                                    color: Colors.orangeAccent,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _addInlineButton(_showAddCompanyDialog),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // --- Project ---
                          const Text(
                            "โครงการ",
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: DropdownSearch<dynamic>(
                                  items: (filter, loadProps) async =>
                                      _getProjectOptions(filter),
                                  itemAsString: (item) =>
                                      item['project_name'] ?? '',
                                  selectedItem: _selectedProject,
                                  onChanged: _onProjectSelected,
                                  compareFn: (i1, i2) => i1?['id'] == i2?['id'],
                                  decoratorProps: DropDownDecoratorProps(
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: kCardDark,
                                      hintText: "ค้นหา/เลือกโครงการ",
                                      hintStyle: const TextStyle(
                                        color: Colors.white38,
                                        fontSize: 13,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide.none,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 10,
                                          ),
                                    ),
                                  ),
                                  popupProps: PopupProps.menu(
                                    showSearchBox: true,
                                    menuProps: MenuProps(
                                      backgroundColor: kCardDark,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    searchFieldProps: TextFieldProps(
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: kDarkBg,
                                        hintText: "ค้นหาโครงการ...",
                                        hintStyle: const TextStyle(
                                          color: Colors.white38,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide: BorderSide.none,
                                        ),
                                      ),
                                    ),
                                    itemBuilder:
                                        (context, item, isSelected, isFocused) {
                                          final bool isMine =
                                              item['isMine'] == true;
                                          final bool isPipe =
                                              item['isPipeline'] == true;
                                          final bool needsFollowup =
                                              item['needsFollowup'] == true;
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 11,
                                            ),
                                            decoration: BoxDecoration(
                                              border: Border(
                                                bottom: BorderSide(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.05),
                                                ),
                                              ),
                                              color: isSelected
                                                  ? kLimeGreen.withValues(
                                                      alpha: 0.1,
                                                    )
                                                  : Colors.transparent,
                                            ),
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item['project_name'] ?? '',
                                                    style: TextStyle(
                                                      color: isSelected
                                                          ? kLimeGreen
                                                          : (isPipe
                                                                ? Colors.white
                                                                : Colors.white70),
                                                      fontWeight: isMine
                                                          ? FontWeight.w600
                                                          : FontWeight.normal,
                                                      fontSize: 13,
                                                    ),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (needsFollowup) ...[
                                                  const SizedBox(width: 8),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.orangeAccent
                                                          .withValues(alpha: 0.16),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            5,
                                                          ),
                                                    ),
                                                    child: const Text(
                                                      'ติดตามต่อ',
                                                      style: TextStyle(
                                                        color:
                                                            Colors.orangeAccent,
                                                        fontSize: 9.5,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          );
                                        },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _addInlineButton(_showAddProjectDialog),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // --- Type & Category ---
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "ประเภทโครงการ",
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      value:
                                          _projectTypes.any(
                                            (t) =>
                                                t['id'] == _selectedProjectType,
                                          )
                                          ? _selectedProjectType
                                          : null,
                                      dropdownColor: kCardDark,
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: kCardDark,
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide: BorderSide.none,
                                        ),
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 12,
                                        ),
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                      hint: const Text(
                                        "ไม่ระบุ",
                                        style: TextStyle(color: Colors.white38),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String>(
                                          value: null,
                                          child: Text(
                                            "ไม่ระบุ",
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                          ),
                                        ),
                                        ..._projectTypes
                                            .map<DropdownMenuItem<String>>(
                                              (pt) => DropdownMenuItem<String>(
                                                value: pt['id'].toString(),
                                                child: Text(
                                                  pt['name'].toString(),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  maxLines: 1,
                                                ),
                                              ),
                                            ),
                                      ],
                                      onChanged: (val) => setState(
                                        () => _selectedProjectType = val,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "หมวดหมู่สินค้า",
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      value:
                                          _productCategories.any(
                                            (c) => c['id'] == _selectedCategory,
                                          )
                                          ? _selectedCategory
                                          : null,
                                      dropdownColor: kCardDark,
                                      decoration: InputDecoration(
                                        filled: true,
                                        fillColor: kCardDark,
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          borderSide: BorderSide.none,
                                        ),
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 12,
                                        ),
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                      hint: const Text(
                                        "ไม่ระบุ",
                                        style: TextStyle(color: Colors.white38),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String>(
                                          value: null,
                                          child: Text(
                                            "ไม่ระบุ",
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                          ),
                                        ),
                                        ..._productCategories
                                            .map<DropdownMenuItem<String>>(
                                              (pc) => DropdownMenuItem<String>(
                                                value: pc['id'].toString(),
                                                child: Text(
                                                  pc['name'].toString(),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  maxLines: 1,
                                                ),
                                              ),
                                            ),
                                      ],
                                      onChanged: (val) => setState(
                                        () => _selectedCategory = val,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // --- Concept ---
                          const Text(
                            "แนวโครงการ / รายละเอียด",
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _conceptCtrl,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                            maxLines: 3,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: kCardDark,
                              hintText:
                                  "รายละเอียดเพิ่มเติม เช่น โปรเจ็กต์โรงแรม 5 ดาว...",
                              hintStyle: TextStyle(color: Colors.white38),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            if (_isReadOnly)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.lock, color: Colors.amber, size: 16),
                      SizedBox(width: 8),
                      Text(
                        "รายการนี้เสร็จสิ้นแล้ว ไม่สามารถแก้ไขได้",
                        style: TextStyle(color: Colors.amber, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _isReadOnly
                    ? () => Navigator.of(context).pop()
                    : (_selectedCompany == null || _isSaving
                          ? null
                          : _submitPlan),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isReadOnly
                      ? Colors.grey.shade800
                      : kLimeGreen,
                  foregroundColor: _isReadOnly ? Colors.white : Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  disabledBackgroundColor: Colors.grey.shade800,
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : Text(
                        _isReadOnly
                            ? "ปิดหน้าต่าง"
                            : (widget.initialData != null
                                  ? "บันทึกการแก้ไข"
                                  : "บันทึกแผนงาน"),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
