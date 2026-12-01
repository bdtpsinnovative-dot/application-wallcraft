// lib/screens/orders/purchase_order_screen.dart
import 'dart:convert';
import 'dart:ui';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dropdown_search/dropdown_search.dart';
import 'package:geolocator/geolocator.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:async';
import '../../constants.dart';
import '../../services/api_service.dart';
import 'order_history_screen.dart';
import '../notifications/NotificationScreen.dart';

import 'components/product_item_card.dart';
import 'components/add_project_dialog.dart';
import 'components/customer_info_card.dart';
import 'components/project_select_card.dart';

const Color kDarkBg = Color(0xFF000000);
const Color kGlowPurple = Color(0xFF111111);
const Color kCardDark = Color(0xFF1C1C1E);
const Color kPrimaryColor = Color(0xFFFFFFFF);
const Color kLimeGreen = Color(0xFFD2E862);

class PurchaseOrderScreen extends StatefulWidget {
  const PurchaseOrderScreen({super.key});

  /// 🧹 ล้างแคชข้อมูลทั้งหมดเมื่อ Logout หรือเปลี่ยน User
  static void clearCache() {
    _PurchaseOrderScreenState.clearCache();
  }

  @override
  State<PurchaseOrderScreen> createState() => _PurchaseOrderScreenState();
}

