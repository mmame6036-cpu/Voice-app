import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:http/http.dart' as http;

class AgoraService extends ChangeNotifier {
  static final AgoraService _instance = AgoraService._internal();
  factory AgoraService() => _instance;
  AgoraService._internal();

  static const String appId = "d00a25d96dfc44cc866cd8f41c496b36";
  static const String tokenServerBaseUrl = "https://nile-token-server.onrender.com";

  RtcEngine? _engine;
  RtcEngine? get engine => _engine;

  bool _isInRoom = false;
  bool _isChannelJoined = false;
  bool _isJoining = false;
  bool _isMinimized = false;
  bool _isMicMuted = true;
  bool _desiredSpeaker = false;

  // Locks to prevent init/join/leave race conditions (-3 ERR_NOT_READY & Null check errors)
  Future<void>? _initFuture;
  Future<void>? _leaveFuture;

  String _currentRoomTitle = "";
  String _currentChannelId = "";
  int _currentUid = 0;
  int _currentSeatCount = 30;
  String _lastError = "";

  bool get isInRoom => _isInRoom;
  bool get isChannelJoined => _isChannelJoined;
  bool get isMinimized => _isMinimized;
  bool get isMicMuted => _isMicMuted;
  String get currentRoomTitle => _currentRoomTitle;
  String get currentChannelId => _currentChannelId;
  int get currentSeatCount => _currentSeatCount;
  String get lastError => _lastError;

  int? _dataStreamId;
  Function(int uid)? onUserJoinedCallback;
  Function(int uid)? onUserOfflineCallback;
  Function(List speakers)? onVolumeChangedCallback;
  Function(String errorMessage)? onErrorCallback;
  Function(int senderUid, Map<String, dynamic> payload)? onStreamMessageCallback;

  void _reportError(String msg) {
    _lastError = msg;
    debugPrint(msg);
    onErrorCallback?.call(msg);
  }

