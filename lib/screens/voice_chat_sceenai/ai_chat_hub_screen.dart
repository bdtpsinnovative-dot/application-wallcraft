import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../constants.dart';
import '../../services/api_service.dart';

class AiChatHubScreen extends StatefulWidget {
  const AiChatHubScreen({super.key});

  @override
  State<AiChatHubScreen> createState() => _AiChatHubScreenState();
}

class _AiChatHubScreenState extends State<AiChatHubScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bgColor = Color(0xFF0F0F11);
  static const Color _cardColor = Color(0xFF18181B);
  static const Color _borderColor = Color(0xFF27272A);
  static const Color _limeGreen = Color(0xFFD2E862);

  static const List<Map<String, dynamic>> _quickPrompts = [
    {
      'title': 'แนะนำลายไม้',
      'subtitle': 'รุ่นยอดนิยมตกแต่งผนัง',
      'prompt': 'แนะนำลายไม้ตกแต่งผนังยอดนิยม',
      'icon': Icons.texture_rounded,
      'color': Colors.amberAccent,
    },
    {
      'title': 'วิธีติดตั้ง',
      'subtitle': 'ขั้นตอนและเทคนิคหน้างาน',
      'prompt': 'วิธีติดตั้งแผ่นผนัง Wallcraft',
      'icon': Icons.handyman_outlined,
      'color': Colors.cyanAccent,
    },
    {
      'title': 'งานกึ่งภายนอก',
      'subtitle': 'รุ่นที่ทนแดดทนชื้นได้',
      'prompt': 'รุ่นไหนเหมาะกับงานกึ่งภายนอก',
      'icon': Icons.wb_sunny_outlined,
      'color': _limeGreen,
    },
    {
      'title': 'ดูแลรักษา',
      'subtitle': 'การทำความสะอาดแผ่นผนัง',
      'prompt': 'วิธีดูแลรักษาและทำความสะอาด',
      'icon': Icons.cleaning_services_outlined,
      'color': Colors.purpleAccent,
    },
  ];

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputController = TextEditingController();
  TextEditingController? _drawerSearchController;
  final ScrollController _scrollController = ScrollController();

  TextEditingController _getDrawerSearchController() {
    return _drawerSearchController ??= TextEditingController();
  }

  late final stt.SpeechToText _speech;
  late final FlutterTts _flutterTts;
  late final AnimationController _pulseController;

  String _userId = '';
  String? _activeSessionId;
  String _activeTitle = 'Wallcraft AI';
  String? _drawerQuery = '';
  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, String>> _messages = [];
  List<String> _activeProviders = [];

  bool _isLoadingSessions = true;
  bool _isLoadingMessages = false;
  bool _isSending = false;
  bool _speechReady = false;
  bool _isListening = false;
  bool _isSpeaking = false;
  String _liveTranscript = '';
  String? _speakingMessageId;

  Timer? _silenceTimer;

  @override
  void initState() {
    super.initState();
    _speech = stt.SpeechToText();
    _flutterTts = FlutterTts();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);

    unawaited(_initAll());
  }

  @override
  void dispose() {
    _silenceTimer?.cancel();
    _pulseController.dispose();
    _inputController.dispose();
    _drawerSearchController?.dispose();
    _scrollController.dispose();
    if (!kIsWeb) {
      unawaited(_speech.cancel());
      unawaited(_flutterTts.stop());
    }
    super.dispose();
  }

  Future<void> _initAll() async {
    await _loadUserId();
    await _initVoice();
    await _loadSessions();
  }

  Future<void> _loadUserId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = prefs.getString('user_id')?.trim();
      if (uid != null && uid.isNotEmpty) {
        _userId = uid;
      } else {
        final fallback = 'guest_${DateTime.now().millisecondsSinceEpoch}';
        await prefs.setString('user_id', fallback);
        _userId = fallback;
      }
    } catch (_) {
      _userId = 'anonymous';
    }
  }

  Future<void> _initVoice() async {
    if (kIsWeb) return;
    try {
      await _flutterTts.setLanguage('th-TH');
      await _flutterTts.setPitch(0.85);
      await _flutterTts.setSpeechRate(0.55);

      _flutterTts.setStartHandler(() {
        if (mounted) setState(() => _isSpeaking = true);
      });
      _flutterTts.setCompletionHandler(() {
        if (mounted) {
          setState(() {
            _isSpeaking = false;
            _speakingMessageId = null;
          });
        }
      });
      _flutterTts.setCancelHandler(() {
        if (mounted) {
          setState(() {
            _isSpeaking = false;
            _speakingMessageId = null;
          });
        }
      });
      _flutterTts.setErrorHandler((_) {
        if (mounted) {
          setState(() {
            _isSpeaking = false;
            _speakingMessageId = null;
          });
        }
      });
    } catch (e) {
      debugPrint('[AiChatHub] TTS init skipped: $e');
    }

    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if ((status == 'done' || status == 'notListening') &&
              _isListening &&
              !_isSending &&
              mounted) {
            // Finalization handled cleanly by silence timer or manual stop
          }
        },
        onError: (_) {
          if (mounted) {
            setState(() => _isListening = false);
          }
        },
      );
      if (mounted) {
        setState(() => _speechReady = available);
      }
    } catch (e) {
      debugPrint('[AiChatHub] Speech init skipped: $e');
    }
  }

  Uri _chatUri([Map<String, String>? queryParams]) {
    final base = AppConfig.chatUrl;
    final params = <String, String>{
      if (_userId.isNotEmpty) 'user_id': _userId,
      ...?queryParams,
    };
    return base.replace(queryParameters: params);
  }

  Future<void> _loadSessions({bool openLatestIfNone = false}) async {
    if (mounted) setState(() => _isLoadingSessions = true);
    try {
      final res = await ApiService.get(_chatUri());
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawSessions = (data['sessions'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final providers = (data['activeProviders'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();

        setState(() {
          _sessions = rawSessions;
          _activeProviders = providers;
        });

        if (openLatestIfNone &&
            _activeSessionId == null &&
            rawSessions.isNotEmpty) {
          await _selectSession(rawSessions.first);
        }
      }
    } catch (e) {
      debugPrint('[AiChatHub] Load sessions failed: $e');
    } finally {
      if (mounted) setState(() => _isLoadingSessions = false);
    }
  }

  Future<void> _selectSession(Map<String, dynamic> session) async {
    final sessionId = session['sessionId']?.toString() ?? '';
    if (sessionId.isEmpty) return;

    await _stopSpeaking();
    setState(() {
      _activeSessionId = sessionId;
      _activeTitle = session['title']?.toString() ?? 'Wallcraft AI';
      _messages = [];
      _isLoadingMessages = true;
    });

    try {
      final res = await ApiService.get(_chatUri({'session_id': sessionId}));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawMsgs = data['messages'] as List<dynamic>? ?? [];
        setState(() {
          _messages = rawMsgs.map<Map<String, String>>((m) {
            final row = m as Map;
            return {
              'id': row['id']?.toString() ?? '',
              'role': row['role']?.toString() ?? 'assistant',
              'content': row['content']?.toString() ?? '',
            };
          }).toList();
        });
        _scrollToBottom();
      }
    } catch (e) {
      _showSnack('โหลดข้อความไม่สำเร็จ', isError: true);
    } finally {
      if (mounted) setState(() => _isLoadingMessages = false);
    }
  }

  void _startNewChat() {
    _stopSpeaking();
    setState(() {
      _activeSessionId = null;
      _activeTitle = 'Wallcraft AI';
      _messages = [];
    });
  }

  Future<void> _deleteSession(Map<String, dynamic> session) async {
    final sessionId = session['sessionId']?.toString() ?? '';
    if (sessionId.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'ลบหัวข้อแชทนี้?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          session['title']?.toString() ?? 'บทสนทนา',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'ลบ',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final res = await ApiService.delete(_chatUri({'session_id': sessionId}));
      if (!mounted) return;
      if (res.statusCode == 200) {
        setState(() {
          _sessions.removeWhere((s) => s['sessionId'] == sessionId);
          if (_activeSessionId == sessionId) {
            _activeSessionId = null;
            _activeTitle = 'Wallcraft AI';
            _messages = [];
          }
        });
      } else {
        _showSnack('ลบหัวข้อแชทไม่สำเร็จ', isError: true);
      }
    } catch (_) {
      _showSnack('เชื่อมต่อเซิร์ฟเวอร์ไม่ได้', isError: true);
    }
  }

  Future<void> _sendMessage({
    String? overrideText,
    bool speakReply = false,
  }) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty || _isSending) return;

    await _stopSpeaking();
    final sessionIdToUse = _activeSessionId ?? 's_${DateTime.now().millisecondsSinceEpoch}';
    final isFirstInTopic = _messages.isEmpty;

    if (overrideText == null) {
      _inputController.clear();
    }

    setState(() {
      _activeSessionId = sessionIdToUse;
      if (isFirstInTopic) {
        _activeTitle = text.length > 32 ? '${text.substring(0, 31)}…' : text;
      }
      _messages.add({
        'id': 'u_${DateTime.now().microsecondsSinceEpoch}',
        'role': 'user',
        'content': text,
      });
      _isSending = true;
    });
    _scrollToBottom();

    try {
      final response = await ApiService.post(
        AppConfig.chatUrl,
        body: jsonEncode({
          'userId': _userId,
          'sessionId': sessionIdToUse,
          'message': text,
        }),
      );

      if (!mounted) return;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final reply = (data['reply'] ?? data['ai_reply'] ?? '').toString().trim();
        final provider = data['provider']?.toString() ?? '';
        final returnedSessionId =
            data['sessionId']?.toString() ?? sessionIdToUse;
        final msgId = 'a_${DateTime.now().microsecondsSinceEpoch}';

        setState(() {
          _activeSessionId = returnedSessionId;
          _messages.add({
            'id': msgId,
            'role': 'assistant',
            'content': reply.isEmpty ? 'ขออภัยครับ ไม่ได้รับคำตอบจาก AI' : reply,
            if (provider.isNotEmpty) 'provider': provider,
          });
        });
        _scrollToBottom();
        unawaited(_loadSessions());

        if (speakReply && reply.isNotEmpty) {
          unawaited(_speakText(reply, msgId));
        }
      } else {
        _showSnack('เซิร์ฟเวอร์ตอบกลับผิดพลาด (${response.statusCode})', isError: true);
      }
    } catch (e) {
      _showSnack('ไม่สามารถเชื่อมต่อ AI ได้ในขณะนี้', isError: true);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _toggleListening() async {
    if (kIsWeb) {
      _showSnack('โหมดเสียงรองรับบนแอป Android / iOS ครับ');
      return;
    }

    if (_isListening) {
      await _finishListeningAndSend();
      return;
    }

    await _stopSpeaking();
    _silenceTimer?.cancel();

    if (!_speechReady) {
      await _initVoice();
      if (!_speechReady) {
        _showSnack('กรุณาอนุญาตการใช้ไมโครโฟนในการตั้งค่าเครื่อง', isError: true);
        return;
      }
    }

    setState(() {
      _isListening = true;
      _liveTranscript = '';
    });

    await _speech.listen(
      onResult: (val) {
        if (!mounted) return;
        setState(() {
          _liveTranscript = val.recognizedWords;
        });
        _silenceTimer?.cancel();
        _silenceTimer = Timer(const Duration(milliseconds: 2200), () {
          if (_isListening && mounted) {
            unawaited(_finishListeningAndSend());
          }
        });
      },
      listenOptions: stt.SpeechListenOptions(
        localeId: 'th_TH',
        pauseFor: const Duration(seconds: 5),
        cancelOnError: false,
        partialResults: true,
        listenMode: stt.ListenMode.dictation,
      ),
    );
  }

  Future<void> _cancelListening() async {
    _silenceTimer?.cancel();
    if (!kIsWeb) {
      await _speech.stop();
    }
    if (mounted) {
      setState(() {
        _isListening = false;
        _liveTranscript = '';
      });
    }
  }

  Future<void> _finishListeningAndSend() async {
    _silenceTimer?.cancel();
    if (!kIsWeb) {
      await _speech.stop();
    }
    final spoken = _liveTranscript.trim();
    if (mounted) {
      setState(() {
        _isListening = false;
        _liveTranscript = '';
      });
    }
    if (spoken.isNotEmpty) {
      await _sendMessage(overrideText: spoken, speakReply: true);
    }
  }

  Future<void> _speakText(String text, String msgId) async {
    if (kIsWeb) return;
    try {
      await _flutterTts.stop();
      if (!mounted) return;
      setState(() {
        _speakingMessageId = msgId;
        _isSpeaking = true;
      });
      await _flutterTts.speak(text);
    } catch (e) {
      debugPrint('[AiChatHub] TTS speak error: $e');
      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _speakingMessageId = null;
        });
      }
    }
  }

  Future<void> _stopSpeaking() async {
    if (kIsWeb) return;
    try {
      await _flutterTts.stop();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _speakingMessageId = null;
      });
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF27272A),
      ),
    );
  }

  String _formatSessionDate(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (sameDay) return '$hh:$mm';
    return '${dt.day}/${dt.month}';
  }

  @override
  Widget build(BuildContext context) {
    final String statusSubtitle = _isListening
        ? 'กำลังฟังเสียง...'
        : _isSending
        ? 'กำลังคิดคำตอบ...'
        : _isSpeaking
        ? 'กำลังอ่านคำตอบ...'
        : 'ผู้เชี่ยวชาญผนัง Wallcraft';

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: _bgColor,
      drawer: _buildHistoryDrawer(),
      appBar: AppBar(
        backgroundColor: _bgColor,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'ย้อนกลับ',
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 18,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _scaffoldKey.currentState?.openDrawer(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _activeTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: Colors.white54,
                      size: 18,
                    ),
                  ],
                ),
                Text(
                  statusSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _isListening
                        ? Colors.redAccent
                        : _isSending
                        ? _limeGreen
                        : Colors.white38,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: _borderColor, height: 1),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: _isLoadingMessages
                  ? const Center(
                      child: CircularProgressIndicator(color: _limeGreen),
                    )
                  : _messages.isEmpty
                  ? _buildEmptyWelcomeState()
                  : _buildMessageList(),
            ),
            if (_isListening) _buildListeningBanner(),
            if (_isSpeaking && !_isListening) _buildSpeakingBanner(),
            _buildInputBar(),
          ],
        ),
      ),
    );
  }

  String _cleanPreviewText(String raw) {
    return raw
        .replaceAll(RegExp(r'[*_`#]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<void> _showSessionActionsSheet(Map<String, dynamic> session) async {
    final String title = session['title']?.toString() ?? 'บทสนทนา';
    final String preview =
        _cleanPreviewText(session['lastMessage']?.toString() ?? '');
    final String dateStr = _formatSessionDate(session['updatedAt']?.toString());

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (dateStr.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          dateStr,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                const Divider(color: _borderColor, height: 1),
                const SizedBox(height: 6),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                  title: const Text(
                    'เปิดหัวข้อนี้',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    Navigator.pop(context);
                    unawaited(_selectSession(session));
                  },
                ),
                if (preview.isNotEmpty)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: const Icon(
                      Icons.copy_rounded,
                      color: Colors.white70,
                      size: 20,
                    ),
                    title: const Text(
                      'คัดลอกข้อความล่าสุด',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      Clipboard.setData(ClipboardData(text: preview));
                      _showSnack('คัดลอกข้อความแล้ว');
                    },
                  ),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                    size: 20,
                  ),
                  title: const Text(
                    'ลบหัวข้อแชท',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    unawaited(_deleteSession(session));
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHistoryDrawer() {
    final String safeQuery = _drawerQuery ?? '';
    final String q = safeQuery.trim().toLowerCase();
    final List<Map<String, dynamic>> filteredSessions = q.isEmpty
        ? _sessions
        : _sessions.where((s) {
            final t = (s['title']?.toString() ?? '').toLowerCase();
            final m = (s['lastMessage']?.toString() ?? '').toLowerCase();
            return t.contains(q) || m.contains(q);
          }).toList();

    final double drawerWidth =
        (MediaQuery.sizeOf(context).width * 0.82).clamp(260.0, 320.0);

    return Drawer(
      width: drawerWidth,
      backgroundColor: const Color(0xFF111114),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top bar: Search pill + Edit (New Chat) + Refresh
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1B20),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _borderColor),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            color: Colors.white38,
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _getDrawerSearchController(),
                              onChanged: (val) =>
                                  setState(() => _drawerQuery = val),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                              decoration: const InputDecoration(
                                hintText: 'ค้นหาแชท...',
                                hintStyle: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 13,
                                ),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          if (safeQuery.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _getDrawerSearchController().clear();
                                setState(() => _drawerQuery = '');
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                color: Colors.white38,
                                size: 16,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'รีเฟรช',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: Colors.white54,
                      size: 19,
                    ),
                    onPressed: () => unawaited(_loadSessions()),
                  ),
                ],
              ),
            ),

            // Modern borderless New Chat action row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    Navigator.pop(context);
                    _startNewChat();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _limeGreen.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.edit_outlined,
                            color: _limeGreen,
                            size: 15,
                          ),
                        ),
                        const SizedBox(width: 11),
                        const Text(
                          'แชทใหม่',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 6),
              child: Row(
                children: [
                  const Text(
                    'แชทล่าสุด',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                  if (filteredSessions.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      '${filteredSessions.length}',
                      style: const TextStyle(
                        color: Colors.white24,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            Expanded(
              child: _isLoadingSessions
                  ? const Center(
                      child: CircularProgressIndicator(color: _limeGreen),
                    )
                  : filteredSessions.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          safeQuery.isNotEmpty
                              ? 'ไม่พบหัวข้อที่ค้นหา'
                              : 'ยังไม่มีประวัติการแชท\nเริ่มพิมพ์หรือพูดถาม AI ได้เลยครับ',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      itemCount: filteredSessions.length,
                      itemBuilder: (context, index) {
                        final session = filteredSessions[index];
                        final sid = session['sessionId']?.toString() ?? '';
                        final bool isActive = sid == _activeSessionId;
                        final String dateStr = _formatSessionDate(
                          session['updatedAt']?.toString(),
                        );
                        final String cleanPreview = _cleanPreviewText(
                          session['lastMessage']?.toString() ?? '',
                        );

                        return Container(
                          margin: const EdgeInsets.only(bottom: 2),
                          decoration: BoxDecoration(
                            color: isActive
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              Navigator.pop(context);
                              unawaited(_selectSession(session));
                            },
                            onLongPress: () =>
                                unawaited(_showSessionActionsSheet(session)),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
                              child: Row(
                                children: [
                                  if (isActive)
                                    Container(
                                      width: 3,
                                      height: 26,
                                      margin: const EdgeInsets.only(right: 10),
                                      decoration: BoxDecoration(
                                        color: _limeGreen,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                session['title']?.toString() ??
                                                    'แชทใหม่',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: isActive
                                                      ? Colors.white
                                                      : Colors.white.withValues(
                                                          alpha: 0.9,
                                                        ),
                                                  fontSize: 13.5,
                                                  fontWeight: isActive
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            if (dateStr.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Text(
                                                dateStr,
                                                style: const TextStyle(
                                                  color: Colors.white24,
                                                  fontSize: 10.5,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (cleanPreview.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            cleanPreview,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white38,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'ตัวเลือกเพิ่มเติม',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    icon: const Icon(
                                      Icons.more_vert_rounded,
                                      color: Colors.white38,
                                      size: 19,
                                    ),
                                    onPressed: () => unawaited(
                                      _showSessionActionsSheet(session),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Minimal modern footer showing live multi-AI channels
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: _borderColor)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: _limeGreen,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _activeProviders.isNotEmpty
                          ? 'Wallcraft AI · ${_activeProviders.join(' · ')}'
                          : 'Wallcraft AI',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyWelcomeState() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 38).clamp(0.0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(height: 12),
                // Centered clean AI hero
                Column(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            _limeGreen.withValues(alpha: 0.22),
                            Colors.cyanAccent.withValues(alpha: 0.14),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: _limeGreen,
                        size: 26,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'สวัสดีครับ มีอะไรให้ช่วยไหม?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'ถามเรื่องสเปคสินค้า การติดตั้ง หรือกดไมค์คุยได้เลย',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                      ),
                    ),
                    if (_sessions.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      InkWell(
                        onTap: () => _scaffoldKey.currentState?.openDrawer(),
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _cardColor,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: _borderColor),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.history_rounded,
                                color: Colors.white70,
                                size: 15,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'ประวัติแชท (${_sessions.length})',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.white38,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                // Bottom-anchored 2x2 quick-start cards above input bar
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: _buildQuickPromptCard(_quickPrompts[0])),
                          const SizedBox(width: 10),
                          Expanded(child: _buildQuickPromptCard(_quickPrompts[1])),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _buildQuickPromptCard(_quickPrompts[2])),
                          const SizedBox(width: 10),
                          Expanded(child: _buildQuickPromptCard(_quickPrompts[3])),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickPromptCard(Map<String, dynamic> item) {
    final Color iconColor = item['color'] as Color;
    final IconData icon = item['icon'] as IconData;
    final String title = item['title'] as String;
    final String subtitle = item['subtitle'] as String;
    final String prompt = item['prompt'] as String;

    return InkWell(
      onTap: () => unawaited(_sendMessage(overrideText: prompt)),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: iconColor, size: 18),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageList() {
    final int count = _messages.length + (_isSending ? 1 : 0);
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      itemCount: count,
      itemBuilder: (context, index) {
        if (_isSending && index == _messages.length) {
          return _buildThinkingBubble();
        }
        final msg = _messages[index];
        final bool isUser = msg['role'] == 'user';
        final String content = msg['content'] ?? '';
        final String msgId = msg['id'] ?? '$index';
        final String provider = msg['provider'] ?? '';
        final bool isThisSpeaking = _isSpeaking && _speakingMessageId == msgId;

        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            decoration: BoxDecoration(
              color: isUser ? const Color(0xFF282834) : _cardColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isUser ? 16 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 16),
              ),
              border: Border.all(
                color: isUser
                    ? _limeGreen.withValues(alpha: 0.35)
                    : _borderColor,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  content,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    height: 1.45,
                  ),
                ),
                if (!isUser) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!kIsWeb)
                        InkWell(
                          onTap: () {
                            if (isThisSpeaking) {
                              unawaited(_stopSpeaking());
                            } else {
                              unawaited(_speakText(content, msgId));
                            }
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isThisSpeaking
                                      ? Icons.stop_circle_outlined
                                      : Icons.volume_up_outlined,
                                  color: isThisSpeaking
                                      ? Colors.orangeAccent
                                      : Colors.white54,
                                  size: 15,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isThisSpeaking ? 'หยุดอ่าน' : 'ฟังเสียง',
                                  style: TextStyle(
                                    color: isThisSpeaking
                                        ? Colors.orangeAccent
                                        : Colors.white54,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: content));
                          _showSnack('คัดลอกคำตอบแล้ว');
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.copy_rounded,
                                color: Colors.white38,
                                size: 13,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'คัดลอก',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (provider.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            provider,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white24,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildThinkingBubble() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: _cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _borderColor),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _limeGreen,
              ),
            ),
            SizedBox(width: 10),
            Text(
              'AI กำลังวิเคราะห์คำตอบ...',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListeningBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) => Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.redAccent.withValues(
                  alpha: 0.45 + (_pulseController.value * 0.55),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _liveTranscript.isEmpty
                  ? 'กำลังฟังเสียงของคุณ... พูดได้เลยครับ'
                  : _liveTranscript,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
          IconButton(
            tooltip: 'ยกเลิกการฟัง',
            icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
            onPressed: () => unawaited(_cancelListening()),
          ),
          IconButton(
            tooltip: 'ส่งเสียงทันที',
            icon: const Icon(Icons.send_rounded, color: _limeGreen, size: 19),
            onPressed: () => unawaited(_finishListeningAndSend()),
          ),
        ],
      ),
    );
  }

  Widget _buildSpeakingBanner() {
    return GestureDetector(
      onTap: () => unawaited(_stopSpeaking()),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.orangeAccent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.volume_up_rounded, color: Colors.orangeAccent, size: 16),
            SizedBox(width: 8),
            Text(
              'กำลังอ่านคำตอบ... แตะเพื่อหยุด',
              style: TextStyle(
                color: Colors.orangeAccent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: const BoxDecoration(
        color: _bgColor,
        border: Border(top: BorderSide(color: _borderColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: _borderColor),
              ),
              child: TextField(
                controller: _inputController,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => unawaited(_sendMessage()),
                style: const TextStyle(color: Colors.white, fontSize: 14.5),
                decoration: const InputDecoration(
                  hintText: 'ถาม Wallcraft AI ได้เลย...',
                  hintStyle: TextStyle(color: Colors.white38, fontSize: 14),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: _isListening ? 'หยุดฟังและส่ง' : 'กดพูดคุยด้วยเสียง',
            child: InkWell(
              onTap: _isSending ? null : () => unawaited(_toggleListening()),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isListening
                      ? Colors.redAccent
                      : Colors.purpleAccent.withValues(alpha: 0.18),
                  border: Border.all(
                    color: _isListening
                        ? Colors.redAccent
                        : Colors.purpleAccent.withValues(alpha: 0.55),
                  ),
                ),
                child: Icon(
                  _isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                  color: _isListening ? Colors.white : Colors.purpleAccent,
                  size: 21,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'ส่งข้อความ',
            child: InkWell(
              onTap: _isSending ? null : () => unawaited(_sendMessage()),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isSending ? Colors.white24 : _limeGreen,
                ),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  color: _isSending ? Colors.white54 : Colors.black,
                  size: 21,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
