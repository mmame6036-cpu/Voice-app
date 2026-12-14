import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/agora_service.dart';

class SupportRoomScreen extends StatefulWidget {
  static const String supportRoomId = "100089";
  static const String supportRoomTitle = "Support Room";

  final String? roomId;
  final String? roomTitle;
  final String? userName;
  final String? userUid;
  final int? userNumericId;

  const SupportRoomScreen({
    super.key,
    this.roomId,
    this.roomTitle,
    this.userName,
    this.userUid,
    this.userNumericId,
  });

  static Future<void> open(
    BuildContext context, {
    String? userName,
    String? userUid,
    int? userNumericId,
  }) {
    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SupportRoomScreen(
          roomId: supportRoomId,
          roomTitle: supportRoomTitle,
          userName: userName,
          userUid: userUid,
          userNumericId: userNumericId,
        ),
      ),
    );
  }

  @override
  State<SupportRoomScreen> createState() => _SupportRoomScreenState();
}

class _SupportRoomScreenState extends State<SupportRoomScreen> {
  static const Color kBgTop = Color(0xFF062318);
  static const Color kBgBottom = Color(0xFF03110C);
  static const Color kEmeraldBright = Color(0xFF16A34A);
  static const Color kEmeraldLight = Color(0xFF4ADE80);
  static const Color kGoldAccent = Color(0xFFFFD700);
  static const Color kCardBg = Color(0xFF0B2E20);

  final AgoraService _agoraService = AgoraService();
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  String get _roomId {
    final raw = widget.roomId?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return SupportRoomScreen.supportRoomId;
  }

  String get _roomTitle {
    final raw = widget.roomTitle?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return SupportRoomScreen.supportRoomTitle;
  }

  String get _myUid {
    if (_currentUser != null) return _currentUser!.uid;
    final raw = widget.userUid?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return "guest_$_myNumericId";
  }

  int get _myNumericId {
    if (widget.userNumericId != null && widget.userNumericId! > 0) {
      return widget.userNumericId!;
    }
    if (_currentUser != null) {
      return (_currentUser!.uid.hashCode.abs() % 899999) + 100000;
    }
    return 100089;
  }

  String _myDisplayName = "User";
  bool _isStaffAdmin = false;
  bool _isMicMuted = true;
  bool _isVoiceConnected = false;
  int? _mySeatIndex;
  bool _hasRequestedMic = false;

  final List<String?> _seatNames = List.filled(7, null);
  final List<String?> _seatUids = List.filled(7, null);
  final List<bool> _seatMuted = List.filled(7, false);
  final Set<String> _approvedMicUids = {};
  final Set<String> _micRequests = {};
  final List<Map<String, dynamic>> _messages = [];

  StreamSubscription<DocumentSnapshot>? _roomSub;
  StreamSubscription<QuerySnapshot>? _chatSub;

  @override
  void initState() {
    super.initState();
    _myDisplayName = (widget.userName?.trim().isNotEmpty == true)
        ? widget.userName!.trim()
        : (_currentUser?.displayName?.trim().isNotEmpty == true
            ? _currentUser!.displayName!.trim()
            : "User");
    _bootSupportRoom();
  }

  Future<void> _bootSupportRoom() async {
    await _loadUserRole();
    await _initAgoraVoice();
    _listenToRoom();
    _listenToChat();
  }