  Future<String> _fetchPublisherToken({
    required String channelId,
    required int uid,
  }) async {
    final uri = Uri.parse(
      "$tokenServerBaseUrl/rtcToken?channelName=$channelId&uid=$uid&role=publisher",
    );

    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await http.get(uri).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) {
            final raw = decoded['token'] ?? decoded['rtcToken'] ?? "";
            final t = raw.toString().trim();
            if (t.isNotEmpty) return t;
          }
        } else {
          _reportError("Token server HTTP ${response.statusCode}");
        }
      } catch (e) {
        _reportError("Token fetch error: $e");
      }
    }
    return "";
  }

  Future<void> _ensureEngineInitialized() async {
    // Wait if a previous leaveRoom() / release() is still finishing
    if (_leaveFuture != null) {
      try {
        await _leaveFuture;
      } catch (_) {}
    }

    if (_engine != null) return;

    if (_initFuture != null) {
      await _initFuture;
      return;
    }

    _initFuture = _doInitializeEngine();
    try {
      await _initFuture;
    } finally {
      _initFuture = null;
    }
  }

  Future<void> _doInitializeEngine() async {
    await Permission.microphone.request();

    final RtcEngine eng = createAgoraRtcEngine();
    await eng.initialize(const RtcEngineContext(
      appId: appId,
      channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
    ));

    eng.registerEventHandler(
      RtcEngineEventHandler(
        onJoinChannelSuccess: (RtcConnection connection, int elapsed) async {
          _isChannelJoined = true;
          final activeEng = _engine;
          if (activeEng == null) return;
          try {
            _dataStreamId = await activeEng.createDataStream(
              const DataStreamConfig(ordered: false, syncWithAudio: false),
            );
          } catch (_) {}
          try {
            await activeEng.setDefaultAudioRouteToSpeakerphone(true);
            await activeEng.setEnableSpeakerphone(true);
            await _applyRoleAndAudio(_desiredSpeaker);
          } catch (_) {}
          notifyListeners();
        },
        onStreamMessage: (
          RtcConnection connection,
          int remoteUid,
          int streamId,
          Uint8List data,
          int length,
          int sentTs,
        ) {
          try {
            final String decoded = utf8.decode(data);
            final parsed = jsonDecode(decoded);
            if (parsed is Map) {
              onStreamMessageCallback?.call(
                remoteUid,
                Map<String, dynamic>.from(parsed),
              );
            }
          } catch (_) {}
        },
        onLeaveChannel: (RtcConnection connection, RtcStats stats) {
          _isChannelJoined = false;
          _dataStreamId = null;
          notifyListeners();
        },
        onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
          onUserJoinedCallback?.call(remoteUid);
        },
        onUserOffline: (RtcConnection connection, int remoteUid, UserOfflineReasonType reason) {
          onUserOfflineCallback?.call(remoteUid);
        },
        onAudioVolumeIndication: (
          RtcConnection connection,
          List speakers,
          int totalVolume,
          int speakerNumber,
        ) {
          onVolumeChangedCallback?.call(speakers.cast<AudioVolumeInfo>());
        },
        onConnectionLost: (RtcConnection connection) async {
          _isChannelJoined = false;
          _isInRoom = false;
          _isMinimized = false;
          _reportError("Network lost: disconnected from voice channel.");
          notifyListeners();
          try {
            await _engine?.leaveChannel();
          } catch (_) {}
        },
        onConnectionStateChanged: (
          RtcConnection connection,
          ConnectionStateType state,
          ConnectionChangedReasonType reason,
        ) async {
          if (state == ConnectionStateType.connectionStateDisconnected ||
              state == ConnectionStateType.connectionStateFailed) {
            _isChannelJoined = false;
            _isInRoom = false;
            _isMinimized = false;
            notifyListeners();
          }
        },
        onError: (ErrorCodeType err, String msg) {
          _reportError("Agora error $err: $msg");
        },
      ),
    );

    await eng.setAudioProfile(
      profile: AudioProfileType.audioProfileDefault,
      scenario: AudioScenarioType.audioScenarioChatroom,
    );

    await eng.enableAudioVolumeIndication(
      interval: 250,
      smooth: 3,
      reportVad: true,
    );

    await eng.enableAudio();
    await eng.enableLocalAudio(true);
    await eng.setDefaultAudioRouteToSpeakerphone(true);
    await eng.adjustRecordingSignalVolume(150);
    await eng.adjustPlaybackSignalVolume(150);

    _engine = eng;
  }

  Future<void> initEngine({
    required Function(int uid) onUserJoined,
    required Function(int uid) onUserOffline,
    required Function(List speakers) onVolumeChanged,
    Function(String errorMessage)? onError,
  }) async {
    onUserJoinedCallback = onUserJoined;
    onUserOfflineCallback = onUserOffline;
    onVolumeChangedCallback = onVolumeChanged;
    if (onError != null) onErrorCallback = onError;

    await _ensureEngineInitialized();
  }

  Future<void> _applyRoleAndAudio(bool isSpeaker) async {
    final RtcEngine? eng = _engine;
    if (eng == null) return;

    final ClientRoleType targetRole = isSpeaker
        ? ClientRoleType.clientRoleBroadcaster
        : ClientRoleType.clientRoleAudience;

    await eng.setClientRole(role: targetRole);

    if (isSpeaker) {
      await eng.enableLocalAudio(true);
    }

    await eng.updateChannelMediaOptions(
      ChannelMediaOptions(
        publishMicrophoneTrack: isSpeaker,
        autoSubscribeAudio: true,
        clientRoleType: targetRole,
      ),
    );

    await eng.setDefaultAudioRouteToSpeakerphone(true);
    await eng.setEnableSpeakerphone(true);

    if (isSpeaker) {
      _isMicMuted = false;
      await eng.muteLocalAudioStream(false);
    } else {
      _isMicMuted = true;
      await eng.muteLocalAudioStream(true);
    }
  }

  Future<void> joinRoom({
    required String channelId,
    required int uid,
    String? token,
    required bool isSpeaker,
    String roomTitle = "VIP Voice Room",
    int seatCount = 30,
  }) async {
    await _ensureEngineInitialized();
    final RtcEngine? eng = _engine;
    if (eng == null) return;

    _desiredSpeaker = isSpeaker;
    _isMicMuted = !isSpeaker;

    if (_isInRoom && _isChannelJoined && _currentChannelId == channelId) {
      _isMinimized = false;
      await _applyRoleAndAudio(_desiredSpeaker);
      notifyListeners();
      return;
    }

    if (_isJoining && _currentChannelId == channelId) {
      _isMinimized = false;
      notifyListeners();
      return;
    }

    _isJoining = true;
    _currentChannelId = channelId;
    _currentUid = uid;
    _currentRoomTitle = roomTitle;
    _currentSeatCount = seatCount;
    _isInRoom = true;
    _isMinimized = false;
    notifyListeners();

    try {
      await Permission.microphone.request();

      if (_isChannelJoined) {
        try {
          await eng.leaveChannel();
        } catch (_) {}
        _isChannelJoined = false;
        await Future.delayed(const Duration(milliseconds: 250));
      }

      String activeToken = (token ?? "").trim();
      if (activeToken.isEmpty) {
        activeToken = await _fetchPublisherToken(
          channelId: channelId,
          uid: uid,
        );
      }

      if (activeToken.isEmpty) {
        _reportError("Token is empty. Check Render server.");
      }

      final RtcEngine? activeEng = _engine;
      if (activeEng == null) return;

      final bool finalSpeaker = _desiredSpeaker;
      final ClientRoleType targetRole = finalSpeaker
          ? ClientRoleType.clientRoleBroadcaster
          : ClientRoleType.clientRoleAudience;

      await activeEng.setClientRole(role: targetRole);
      if (finalSpeaker) {
        await activeEng.enableLocalAudio(true);
      }

      try {
        await activeEng.joinChannel(
          token: activeToken,
          channelId: channelId,
          uid: uid,
          options: ChannelMediaOptions(
            clientRoleType: targetRole,
            channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
            publishMicrophoneTrack: finalSpeaker,
            autoSubscribeAudio: true,
          ),
        );
      } catch (joinErr) {
        // Retry once if Agora returns -3 (ERR_NOT_READY) right after switching rooms
        if (joinErr.toString().contains('-3')) {
          await Future.delayed(const Duration(milliseconds: 600));
          final retryEng = _engine;
          if (retryEng == null) return;
          await retryEng.joinChannel(
            token: activeToken,
            channelId: channelId,
            uid: uid,
            options: ChannelMediaOptions(
              clientRoleType: targetRole,
              channelProfile: ChannelProfileType.channelProfileLiveBroadcasting,
              publishMicrophoneTrack: finalSpeaker,
              autoSubscribeAudio: true,
            ),
          );
        } else {
          rethrow;
        }
      }

      final postEng = _engine;
      if (postEng != null) {
        await postEng.setDefaultAudioRouteToSpeakerphone(true);
        await postEng.setEnableSpeakerphone(true);
        await postEng.muteLocalAudioStream(!finalSpeaker);
      }
    } catch (e) {
      _reportError("Join room failed: $e");
    } finally {
      _isJoining = false;
    }
  }

  void minimizeRoom() {
    if (_isInRoom) {
      _isMinimized = true;
      notifyListeners();
    }
  }

  void restoreRoom() {
    if (_isInRoom) {
      _isMinimized = false;
      notifyListeners();
    }
  }

  Future<void> switchRole({required bool isSpeaker}) async {
    _desiredSpeaker = isSpeaker;
    _isMicMuted = !isSpeaker;
    notifyListeners();

    if (isSpeaker) {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        _reportError("Microphone permission denied");
        return;
      }
    }

    if (_isJoining) return;

    if (!_isChannelJoined && _currentChannelId.isNotEmpty) {
      await joinRoom(
        channelId: _currentChannelId,
        uid: _currentUid,
        isSpeaker: isSpeaker,
        roomTitle: _currentRoomTitle,
        seatCount: _currentSeatCount,
      );
      return;
    }

    await _applyRoleAndAudio(isSpeaker);
    notifyListeners();
  }

  Future<void> setMicrophoneMute(bool isMuted) async {
    _isMicMuted = isMuted;
    notifyListeners();
    final RtcEngine? eng = _engine;
    if (eng == null) return;
    if (!isMuted) {
      await eng.enableLocalAudio(true);
    }
    await eng.muteLocalAudioStream(isMuted);
  }

  Future<void> sendInstantRoomEvent(Map<String, dynamic> payload) async {
    final RtcEngine? eng = _engine;
    if (eng == null || !_isChannelJoined) return;
    try {
      int? streamId = _dataStreamId;
      if (streamId == null) {
        streamId = await eng.createDataStream(
          const DataStreamConfig(ordered: false, syncWithAudio: false),
        );
        _dataStreamId = streamId;
      }
      final Uint8List bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      await eng.sendStreamMessage(
        streamId: streamId,
        data: bytes,
        length: bytes.length,
      );
    } catch (_) {}
  }

  Future<void> leaveRoom() async {
    if (_leaveFuture != null) {
      await _leaveFuture;
      return;
    }

    _leaveFuture = _doLeaveRoom();
    try {
      await _leaveFuture;
    } finally {
      _leaveFuture = null;
    }
  }

  Future<void> _doLeaveRoom() async {
    _isInRoom = false;
    _isChannelJoined = false;
    _isJoining = false;
    _isMinimized = false;
    _desiredSpeaker = false;
    _dataStreamId = null;
    _currentChannelId = "";
    _currentRoomTitle = "";
    notifyListeners();

    final RtcEngine? eng = _engine;
    _engine = null;
    if (eng == null) return;

    try {
      await eng.leaveChannel();
    } catch (_) {}
    try {
      await eng.release();
    } catch (_) {}
  }
}