class _PurchaseOrderScreenState extends State<PurchaseOrderScreen>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _companyDropdownKey = GlobalKey<DropdownSearchState<dynamic>>();
  bool _startAnimation = false;

  String? _selectedCustomerType;
  // 🌟 เก็บเป็น Map เพื่อจำชื่อบริษัท
  Map<String, dynamic>? _selectedCompany;
  bool _isTypeManuallySelected = false;

  final _nameCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();

  List<dynamic> _selectedProjects = [];
  List<ProductItem> _orderItems = [ProductItem()];
  List<dynamic> _projectTypes = []; // 🟢 เพิ่มตัวนี้
  List<dynamic> _customerTypes = [];
  List<dynamic> _productCategories = [];
  List<dynamic> _projects = [];
  bool _isLoading = true;

  // 🌟 Static Cache for Dropdowns, Pipeline & Visit Plans (Instant 0ms Load!)
  static String? _cachedUserId;
  static Map<String, dynamic>? _cachedDropdownData;
  static List<dynamic>? _cachedPipelineData;
  static List<dynamic>? _cachedVisitPlanData;
  static Position? _cachedLastPosition;
  static Future<void>? _activeInitFuture;

  // 🧹 ล้างแคชทั้งหมดเมื่อออกจากระบบหรือเปลี่ยนผู้ใช้
  static void clearCache() {
    _cachedUserId = null;
    _cachedDropdownData = null;
    _cachedPipelineData = null;
    _cachedVisitPlanData = null;
    _cachedLastPosition = null;
    _activeInitFuture = null;
  }

  // 🌟 State for Pipeline & Visit Plans
  List<dynamic> _pipelineData = [];
  List<dynamic> _visitPlanData = [];
  bool _isVisitPlansReady = false;
  Position? _currentPosition; // 📍 เก็บพิกัดผู้ใช้
  bool _isDataReady = false;

  @override
  void initState() {
    super.initState();
    _checkUserAndLoadData();
  }

  Future<void> _checkUserAndLoadData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentUserId = prefs.getString('user_id');

      // 🔒 ถ้าตรวจพบว่ามีการสลับคนล็อกอิน (User ID ไม่ตรงกับแคชเดิม) ให้เคลียร์แคชเก่าทิ้งทันที!
      if (_cachedUserId != null && _cachedUserId != currentUserId) {
        clearCache();
      }
      _cachedUserId = currentUserId;
    } catch (_) {}

    // 1. โหลดข้อมูลจาก Static Cache ทันที (0ms ไม่ต้องรอโหลดใหม่)
    if (_cachedDropdownData != null) {
      _populateDropdownsFromCache(_cachedDropdownData!);
    }
    if (_cachedPipelineData != null) {
      _pipelineData = List.from(_cachedPipelineData!);
      _isDataReady = true;
    }
    if (_cachedVisitPlanData != null) {
      _visitPlanData = List.from(_cachedVisitPlanData!);
      _isVisitPlansReady = true;
    }
    if (_cachedLastPosition != null) {
      _currentPosition = _cachedLastPosition;
    }

    // 2. ซิงค์ข้อมูลล่าสุดจากเซิร์ฟเวอร์แบบเบื้องหลัง
    _activeInitFuture = _initAllData();
  }

  Future<void> _initAllData() async {
    await Future.wait([
      _fetchInitialData(),
      _fetchPipeline(),
      _fetchVisitPlans(),
      _fetchUserLocation(),
    ]);
    if (mounted) {
      setState(() {
        _isDataReady = true;
        _isLoading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _startAnimation = true);
      });
    }
  }

  Future<void> _fetchUserLocation() async {
    try {
      // 1. ดึง Last Known Position ก่อนทันที
      Position? lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null) {
        _cachedLastPosition = lastPos;
        if (mounted && _currentPosition == null) {
          setState(() => _currentPosition = lastPos);
        }
      }

      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return; // ไม่ได้เปิด GPS

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return; // ไม่อนุญาต
      }

      if (permission == LocationPermission.deniedForever)
        return; // ไม่อนุญาตถาวร

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 3),
      );
      _cachedLastPosition = position;
      if (mounted) {
        setState(() {
          _currentPosition = position;
        });
      }
    } catch (e) {
      debugPrint('Error getting location: $e');
    }
  }

  Future<void> _fetchVisitPlans() async {
    try {
      final response = await ApiService.getVisitPlans();
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = (data['visit_plans'] ?? []) as List<dynamic>;
        _cachedVisitPlanData = list;
        if (mounted) {
          setState(() {
            _visitPlanData = list;
            _isVisitPlansReady = true;
          });
        }
      } else if (mounted) {
        setState(() => _isVisitPlansReady = true);
      }
    } catch (e) {
      debugPrint("Error fetching visit plans: $e");
      if (mounted) setState(() => _isVisitPlansReady = true);
    }
  }

  Future<void> _fetchPipeline() async {
    try {
      final response = await ApiService.getPipeline();
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final list = (data['pipeline'] ?? []) as List<dynamic>;
        _cachedPipelineData = list;
        if (mounted) {
          setState(() {
            _pipelineData = list;
          });
        }
      }
    } catch (e) {
      debugPrint("Error fetching pipeline: $e");
    }
  }

  Future<void> _fetchInitialData() async {
    if (_cachedDropdownData != null) {
      _populateDropdownsFromCache(_cachedDropdownData!);
      _fetchDropdownData(isSilent: true);
    } else {
      _fetchDropdownData();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _startAnimation = true);
    });
  }

  void _populateDropdownsFromCache(Map<String, dynamic> data) {
    if (!mounted) return;
    final rawProjects = (data['projects'] ?? []) as List<dynamic>;
    setState(() {
      _customerTypes = data['customer_types'] ?? [];
      _productCategories = data['product_categories'] ?? [];
      _projects = rawProjects.where((p) {
        final name = (p['project_name'] ?? '').toString().trim();
        if (name.isEmpty || name == '-') return false;
        final lower = name.toLowerCase();
        if (lower.contains('ไม่ระบุโครงการ') ||
            lower.contains('ไม่มีการระบุโครงการ') ||
            lower.contains('ไม่ระบุชื่อโครงการ') ||
            lower == 'ไม่ระบุ') {
          return false;
        }
        return true;
      }).toList();
      _projectTypes = data['project_types'] ?? [];
      _isLoading = false;
    });
  }

  Future<void> _fetchDropdownData({bool isSilent = false}) async {
    if (!isSilent) setState(() => _isLoading = true);
    final url = Uri.parse('${AppConfig.baseUrl}/orders');
    try {
      final response = await ApiService.get(url);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _cachedDropdownData = data;
        _populateDropdownsFromCache(data);
      }
    } catch (e) {
      if (!isSilent) setState(() => _isLoading = false);
    }
  }

  double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    return Geolocator.distanceBetween(lat1, lon1, lat2, lon2); // returns meters
  }

  Future<List<dynamic>> _getCompanies(String filter) async {
    // Wait for visit-plan data before showing general companies. This prevents
    // the dropdown from appearing to have no plans while the request is slow.
    if (!_isVisitPlansReady && _activeInitFuture != null) {
      try {
        await _activeInitFuture!.timeout(const Duration(seconds: 15));
      } catch (_) {}
    }

    if (!_isVisitPlansReady) return [];

    List<dynamic> results = [];
    final lowerFilter = filter.toLowerCase();

    if (_currentPosition == null && _cachedLastPosition != null) {
      _currentPosition = _cachedLastPosition;
    }
    if (_currentPosition == null) {
      try {
        _currentPosition = await Geolocator.getLastKnownPosition();
      } catch (_) {}
    }

    final visitPlanResults = <dynamic>[];

    // 1. 📅 กรอง Visit Plans มาก่อนสุด
    if (_visitPlanData.isNotEmpty) {
      for (var vp in _visitPlanData) {
        if (vp['companies'] != null && vp['companies']['name'] != null) {
          final compName = vp['companies']['name'].toString().toLowerCase();
          if (compName.contains(lowerFilter)) {
            final Map<String, dynamic> companyData = Map<String, dynamic>.from(
              vp['companies'],
            );
            final plannedDate = DateTime.tryParse(
              vp['planned_date']?.toString() ?? '',
            );
            final endTime = vp['end_time']?.toString();
            final isPending = vp['status'] == null || vp['status'] == 'pending';
            var isOverdue = false;
            if (isPending && plannedDate != null) {
              final endParts = endTime?.split(':') ?? [];
              final endMinutes = endParts.length >= 2
                  ? ((int.tryParse(endParts[0]) ?? 23) * 60 +
                        (int.tryParse(endParts[1]) ?? 59))
                  : 23 * 60 + 59;
              final endDateTime = DateTime(
                plannedDate.toLocal().year,
                plannedDate.toLocal().month,
                plannedDate.toLocal().day,
                endMinutes ~/ 60,
                endMinutes % 60,
              );
              isOverdue = endDateTime.isBefore(DateTime.now());
            }
            visitPlanResults.add({
              ...companyData,
              'is_visit_plan': true,
              'is_visit_plan_overdue': isOverdue,
              'visit_plan_data': vp, // แนบข้อมูลแผนงานทั้งหมดไปใช้ตอนเลือก
            });
          }
        }
      }
    }
    visitPlanResults.sort((a, b) {
      final aOverdue = a['is_visit_plan_overdue'] == true;
      final bOverdue = b['is_visit_plan_overdue'] == true;
      if (aOverdue != bOverdue) return aOverdue ? -1 : 1;
      final aDate =
          DateTime.tryParse(
            a['visit_plan_data']?['planned_date']?.toString() ?? '',
          ) ??
          DateTime.now();
      final bDate =
          DateTime.tryParse(
            b['visit_plan_data']?['planned_date']?.toString() ?? '',
          ) ??
          DateTime.now();
      return aDate.compareTo(bDate);
    });
    results.addAll(visitPlanResults);

    // 2. 🌟 กรอง Pipeline Companies
    if (_pipelineData.isNotEmpty) {
      List<dynamic> pipelineResults = [];
      int apiIndex = 0;
      for (var p in _pipelineData) {
        if (p['company'] != null && p['company']['name'] != null) {
          final compName = p['company']['name'].toString().toLowerCase();
          final compNameTh =
              (p['company']['name_th']?.toString() ?? '').toLowerCase();
          final compactFilter = lowerFilter.replaceAll(RegExp(r'[\s\-_.,()&/]+'), '');
          final compactName =
              '$compName$compNameTh'.replaceAll(RegExp(r'[\s\-_.,()&/]+'), '');
          if (compName.contains(lowerFilter) ||
              compNameTh.contains(lowerFilter) ||
              (compactFilter.length >= 2 && compactName.contains(compactFilter))) {
            // เช็คว่าไม่ได้เป็น Visit Plan ไปแล้ว
            if (!results.any((r) => r['id'] == p['company']['id'])) {
              final Map<String, dynamic> pipelineCompanyData =
                  Map<String, dynamic>.from(p['company']);

              bool isNearby = false;
              if (_currentPosition != null &&
                  pipelineCompanyData['lat'] != null &&
                  pipelineCompanyData['lng'] != null) {
                double distance = Geolocator.distanceBetween(
                  _currentPosition!.latitude,
                  _currentPosition!.longitude,
                  (pipelineCompanyData['lat'] as num).toDouble(),
                  (pipelineCompanyData['lng'] as num).toDouble(),
                );
                debugPrint(
                  "[GPS Debug] Company: ${pipelineCompanyData['name']}, User: ${_currentPosition!.latitude}, ${_currentPosition!.longitude}, Comp: ${pipelineCompanyData['lat']}, ${pipelineCompanyData['lng']}, Distance: ${distance}m",
                );
                if (distance <= 750) {
                  // 750 meters
                  isNearby = true;
                  pipelineCompanyData['distance_m'] = distance;
                }
              }

              bool isMine = p['is_mine'] == true;
              bool isTeam = p['is_team'] == true && !isMine;
              bool isGlobal = p['is_global'] == true && !isMine && !isTeam;
              bool isTeamOrGlobal = isTeam || isGlobal;

              List<dynamic> targetProjects = [];
              if (p['projects'] != null) {
                for (var proj in p['projects']) {
                  if (proj['is_mine'] == true || isTeamOrGlobal) {
                    targetProjects.add(proj);
                  }
                }
              }

              if (targetProjects.isEmpty && !isNearby && !isTeamOrGlobal)
                continue;

              pipelineResults.add({
                ...pipelineCompanyData,
                'is_pipeline': true,
                'is_nearby': isNearby,
                'is_mine': isMine,
                'is_team': isTeam,
                'is_global': isGlobal,
                'projects': targetProjects,
                'api_index': apiIndex++,
              });
            }
          }
        }
      }

      // Sort logic:
      // 1. ALL NEARBY companies (both ours 🏢 and team 👥) that are in proximity come FIRST at the very top! (sorted closest distance first)
      // 2. Below nearby: Our personal companies (🏢) sorted by frequency (api_index)
      // 3. Below our personal: Team recommended companies (👥) sorted by frequency (api_index)
      pipelineResults.sort((a, b) {
        bool aNear = a['is_nearby'] == true;
        bool bNear = b['is_nearby'] == true;

        // 1. Nearby companies (within area <= 750m) always come to the VERY TOP!
        if (aNear && !bNear) return -1;
        if (!aNear && bNear) return 1;
        if (aNear && bNear) {
          // Within nearby: Ours before team, then by closest distance
          bool aTeam = a['is_team'] == true || a['is_global'] == true;
          bool bTeam = b['is_team'] == true || b['is_global'] == true;
          if (!aTeam && bTeam) return -1;
          if (aTeam && !bTeam) return 1;

          double distA = (a['distance_m'] as num?)?.toDouble() ?? 999999.0;
          double distB = (b['distance_m'] as num?)?.toDouble() ?? 999999.0;
          return distA.compareTo(distB);
        }

        // 2. Non-nearby companies: Personal companies (🏢) come before Team companies (👥)
        bool aTeam = a['is_team'] == true || a['is_global'] == true;
        bool bTeam = b['is_team'] == true || b['is_global'] == true;
        if (!aTeam && bTeam) return -1; // ของเรามาก่อนของทีมเสมอ
        if (aTeam && !bTeam) return 1; // ของทีมไปอยู่ท้ายเสมอ

        return (a['api_index'] as int? ?? 0).compareTo(
          b['api_index'] as int? ?? 0,
        );
      });

      results.addAll(pipelineResults);
    }

    // 3. 🏢 ดึงบริษัททั้งหมดจากฐานข้อมูลมา "ต่อท้ายลิสต์" (แบบธรรมดา)
    String urlStr = '${AppConfig.baseUrl}/companies?q=$filter';
    if (_isTypeManuallySelected &&
        _selectedCustomerType != null &&
        _selectedCustomerType!.isNotEmpty) {
      urlStr += '&type_id=$_selectedCustomerType';
    }
    final url = Uri.parse(urlStr);
    try {
      final response = await ApiService.get(url);
      if (response.statusCode == 200) {
        final apiCompanies = jsonDecode(response.body) as List<dynamic>;

        // กรองเอาบริษัทที่มีใน Results ไปแล้วออก จะได้ไม่ขึ้นซ้ำ
        final existingIds = results.map((c) => c['id']).toSet();
        for (var ac in apiCompanies) {
          if (ac is Map && !existingIds.contains(ac['id'])) {
            results.add(Map<String, dynamic>.from({
              ...Map<String, dynamic>.from(ac),
              'is_general': true, // บริษัททั่วไปในระบบ
            }));
          }
        }
      }
    } catch (e) {
      debugPrint('Error fetching all companies: $e');
    }

    return results;
  }

  Future<bool> _createNewProject(String projectName) async {
    final url = Uri.parse('${AppConfig.baseUrl}/projects');
    try {
      final response = await ApiService.post(
        url,
        body: jsonEncode({'project_name': projectName}),
      );
      if (response.statusCode == 200) {
        final newProject = jsonDecode(response.body);
        setState(() {
          _projects.add(newProject);
          _selectedProjects = List.from(_selectedProjects)..add(newProject);
          _syncProductItemsToSelectedProjects();
        });
        return true;
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
    }
    return false;
  }

  void _showSimpleDialog(String title, String msg) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardDark,
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(msg, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("ตกลง", style: TextStyle(color: kPrimaryColor)),
          ),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>?> _getAuditData() async {
    bool serviceEnabled;
    LocationPermission permission;
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted)
        _showSimpleDialog(
          "กรุณาเปิด GPS",
          "คุณต้องเปิดใช้งานตำแหน่งที่ตั้ง (Location) ก่อนทำการบันทึกข้อมูลครับ",
        );
      return null;
    }
    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted)
          _showSimpleDialog(
            "สิทธิ์ถูกปฏิเสธ",
            "แอปต้องการสิทธิ์เข้าถึงตำแหน่งเพื่อยืนยันจุดที่บันทึกข้อมูลครับ",
          );
        return null;
      }
    }
    if (permission == LocationPermission.deniedForever) {
      if (mounted)
        _showSimpleDialog(
          "สิทธิ์ถูกปิดกั้นถาวร",
          "กรุณาเข้าไปเปิดสิทธิ์ตำแหน่ง (Location) ในหน้าตั้งค่าของเครื่องครับ",
        );
      return null;
    }
    Position? bestPosition;
    StreamSubscription<Position>? positionStream;
    try {
      positionStream =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.best,
              distanceFilter: 0,
            ),
          ).listen((Position position) {
            if (bestPosition == null ||
                position.accuracy < bestPosition!.accuracy) {
              bestPosition = position;
            }
          });
      for (int i = 0; i < 50; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
        if (bestPosition != null && bestPosition!.accuracy <= 15.0) break;
      }
      await positionStream.cancel();
      bestPosition ??= await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 3),
      );
      if (bestPosition!.isMocked) {
        if (mounted)
          _showSimpleDialog(
            "ตรวจพบการทุจริต",
            "กรุณาปิดแอปจำลองตำแหน่ง (Fake GPS) ก่อนบันทึกข้อมูลครับ",
          );
        return null;
      }
      if (bestPosition!.accuracy > 150.0) {
        if (mounted)
          _showSimpleDialog(
            "สัญญาณ GPS อ่อนมาก",
            "ความแม่นยำต่ำเกินไป กรุณาเดินออกไปใกล้หน้าต่างหรือที่โล่งเพื่อบันทึกครับ",
          );
        return null;
      }
      DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
      Map<String, dynamic> deviceData = {};
      if (Platform.isAndroid) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        deviceData = {
          "os": "Android",
          "brand": androidInfo.brand,
          "model": androidInfo.model,
          "version": androidInfo.version.release,
        };
      } else if (Platform.isIOS) {
        IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        deviceData = {
          "os": "iOS",
          "brand": "Apple",
          "model": iosInfo.utsname.machine,
          "version": iosInfo.systemVersion,
        };
      }
      return {
        "location": {
          "lat": bestPosition!.latitude,
          "lng": bestPosition!.longitude,
          "accuracy": bestPosition!.accuracy,
          "captured_at": DateTime.now().toIso8601String(),
        },
        "device": deviceData,
      };
    } catch (e) {
      if (positionStream != null) await positionStream.cancel();
      if (mounted)
        _showSimpleDialog(
          "เกิดข้อผิดพลาด",
          "ไม่สามารถดึงตำแหน่งได้ กรุณาลองใหม่อีกครั้ง",
        );
      return null;
    }
  }

  Future<void> _submitOrder() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    if (_selectedCompany == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("กรุณาเลือกบริษัทก่อนบันทึกข้อมูล"),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    final auditData = await _getAuditData();
    if (auditData == null) {
      setState(() => _isLoading = false);
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('auth_token');
      final userId = prefs.getString('user_id');

      List<Map<String, dynamic>> itemsPayload = [];
      for (var item in _orderItems) {
        List<String> itemImagesBase64 = [];
        for (var f in item.itemImages) {
          itemImagesBase64.add(base64Encode(await f.readAsBytes()));
        }
        List<Map<String, dynamic>> projectUsages = [];
        for (var projectId in item.selectedProjectIds) {
          String areaText = item.projectAreaControllers[projectId]?.text ?? "0";
          dynamic matchedProj;
          for (var p in _projects) {
            if (p != null && p['id']?.toString() == projectId.toString()) {
              matchedProj = p;
              break;
            }
          }
          final pName = matchedProj != null ? (matchedProj['project_name']?.toString() ?? '') : '';

          projectUsages.add({
            'project_id': projectId,
            'project_name': pName,
            'area_sqm': areaText,

            // 🌟 🌟 🌟 จุดที่นายถาม คือตรงนี้ครับนาย! 🌟 🌟 🌟
            // ส่งประเภทโครงการที่เซลส์เลือกในการ์ด แนบไปพร้อมกับโครงการที่ติ๊ก
            'project_type_id': item.projectTypeId,
            'queue_level': item.queueLevel,
            'project_year': item.projectYearCtrl.text.trim(),
          });
        }

        itemsPayload.add({
          'product_category_id': item.categoryId,
          'interest_level': item.interestLevel,
          'note': item.noteCtrl.text,
          'project_type_id': item.projectTypeId,
          'queue_level': item.queueLevel,
          'project_year': item.projectYearCtrl.text.trim(),
          'project_usage': projectUsages,
          'images': itemImagesBase64,
        });
      }

      final response = await ApiService.post(
        Uri.parse('${AppConfig.baseUrl}/orders'),
        body: jsonEncode({
          'token': token,
          'user_id': userId,
          'customer_type_id': _selectedCustomerType,
          'company_id': _selectedCompany?['id']?.toString(),
          'company_name': _selectedCompany?['name']?.toString(),
          'customer_name': _nameCtrl.text,
          'phone': _contactCtrl.text,
          'items': itemsPayload,
          'audit_log': auditData,
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        if (mounted) {
          // 🧹 เคลียร์แคชเฉพาะแผนการเข้าพบ (Visit Plan) ของบริษัทนี้ออกทันทีเมื่อเช็คอิน/บันทึกสำเร็จ
          if (_selectedCompany != null) {
            final compId = _selectedCompany?['id']?.toString();
            if (compId != null) {
              _cachedVisitPlanData?.removeWhere(
                (vp) =>
                    vp['company_id']?.toString() == compId ||
                    vp['companies']?['id']?.toString() == compId,
              );
              _visitPlanData.removeWhere(
                (vp) =>
                    vp['company_id']?.toString() == compId ||
                    vp['companies']?['id']?.toString() == compId,
              );
            }
          }

          // ซิงค์แผนงานล่าสุดจากเซิร์ฟเวอร์เบื้องหลัง
          _fetchVisitPlans();

          NotificationScreen.invalidateCache();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('บันทึกข้อมูลสำเร็จ'),
              backgroundColor: Colors.green,
            ),
          );
          _formKey.currentState?.reset();
          _companyDropdownKey.currentState?.clear();
          setState(() {
            _nameCtrl.clear();
            _contactCtrl.clear();
            _selectedCustomerType = null;
            _selectedCompany = null;
            _selectedProjects = [];
            _orderItems = [ProductItem()];
            _isTypeManuallySelected = false;
          });
        }
      } else {
        throw "เกิดข้อผิดพลาดในการบันทึกข้อมูล";
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Colors.redAccent,
          ),
        );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // 🚀 ฟังก์ชันบันทึกบริษัทใหม่
  Future<void> _addNewCompany(String name, String? typeId) async {
    final response = await ApiService.post(
      Uri.parse('${AppConfig.baseUrl}/companies'),
      body: jsonEncode({'name': name, 'customer_type_id': typeId}),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final newComp = jsonDecode(response.body);
      setState(() {
        _selectedCompany = newComp;
        if (typeId != null) _selectedCustomerType = typeId;
      });
      _companyDropdownKey.currentState?.changeSelectedItem(newComp);
    }
  }

  // 🚀 ฟังก์ชันบันทึกประเภทลูกค้าใหม่
  Future<void> _addNewCustomerType(String name) async {
    final response = await ApiService.post(
      Uri.parse('${AppConfig.baseUrl}/customer_types'),
      body: jsonEncode({'name': name}),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final newType = jsonDecode(response.body);
      setState(() {
        _customerTypes.add(newType);
        _selectedCustomerType = newType['id'].toString();
      });
    }
  }

  // Helper สำหรับหน้าต่าง Dialog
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

  // 🌟🌟🌟 ฟังก์ชันแสดง Dialog กลางจอ (เพิ่มบริษัท) 🌟🌟🌟
  void _showAddCompanyDialog() {
    String? tempTypeId = _selectedCustomerType;
    String? customerTypeError;
    final companyNameCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDiaState) => AlertDialog(
          backgroundColor: kCardDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            "เพิ่มบริษัทใหม่",
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 🔽 ช่องเลือกประเภทลูกค้าใน Dialog
              DropdownButtonFormField<String>(
                value: tempTypeId,
                isExpanded: true,
                decoration: _dialogInputDecoration("เลือกประเภทลูกค้า *"),
                dropdownColor: kCardDark,
                style: const TextStyle(color: Colors.white),
                items: _customerTypes
                    .map(
                      (item) => DropdownMenuItem<String>(
                        value: item['id'].toString(),
                        child: Text(
                          item['name'] ?? '-',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) => setDiaState(() {
                  tempTypeId = val;
                  customerTypeError = null;
                }),
              ),
              if (customerTypeError != null) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    customerTypeError!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // 📝 ช่องกรอกชื่อบริษัทใน Dialog
              TextField(
                controller: companyNameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: _dialogInputDecoration("ชื่อบริษัท *"),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                "ยกเลิก",
                style: TextStyle(color: Colors.white54),
              ),
            ),
            TextButton(
              onPressed: () {
                if (companyNameCtrl.text.trim().isNotEmpty) {
                  _addNewCompany(companyNameCtrl.text.trim(), tempTypeId);
                  Navigator.pop(ctx);
                }
              },
              child: const Text(
                "บันทึก",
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

  // 🌟🌟🌟 ฟังก์ชันแสดง Dialog กลางจอ (เพิ่มประเภทลูกค้า) 🌟🌟🌟
  void _showAddCustomerTypeDialog() {
    final typeNameCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardDark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          "เพิ่มประเภทลูกค้าใหม่",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: typeNameCtrl,
          style: const TextStyle(color: Colors.white),
          decoration: _dialogInputDecoration("ชื่อประเภทลูกค้า *"),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              "ยกเลิก",
              style: TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () {
              if (typeNameCtrl.text.isNotEmpty) {
                _addNewCustomerType(typeNameCtrl.text);
                Navigator.pop(ctx);
              }
            },
            child: const Text(
              "บันทึก",
              style: TextStyle(color: kLimeGreen, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          backgroundColor: kDarkBg,
          body: Stack(
            children: [
              Column(
                children: [
                  if (_isLoading)
                    const LinearProgressIndicator(
                      color: kLimeGreen,
                      backgroundColor: Colors.transparent,
                    ),
                  _buildHeader(context),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 10,
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          children: [
                            _buildAnimatedCard(
                              index: 0,
                              child: CustomerInfoCard(
                                customerTypes: _customerTypes,
                                selectedCustomerType: _selectedCustomerType,
                                companyDropdownKey: _companyDropdownKey,
                                getCompanies: _getCompanies,
                                selectedCompany:
                                    _selectedCompany, // 🌟 ส่งข้อมูลเป็น Map
                                nameCtrl: _nameCtrl,
                                contactCtrl: _contactCtrl,
                                onAddCustomerType:
                                    _showAddCustomerTypeDialog, // 🌟 เรียก Dialog
                                onAddCompany:
                                    _showAddCompanyDialog, // 🌟 เรียก Dialog
                                onCustomerTypeChanged: (val) {
                                  setState(() {
                                    _selectedCustomerType = val;
                                    _isTypeManuallySelected = true;
                                  });
                                },
                                onCompanyChanged: (rawVal) {
                                  final val = rawVal != null && rawVal is Map
                                      ? Map<String, dynamic>.from(rawVal)
                                      : null;
                                  setState(() {
                                    if (val != null) {
                                      _selectedCompany = val;
                                      final customerTypeId =
                                          val['customer_type_id']?.toString();
                                      _selectedCustomerType =
                                          customerTypeId == null ||
                                              customerTypeId.isEmpty
                                          ? null
                                          : customerTypeId;
                                      _isTypeManuallySelected = false;
                                      // 📅 Visit Plan Logic: Auto-fill everything
                                      if (val['is_visit_plan'] == true &&
                                          val['visit_plan_data'] != null) {
                                        final vp = val['visit_plan_data'];

                                        // Auto-select project
                                        if (vp['projects'] != null) {
                                          final p = vp['projects'];
                                          if (!_projects.any(
                                            (existing) =>
                                                existing['id'] == p['id'],
                                          )) {
                                            _projects.add(p);
                                          }
                                          if (!_selectedProjects.any(
                                            (sp) => sp['id'] == p['id'],
                                          )) {
                                            _selectedProjects = List.from(
                                              _selectedProjects,
                                            )..add(p);
                                            _syncProductItemsToSelectedProjects();
                                          }
                                        }

                                        // Auto-fill ProductItem (assuming first item)
                                        if (_orderItems.isNotEmpty) {
                                          final firstItem = _orderItems[0];

                                          if (vp['project_type_id'] != null) {
                                            firstItem.projectTypeId =
                                                vp['project_type_id']
                                                    .toString();
                                          }

                                          if (vp['product_category_id'] !=
                                              null) {
                                            firstItem.categoryId =
                                                vp['product_category_id']
                                                    .toString();
                                          }

                                          if (vp['project_concept'] != null) {
                                            firstItem.noteCtrl.text =
                                                vp['project_concept'];
                                          }
                                        }
                                      }
                                      // 🌟 Pipeline Logic: Load active projects (only if not a visit plan)
                                      else if (val['is_pipeline'] == true &&
                                          val['projects'] != null) {
                                        final rawActiveProjs =
                                            val['projects'] as List<dynamic>;
                                        final activeProjs = rawActiveProjs
                                            .where((ap) {
                                              final name =
                                                  (ap['project_name'] ?? '')
                                                      .toString()
                                                      .trim();
                                              if (name.isEmpty || name == '-')
                                                return false;
                                              final lower = name.toLowerCase();
                                              if (lower.contains(
                                                    'ไม่ระบุโครงการ',
                                                  ) ||
                                                  lower.contains(
                                                    'ไม่มีการระบุโครงการ',
                                                  ) ||
                                                  lower.contains(
                                                    'ไม่ระบุชื่อโครงการ',
                                                  ) ||
                                                  lower == 'ไม่ระบุ') {
                                                return false;
                                              }
                                              return true;
                                            })
                                            .toList();

                                        // Sort _projects so that activeProjs are at the top
                                        List<dynamic> sortedProjects = [];
                                        List<dynamic> activeList = [];
                                        List<dynamic> otherList = [];

                                        for (var p in _projects) {
                                          if (activeProjs.any(
                                            (ap) => ap['id'] == p['id'],
                                          )) {
                                            p['is_mine'] = true;
                                            activeList.add(p);
                                          } else {
                                            otherList.add(p);
                                          }
                                        }

                                        // Ensure all activeProjs are included even if they weren't in _projects
                                        for (var ap in activeProjs) {
                                          if (!activeList.any(
                                            (p) => p['id'] == ap['id'],
                                          )) {
                                            activeList.add(ap);
                                          }
                                        }

                                        sortedProjects.addAll(activeList);
                                        sortedProjects.addAll(otherList);
                                        _projects = sortedProjects;
                                      }
                                    } else {
                                      _selectedCompany = null;
                                      _selectedCustomerType = null;
                                      _isTypeManuallySelected = false;
                                    }
                                  });
                                },
                              ),
                            ),
                            const SizedBox(height: 20),
                            _buildAnimatedCard(
                              index: 1,
                              child: ProjectSelectCard(
                                projects: _projects,
                                selectedProjects: _selectedProjects,
                                onProjectsChanged: (val) => setState(() {
                                  _selectedProjects = val;
                                  _syncProductItemsToSelectedProjects();
                                }),
                                onAddProject: () {
                                  FocusScope.of(context).unfocus();
                                  _showAddProjectDialog();
                                },
                              ),
                            ),
                            const SizedBox(height: 20),
                            _buildAnimatedCard(
                              index: 2,
                              child: _buildSectionCard(
                                title: "รายละเอียดสินค้า",
                                icon: Icons.inventory_2_rounded,
                                padding: 5,
                                content: [
                                  ListView.separated(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: _orderItems.length,
                                    separatorBuilder: (_, __) => Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 20,
                                      ),
                                      child: Divider(
                                        color: Colors.white.withOpacity(0.1),
                                      ),
                                    ),
                                    itemBuilder: (ctx, index) {
                                      final item = _orderItems[index];
                                      final itemProjects =
                                          item.targetProjectId == null
                                          ? _selectedProjects
                                          : _selectedProjects
                                                .where(
                                                  (project) =>
                                                      _projectId(project) ==
                                                      item.targetProjectId,
                                                )
                                                .toList();
                                      return ProductItemCard(
                                        key: ValueKey(item),
                                        index: index,
                                        item: item,
                                        productCategories: _productCategories,
                                        projects: itemProjects,
                                        projectTypes: _projectTypes,
                                        lockProjectSelection:
                                            item.targetProjectId != null,
                                        onDelete: () => setState(
                                          () => _orderItems.removeAt(index),
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 24),
                                  _buildAddItemButton(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 40),
                            _buildSubmitButton(),
                            const SizedBox(height: 60),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _projectId(dynamic project) => project?['id']?.toString();

  ProductItem _newProductItemForProject(dynamic project) {
    final projectId = _projectId(project);
    final item = ProductItem(targetProjectId: projectId);
    if (projectId != null) {
      item.selectedProjectIds.add(projectId);
      item.projectAreaControllers[projectId] = TextEditingController();
    }
    return item;
  }

  void _assignItemToProject(ProductItem item, dynamic project) {
    final projectId = _projectId(project);
    item.targetProjectId = projectId;
    item.selectedProjectIds
      ..clear()
      ..addAll(projectId == null ? const [] : [projectId]);
    if (projectId != null) {
      item.projectAreaControllers.putIfAbsent(
        projectId,
        () => TextEditingController(),
      );
    }
  }

  void _syncProductItemsToSelectedProjects() {
    final projectsById = <String, dynamic>{
      for (final project in _selectedProjects)
        if (_projectId(project) != null) _projectId(project)!: project,
    };

    _orderItems.removeWhere(
      (item) =>
          item.targetProjectId != null &&
          !projectsById.containsKey(item.targetProjectId),
    );

    for (final entry in projectsById.entries) {
      final alreadyHasItem = _orderItems.any(
        (item) => item.targetProjectId == entry.key,
      );
      if (alreadyHasItem) continue;

      final unassignedItem = _orderItems.cast<ProductItem?>().firstWhere(
        (item) => item?.targetProjectId == null,
        orElse: () => null,
      );
      if (unassignedItem != null) {
        _assignItemToProject(unassignedItem, entry.value);
      } else {
        _orderItems.add(_newProductItemForProject(entry.value));
      }
    }

    if (_orderItems.isEmpty) {
      _orderItems.add(ProductItem());
    }
  }

  // --- Widgets ---
  Widget _buildAddItemButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          FocusScope.of(context).unfocus();
          setState(() {
            if (_selectedProjects.isEmpty) {
              _orderItems.add(ProductItem());
            } else {
              _orderItems.add(
                _newProductItemForProject(_selectedProjects.first),
              );
            }
          });
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(
              color: kPrimaryColor.withOpacity(0.5),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(16),
            color: kPrimaryColor.withOpacity(0.05),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_circle_rounded, color: kPrimaryColor, size: 20),
              SizedBox(width: 8),
              Text(
                "เพิ่มรายการสินค้า",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: kPrimaryColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return _buildAnimatedCard(
      index: 3,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _submitOrder,
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          backgroundColor: _isLoading ? Colors.white30 : kPrimaryColor,
        ),
        child: Center(
          child: _isLoading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Text(
                  "บันทึก",
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 50, 20, 16),
      color: kDarkBg.withOpacity(0.95),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
          ),
          const Text(
            "New Record",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const OrderHistoryScreen(),
              ),
            ),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.history_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnimatedCard({required int index, required Widget child}) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 600),
      opacity: _startAnimation ? 1.0 : 0.0,
      child: AnimatedContainer(
        duration: Duration(milliseconds: 600 + (index * 150)),
        transform: Matrix4.translationValues(0, _startAnimation ? 0 : 50, 0),
        child: child,
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required List<Widget> content,
    double padding = 24,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: kCardDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kPrimaryColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: kPrimaryColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1, color: Colors.white.withOpacity(0.1)),
          ),
          ...content,
        ],
      ),
    );
  }

  void _showAddProjectDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AddProjectDialog(
        allProjects: _projects,
        onSelect: (selectedProject) {
          setState(() {
            if (!_selectedProjects.contains(selectedProject)) {
              _selectedProjects = List.from(_selectedProjects)
                ..add(selectedProject);
              _syncProductItemsToSelectedProjects();
            }
          });
        },
        onSaveNew: (name) async {
          return await _createNewProject(name);
        },
      ),
    );
  }
}