  Future<void> _loadUserRole() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(_myUid)
          .get();
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final String name = (d['name'] ?? d['nickname'] ?? '').toString().trim();
      final bool adminFlag = d['isAdmin'] == true ||
          d['isSupportAdmin'] == true ||
          (d['role'] ?? '').toString().toLowerCase() == 'admin' ||
          (d['role'] ?? '').toString().toLowerCase() == 'support';
      setState(() {
        if (name.isNotEmpty) _myDisplayName = name;
        _isStaffAdmin = adminFlag;
      });
    } catch (_) {}
  }

  Future<void> _initAgoraVoice() async {
    try {
      await Permission.microphone.request();
      await _agoraService.initEngine(
        onUserJoined: (_) {},
        onUserOffline: (_) {},
        onVolumeChanged: (_) {},
      );
      if (_agoraService.engine != null) {
        await _agoraService.joinRoom(
          channelId: _roomId,
          uid: _myNumericId,
          isSpeaker: false,
          roomTitle: _roomTitle,
          seatCount: 7,
        );
        await _agoraService.setMicrophoneMute(true);
        if (mounted) {
          setState(() {
            _isVoiceConnected = true;
            _isMicMuted = true;
          });
        }
      }
    } catch (_) {}
  }

  void _listenToRoom() {
    _roomSub = FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final data = snap.data()!;

      final List<String?> nextNames = List.filled(7, null);
      final List<String?> nextUids = List.filled(7, null);
      final List<bool> nextMuted = List.filled(7, false);
      int? foundSeat;

      if (data['activeSeats'] is Map) {
        final map = data['activeSeats'] as Map;
        for (int i = 0; i < 7; i++) {
          final entry = map['$i'];
          if (entry is Map) {
            final String uid = (entry['uid'] ?? '').toString();
            final String name = (entry['name'] ?? 'User').toString();
            final bool muted = entry['isMuted'] == true;
            if (uid.isNotEmpty) {
              nextNames[i] = name;
              nextUids[i] = uid;
              nextMuted[i] = muted;
              if (uid == _myUid) {
                foundSeat = i;
                _isMicMuted = muted;
              }
            }
          }
        }
      }

      final Set<String> approved = {};
      if (data['approvedMicUids'] is List) {
        for (final u in (data['approvedMicUids'] as List)) {
          approved.add(u.toString());
        }
      }

      final Set<String> reqs = {};
      if (data['micRequests'] is Map) {
        (data['micRequests'] as Map).forEach((k, v) {
          if (v is Map) {
            reqs.add(k.toString());
          }
        });
      }

      final bool wasOnSeat = _mySeatIndex != null;
      final bool isNowOnSeat = foundSeat != null;

      setState(() {
        for (int i = 0; i < 7; i++) {
          _seatNames[i] = nextNames[i];
          _seatUids[i] = nextUids[i];
          _seatMuted[i] = nextMuted[i];
        }
        _mySeatIndex = foundSeat;
        _approvedMicUids
          ..clear()
          ..addAll(approved);
        _micRequests
          ..clear()
          ..addAll(reqs);
        _hasRequestedMic = _micRequests.contains(_myUid);
      });

      if (!wasOnSeat && isNowOnSeat) {
        _agoraService.switchRole(isSpeaker: true);
        _agoraService.setMicrophoneMute(_isMicMuted);
      } else if (wasOnSeat && !isNowOnSeat) {
        setState(() => _isMicMuted = true);
        _agoraService.switchRole(isSpeaker: false);
        _agoraService.setMicrophoneMute(true);
      }
    });
  }

  void _listenToChat() {
    _chatSub = FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .collection('messages')
        .orderBy('ts', descending: false)
        .limitToLast(60)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final List<Map<String, dynamic>> list = [];
      for (final doc in snap.docs) {
        final d = doc.data();
        list.add({
          'sender': (d['sender'] ?? 'User').toString(),
          'message': (d['message'] ?? '').toString(),
          'isSystem': d['isSystem'] == true,
          'isAdmin': d['isAdmin'] == true,
        });
      }
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        }
      });
    });
  }

  bool get _canSpeakOnSeat {
    if (_mySeatIndex == null) return false;
    if (_isStaffAdmin) return true;
    return _approvedMicUids.contains(_myUid);
  }

  Future<void> _onSeatTap(int seatIndex) async {
    final String? occupantUid = _seatUids[seatIndex];

    if (occupantUid != null && occupantUid != _myUid) {
      if (_isStaffAdmin) {
        _showAdminSeatActionDialog(
          seatIndex,
          occupantUid,
          _seatNames[seatIndex] ?? 'User',
        );
      }
      return;
    }

    if (_mySeatIndex == seatIndex) {
      await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
        'activeSeats': {'$seatIndex': FieldValue.delete()},
      }, SetOptions(merge: true));
      setState(() {
        _mySeatIndex = null;
        _isMicMuted = true;
      });
      await _agoraService.switchRole(isSpeaker: false);
      await _agoraService.setMicrophoneMute(true);
      return;
    }

    if (!_isStaffAdmin && !_approvedMicUids.contains(_myUid)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "To present by voice on a seat, tap 'Mic' to request and wait for Admin approval.",
          ),
        ),
      );
      return;
    }

    await Permission.microphone.request();
    await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
      'activeSeats': {
        '$seatIndex': {
          'uid': _myUid,
          'name': _myDisplayName,
          'numericId': _myNumericId,
          'isMuted': false,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
        }
      }
    }, SetOptions(merge: true));

    setState(() {
      _mySeatIndex = seatIndex;
      _isMicMuted = false;
    });
    await _agoraService.switchRole(isSpeaker: true);
    await _agoraService.setMicrophoneMute(false);
  }

  void _showAdminSeatActionDialog(
    int seatIndex,
    String targetUid,
    String targetName,
  ) {
    final bool isApproved = _approvedMicUids.contains(targetUid);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCardBg,
        title: Text(
          "Seat ${seatIndex + 1} • $targetName",
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          "Manage voice presentation permission for this user.",
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
                'approvedMicUids': isApproved
                    ? FieldValue.arrayRemove([targetUid])
                    : FieldValue.arrayUnion([targetUid]),
              }, SetOptions(merge: true));
            },
            child: Text(
              isApproved ? "Revoke Mic Approval" : "Approve Mic",
              style: const TextStyle(
                color: kEmeraldLight,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
                'activeSeats': {'$seatIndex': FieldValue.delete()},
              }, SetOptions(merge: true));
            },
            child: const Text(
              "Remove Seat",
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _requestVoiceMic() async {
    final bool nextReq = !_hasRequestedMic;
    await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
      'micRequests': {
        _myUid: nextReq
            ? {
                'uid': _myUid,
                'name': _myDisplayName,
                'ts': DateTime.now().millisecondsSinceEpoch,
              }
            : FieldValue.delete(),
      }
    }, SetOptions(merge: true));

    if (nextReq) {
      await FirebaseFirestore.instance
          .collection('rooms')
          .doc(_roomId)
          .collection('messages')
          .add({
        'sender': 'System',
        'message': "$_myDisplayName requested voice presentation permission.",
        'isSystem': true,
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  Future<void> _adminApproveRequester(String reqUid, String reqName) async {
    int openSeat = -1;
    for (int i = 1; i < 7; i++) {
      if (_seatUids[i] == null || _seatUids[i]!.isEmpty) {
        openSeat = i;
        break;
      }
    }
    if (openSeat == -1 && _seatUids[0] == null) {
      openSeat = 0;
    }

    final Map<String, dynamic> updates = {
      'approvedMicUids': FieldValue.arrayUnion([reqUid]),
      'micRequests': {reqUid: FieldValue.delete()},
    };
    if (openSeat != -1) {
      updates['activeSeats'] = {
        '$openSeat': {
          'uid': reqUid,
          'name': reqName,
          'isMuted': false,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
        }
      };
    }

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .set(updates, SetOptions(merge: true));

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .collection('messages')
        .add({
      'sender': 'System',
      'message': "Admin approved $reqName for voice presentation.",
      'isSystem': true,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _toggleMicMute() async {
    if (!_canSpeakOnSeat) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Mic requires Admin approval on a seat."),
        ),
      );
      return;
    }
    final bool nextMute = !_isMicMuted;
    setState(() => _isMicMuted = nextMute);
    await _agoraService.setMicrophoneMute(nextMute);
    if (_mySeatIndex != null) {
      await FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
        'activeSeats': {
          '${_mySeatIndex!}': {
            'isMuted': nextMute,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
          }
        }
      }, SetOptions(merge: true));
    }
  }

  Future<void> _sendTextMessage() async {
    final String text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();

    await FirebaseFirestore.instance
        .collection('rooms')
        .doc(_roomId)
        .collection('messages')
        .add({
      'sender': _myDisplayName,
      'senderUid': _myUid,
      'message': text,
      'isSystem': false,
      'isAdmin': _isStaffAdmin,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  void dispose() {
    _roomSub?.cancel();
    _chatSub?.cancel();
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    if (_mySeatIndex != null) {
      FirebaseFirestore.instance.collection('rooms').doc(_roomId).set({
        'activeSeats': {'${_mySeatIndex!}': FieldValue.delete()},
      }, SetOptions(merge: true)).catchError((_) {});
    }
    _agoraService.leaveRoom();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [kBgTop, kBgBottom],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _roomTitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                "ID: $_roomId • ${_isVoiceConnected ? 'Voice Ready' : 'Connecting...'}",
                style: const TextStyle(
                  color: kEmeraldLight,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                decoration: BoxDecoration(
                  color: kCardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kEmeraldLight.withOpacity(0.4)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: List.generate(4, (idx) => _buildSeatItem(idx)),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: List.generate(3, (i) => _buildSeatItem(i + 4)),
                    ),
                  ],
                ),
              ),
              if (_isStaffAdmin && _micRequests.isNotEmpty)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14532D),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kGoldAccent),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.record_voice_over,
                        color: kGoldAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "${_micRequests.length} user(s) requesting voice mic",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kEmeraldBright,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          final firstUid = _micRequests.first;
                          _adminApproveRequester(firstUid, "User");
                        },
                        child: const Text(
                          "Approve Mic",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  itemCount: _messages.length,
                  itemBuilder: (context, idx) {
                    final m = _messages[idx];
                    final bool isSys = m['isSystem'] == true;
                    final bool isAdm = m['isAdmin'] == true;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isSys
                            ? Colors.white.withOpacity(0.06)
                            : (isAdm
                                ? kEmeraldBright.withOpacity(0.22)
                                : Colors.white.withOpacity(0.10)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isAdm ? kEmeraldLight : Colors.white12,
                          width: isAdm ? 1.1 : 0.7,
                        ),
                      ),
                      child: RichText(
                        text: TextSpan(
                          children: [
                            TextSpan(
                              text: isAdm
                                  ? "[Admin] ${m['sender']}: "
                                  : "${m['sender']}: ",
                              style: TextStyle(
                                color: isSys
                                    ? kGoldAccent
                                    : (isAdm ? kEmeraldLight : Colors.white70),
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
                            ),
                            TextSpan(
                              text: m['message'],
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.45),
                  border: Border(
                    top: BorderSide(color: kEmeraldLight.withOpacity(0.35)),
                  ),
                ),
                child: Row(
                  children: [
                    if (!_isStaffAdmin)
                      GestureDetector(
                        onTap: _canSpeakOnSeat ? _toggleMicMute : _requestVoiceMic,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: _canSpeakOnSeat
                                ? (_isMicMuted
                                    ? Colors.redAccent
                                    : kEmeraldBright)
                                : (_hasRequestedMic
                                    ? const Color(0xFF15803D)
                                    : Colors.white.withOpacity(0.14)),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: kEmeraldLight),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _canSpeakOnSeat
                                    ? (_isMicMuted ? Icons.mic_off : Icons.mic)
                                    : Icons.pan_tool_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _canSpeakOnSeat
                                    ? (_isMicMuted ? "Unmute" : "Mic On")
                                    : (_hasRequestedMic ? "Requested" : "Mic"),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      GestureDetector(
                        onTap: _toggleMicMute,
                        child: Container(
                          width: 38,
                          height: 38,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isMicMuted ? Colors.redAccent : kEmeraldBright,
                          ),
                          child: Icon(
                            _isMicMuted ? Icons.mic_off : Icons.mic,
                            color: Colors.white,
                            size: 19,
                          ),
                        ),
                      ),
                    Expanded(
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: TextField(
                          controller: _msgCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                          decoration: const InputDecoration(
                            hintText: "Write your message...",
                            hintStyle: TextStyle(
                              color: Colors.white54,
                              fontSize: 12.5,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: 9),
                          ),
                          onSubmitted: (_) => _sendTextMessage(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _sendTextMessage,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: kEmeraldBright,
                        ),
                        child: const Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeatItem(int index) {
    final String? name = _seatNames[index];
    final bool occupied = name != null && name.isNotEmpty;
    final bool muted = _seatMuted[index];

    return GestureDetector(
      onTap: () => _onSeatTap(index),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: occupied ? kEmeraldBright.withOpacity(0.28) : Colors.black38,
              border: Border.all(
                color: occupied ? kEmeraldLight : Colors.white24,
                width: occupied ? 1.8 : 1.0,
              ),
            ),
            child: Center(
              child: Icon(
                occupied
                    ? (muted ? Icons.mic_off_rounded : Icons.mic_rounded)
                    : Icons.chair_alt_rounded,
                color: occupied ? kEmeraldLight : Colors.white54,
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            width: 62,
            child: Text(
              occupied ? name : "${index + 1}",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GreenSupportRoomButton extends StatelessWidget {
  final String? userName;
  final String? userUid;
  final int? userNumericId;

  const GreenSupportRoomButton({
    super.key,
    this.userName,
    this.userUid,
    this.userNumericId,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => SupportRoomScreen.open(
        context,
        userName: userName,
        userUid: userUid,
        userNumericId: userNumericId,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF16A34A), Color(0xFF15803D)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF86EFAC), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF16A34A).withOpacity(0.45),
              blurRadius: 6,
            ),
          ],
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.support_agent_rounded, color: Colors.white, size: 17),
            SizedBox(width: 4),
            Text(
              "Support",
              style: TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
