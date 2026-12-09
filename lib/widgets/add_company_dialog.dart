import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../constants.dart';
import '../services/api_service.dart';

class AddCompanyDialogResult {
  final Map<String, dynamic>? existingCompany;
  final String? newName;
  final String? customerTypeId;

  bool get isExisting => existingCompany != null;

  const AddCompanyDialogResult.existing(Map<String, dynamic> company)
      : existingCompany = company,
        newName = null,
        customerTypeId = null;

  const AddCompanyDialogResult.create({
    required String name,
    this.customerTypeId,
  })  : existingCompany = null,
        newName = name;
}

Future<AddCompanyDialogResult?> showAddCompanyDialog({
  required BuildContext context,
  required List<dynamic> customerTypes,
  String? initialCustomerTypeId,
}) {
  return showDialog<AddCompanyDialogResult>(
    context: context,
    builder: (_) => _AddCompanyDialog(
      customerTypes: customerTypes,
      initialCustomerTypeId: initialCustomerTypeId,
    ),
  );
}

class _AddCompanyDialog extends StatefulWidget {
  final List<dynamic> customerTypes;
  final String? initialCustomerTypeId;

  const _AddCompanyDialog({
    required this.customerTypes,
    this.initialCustomerTypeId,
  });

  @override
  State<_AddCompanyDialog> createState() => _AddCompanyDialogState();
}

class _AddCompanyDialogState extends State<_AddCompanyDialog> {
  static const Color _cardDark = Color(0xFF1C1C1E);
  static const Color _limeGreen = Color(0xFFD2E862);
  static final RegExp _invisibleCharsRe = RegExp(r'[\u200b\u200c\u200d\ufeff\xa0]');
  static final RegExp _trailingParenRe = RegExp(
    r'^(.*?)\s*\(([^()]*(?:\([^()]*\)[^()]*)*)\)\s*$',
  );
  static final RegExp _nonWordThaiRe = RegExp(r'[^a-z0-9\u0e00-\u0e7f]+');

  final TextEditingController _nameCtrl = TextEditingController();
  Timer? _debounce;
  int _requestSeq = 0;

  String? _selectedTypeId;
  String? _customerTypeError;
  String? _companyNameError;
  bool _isSearching = false;
  List<Map<String, dynamic>> _suggestions = [];
  Map<String, dynamic>? _exactDuplicate;

  @override
  void initState() {
    super.initState();
    if (widget.initialCustomerTypeId != null &&
        widget.customerTypes.any(
          (item) => item['id']?.toString() == widget.initialCustomerTypeId,
        )) {
      _selectedTypeId = widget.initialCustomerTypeId;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameCtrl.dispose();
    super.dispose();
  }

  static String _stripInvisible(String raw) {
    return raw.replaceAll(_invisibleCharsRe, '');
  }

  static String _normalizeCompanyKey(String raw) {
    var s = _stripInvisible(raw).toLowerCase();
    const suffixes = [
      'co., ltd.',
      'co.,ltd.',
      'co. ltd.',
      'co., ltd',
      'co.ltd.',
      'co.,ltd',
      'company limited',
      'public company limited',
      'plc.',
      'plc',
      'limited',
      'ltd.',
      'ltd',
      'inc.',
      'จำกัด (มหาชน)',
      'จำกัด',
      'บริษัท',
      'ห้างหุ้นส่วนจำกัด',
      'ห้างหุ้นส่วนสามัญ',
      'หจก.',
      'บจก.',
      'บมจ.',
    ];
    for (final w in suffixes) {
      s = s.replaceAll(w, ' ');
    }
    s = s.replaceAll('&', 'and');
    return s.replaceAll(_nonWordThaiRe, '');
  }

  static Set<String> _extractVariants(String name, [String? nameTh]) {
    final keys = <String>{};
    void addKey(String? val) {
      if (val == null) return;
      final k = _normalizeCompanyKey(val);
      if (k.length >= 2) keys.add(k);
    }

    final cleaned = _stripInvisible(name).trim();
    addKey(cleaned);
    final match = _trailingParenRe.firstMatch(cleaned);
    if (match != null) {
      final base = match.group(1)?.trim() ?? '';
      final inner = match.group(2)?.trim() ?? '';
      if (base.isNotEmpty && inner.isNotEmpty) {
        addKey(base);
        addKey(inner);
      }
    }
    addKey(nameTh);
    return keys;
  }

  String _resolveTypeName(dynamic typeId) {
    if (typeId == null) return '';
    final tid = typeId.toString();
    for (final item in widget.customerTypes) {
      if (item['id']?.toString() == tid) {
        return item['name']?.toString() ?? '';
      }
    }
    return '';
  }

  void _onNameChanged(String raw) {
    _debounce?.cancel();
    final q = _stripInvisible(raw).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_companyNameError != null && q.isNotEmpty) {
      setState(() => _companyNameError = null);
    }

    if (q.length < 2) {
      setState(() {
        _isSearching = false;
        _suggestions = [];
        _exactDuplicate = null;
      });
      return;
    }

    setState(() => _isSearching = true);
    final seq = ++_requestSeq;

    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final uri = Uri.parse(
          '${AppConfig.baseUrl}/companies?q=${Uri.encodeQueryComponent(q)}',
        );
        final res = await ApiService.get(uri);
        if (!mounted || seq != _requestSeq) return;

        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is List) {
            final top = decoded
                .take(5)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();

            final inputKeys = _extractVariants(q);
            Map<String, dynamic>? exactMatch;
            if (inputKeys.isNotEmpty) {
              for (final cand in top) {
                final candKeys = _extractVariants(
                  cand['name']?.toString() ?? '',
                  cand['name_th']?.toString(),
                );
                if (candKeys.any(inputKeys.contains)) {
                  exactMatch = cand;
                  break;
                }
              }
            }

            setState(() {
              _isSearching = false;
              _suggestions = top;
              _exactDuplicate = exactMatch;
            });
            return;
          }
        }
      } catch (_) {}

      if (!mounted || seq != _requestSeq) return;
      setState(() => _isSearching = false);
    });
  }

  InputDecoration _inputDecoration(String hint, {Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.grey[400]),
      suffixIcon: suffixIcon,
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: Colors.white24),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: _limeGreen),
      ),
    );
  }

  void _submitNew() {
    if (_exactDuplicate != null) return;
    final cleanName = _stripInvisible(_nameCtrl.text)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (_selectedTypeId == null) {
      setState(() => _customerTypeError = 'กรุณาเลือกประเภทลูกค้าก่อนบันทึก');
      return;
    }
    if (cleanName.isEmpty) {
      setState(() => _companyNameError = 'กรุณาระบุชื่อบริษัท');
      return;
    }
    Navigator.pop(
      context,
      AddCompanyDialogResult.create(
        name: cleanName,
        customerTypeId: _selectedTypeId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasExact = _exactDuplicate != null;
    final hasSimilar = !hasExact && _suggestions.isNotEmpty;

    return AlertDialog(
      backgroundColor: _cardDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      title: const Text(
        'เพิ่มบริษัทใหม่',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _selectedTypeId,
                isExpanded: true,
                decoration: _inputDecoration('เลือกประเภทลูกค้า *'),
                dropdownColor: _cardDark,
                style: const TextStyle(color: Colors.white),
                items: widget.customerTypes
                    .map(
                      (item) => DropdownMenuItem<String>(
                        value: item['id'].toString(),
                        child: Text(
                          item['name']?.toString() ?? '-',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) => setState(() {
                  _selectedTypeId = val;
                  _customerTypeError = null;
                }),
              ),
              if (_customerTypeError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _customerTypeError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                onChanged: _onNameChanged,
                decoration: _inputDecoration(
                  'ชื่อบริษัท *',
                  suffixIcon: _isSearching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _limeGreen,
                            ),
                          ),
                        )
                      : null,
                ),
              ),
              if (_companyNameError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _companyNameError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              if (hasExact) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.block_rounded,
                            color: Colors.redAccent,
                            size: 16,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'พบบริษัทนี้ในระบบแล้ว (ห้ามสร้างซ้ำ)',
                              style: TextStyle(
                                color: Colors.redAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _exactDuplicate!['name']?.toString() ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_resolveTypeName(_exactDuplicate!['customer_type_id'])
                          .isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            _resolveTypeName(
                              _exactDuplicate!['customer_type_id'],
                            ),
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _limeGreen,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => Navigator.pop(
                            context,
                            AddCompanyDialogResult.existing(_exactDuplicate!),
                          ),
                          icon: const Icon(Icons.check_circle_outline, size: 16),
                          label: const Text(
                            'ใช้บริษัทนี้',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (hasSimilar) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.amber,
                            size: 16,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'พบบริษัทที่คล้ายกันในระบบแล้ว (แตะเพื่อใช้แทนการสร้างใหม่)',
                              style: TextStyle(
                                color: Colors.amber,
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ..._suggestions.map((item) {
                        final typeLabel = _resolveTypeName(
                          item['customer_type_id'],
                        );
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item['name']?.toString() ?? '',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    if (typeLabel.isNotEmpty)
                                      Text(
                                        typeLabel,
                                        style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 10.5,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: _limeGreen,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () => Navigator.pop(
                                  context,
                                  AddCompanyDialogResult.existing(item),
                                ),
                                child: const Text(
                                  'ใช้ตัวนี้',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(
            'ยกเลิก',
            style: TextStyle(color: Colors.white54),
          ),
        ),
        TextButton(
          onPressed: hasExact ? null : _submitNew,
          child: Text(
            hasSimilar ? 'ยืนยันสร้างใหม่' : 'บันทึก',
            style: TextStyle(
              color: hasExact
                  ? Colors.white24
                  : (hasSimilar ? Colors.amber : _limeGreen),
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
