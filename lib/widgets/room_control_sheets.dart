import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class RoomSettingsData {
  String roomName;
  String roomDescription;
  int seatCount;
  String? password;
  bool isRoomAudioMuted;
  bool isAllMicClosed;
  bool isPkActive;
  String? activeMusicTrack;
  List<String> admins;
  List<String> blacklistedUsers;

  RoomSettingsData({
    required this.roomName,
    required this.roomDescription,
    this.seatCount = 25,
    this.password,
    this.isRoomAudioMuted = false,
    this.isAllMicClosed = false,
    this.isPkActive = false,
    this.activeMusicTrack,
    List<String>? admins,
    List<String>? blacklistedUsers,
  })  : admins = admins ?? [],
        blacklistedUsers = blacklistedUsers ?? [];
}

class BasicToolsSheet extends StatelessWidget {
  final RoomSettingsData settings;
  final VoidCallback onToggleRoomVoice;
  final VoidCallback onToggleAllMic;
  final VoidCallback onOpenPasswordDialog;
  final VoidCallback onOpenAdminSheet;
  final VoidCallback onOpenRoomSettings;
  final VoidCallback onOpenRedPacket;
  final VoidCallback? onOpenDragonTiger;
  final VoidCallback? onOpenFishShooter;
  final VoidCallback? onOpenMusicSheet;
  final VoidCallback? onOpenBackpack;
  final VoidCallback? onTogglePk;
  final VoidCallback? onShareRoom;

  const BasicToolsSheet({
    super.key,
    required this.settings,
    required this.onToggleRoomVoice,
    required this.onToggleAllMic,
    required this.onOpenPasswordDialog,
    required this.onOpenAdminSheet,
    required this.onOpenRoomSettings,
    required this.onOpenRedPacket,
    this.onOpenDragonTiger,
    this.onOpenFishShooter,
    this.onOpenMusicSheet,
    this.onOpenBackpack,
    this.onTogglePk,
    this.onShareRoom,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: const BoxDecoration(
        color: Color(0xFF141226),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Room Games & Tools",
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 18),
            // Row 1: Dragon Tiger, Voice Off/On, Share, Music
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _toolItem(
                  icon: Icons.casino_rounded,
                  label: "Dragon Tiger",
                  color: const Color(0xFFFFD700),
                  onTap: () {
                    Navigator.pop(context);
                    if (onOpenDragonTiger != null) onOpenDragonTiger!();
                  },
                ),
                _toolItem(
                  icon: settings.isRoomAudioMuted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  label: settings.isRoomAudioMuted ? "Voice Off" : "Voice On",
                  color: settings.isRoomAudioMuted
                      ? Colors.redAccent
                      : Colors.cyanAccent,
                  onTap: () {
                    Navigator.pop(context);
                    onToggleRoomVoice();
                  },
                ),
                _toolItem(
                  icon: Icons.send_rounded,
                  label: "Share",
                  color: Colors.white,
                  onTap: () {
                    Navigator.pop(context);
                    if (onShareRoom != null) {
                      onShareRoom!();
                    } else {
                      Clipboard.setData(ClipboardData(
                          text: "Join my NILE Live room: ${settings.roomName}"));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text("Room link copied to share!")),
                      );
                    }
                  },
                ),
                _toolItem(
                  icon: Icons.music_note_rounded,
                  label: "Music",
                  color: settings.activeMusicTrack != null
                      ? Colors.greenAccent
                      : Colors.pinkAccent,
                  onTap: () {
                    Navigator.pop(context);
                    if (onOpenMusicSheet != null) onOpenMusicSheet!();
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            // Row 2: Room Settings, Room Admin, Set Password, Open all mic
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _toolItem(
                  icon: Icons.settings_rounded,
                  label: "Room Settings",
                  color: const Color(0xFFFFD700),
                  onTap: () {
                    Navigator.pop(context);
                    onOpenRoomSettings();
                  },
                ),
                _toolItem(
                  icon: Icons.group_add_rounded,
                  label: "Room Admin",
                  color: Colors.lightBlueAccent,
                  onTap: () {
                    Navigator.pop(context);
                    onOpenAdminSheet();
                  },
                ),
                _toolItem(
                  icon: settings.password != null
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded,
                  label: settings.password != null
                      ? "Change Pass"
                      : "Set Password",
                  color: settings.password != null
                      ? const Color(0xFFFFD700)
                      : Colors.amberAccent,
                  onTap: () {
                    Navigator.pop(context);
                    onOpenPasswordDialog();
                  },
                ),
                _toolItem(
                  icon: Icons.mic_rounded,
                  label: "Open all mic",
                  color: Colors.greenAccent,
                  onTap: () {
                    Navigator.pop(context);
                    if (settings.isAllMicClosed) {
                      onToggleAllMic();
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text("All mics are already open")),
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            // Row 3: Close all mic, Red Packet, Backpack, PK
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _toolItem(
                  icon: Icons.mic_off_rounded,
                  label: "Close all mic",
                  color: Colors.redAccent,
                  onTap: () {
                    Navigator.pop(context);
                    if (!settings.isAllMicClosed) {
                      onToggleAllMic();
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text("All mics are already closed")),
                      );
                    }
                  },
                ),
                _toolItem(
                  icon: Icons.mail_outline_rounded,
                  label: "Red Packet",
                  color: Colors.redAccent,
                  onTap: () {
                    Navigator.pop(context);
                    onOpenRedPacket();
                  },
                ),
                _toolItem(
                  icon: Icons.backpack_rounded,
                  label: "Backpack",
                  color: Colors.amber,
                  onTap: () {
                    Navigator.pop(context);
                    if (onOpenBackpack != null) onOpenBackpack!();
                  },
                ),
                _toolItem(
                  icon: Icons.sports_kabaddi_rounded,
                  label: settings.isPkActive ? "End PK" : "PK",
                  color: settings.isPkActive
                      ? Colors.orangeAccent
                      : Colors.cyanAccent,
                  onTap: () {
                    Navigator.pop(context);
                    if (onTogglePk != null) onTogglePk!();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _toolItem({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 23),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class RoomSettingsScreen extends StatefulWidget {
  final RoomSettingsData settings;
  final Function(RoomSettingsData) onUpdateSettings;
  final List<String?> currentSeats;
  final Function(int) onKickSeat;

  const RoomSettingsScreen({
    super.key,
    required this.settings,
    required this.onUpdateSettings,
    required this.currentSeats,
    required this.onKickSeat,
  });

  @override
  State<RoomSettingsScreen> createState() => _RoomSettingsScreenState();
}

class _RoomSettingsScreenState extends State<RoomSettingsScreen> {
  late TextEditingController _titleController;
  late TextEditingController _descController;
  late int _seatCount;
  late List<String?> _localSeats;

  final List<int> allowedLayouts = [8, 12, 16, 20, 25, 30];

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.settings.roomName);
    _descController =
        TextEditingController(text: widget.settings.roomDescription);
    _seatCount = widget.settings.seatCount;
    _localSeats = List<String?>.from(widget.currentSeats);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _save() {
    widget.settings.roomName = _titleController.text.trim().isEmpty
        ? widget.settings.roomName
        : _titleController.text.trim();
    widget.settings.roomDescription = _descController.text.trim();
    widget.settings.seatCount = _seatCount;
    widget.onUpdateSettings(widget.settings);
    Navigator.pop(context);
  }

  void _openSeatsPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141226),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              "Select Mic Seats",
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: allowedLayouts.map((count) {
                final isSelected = _seatCount == count;
                return ChoiceChip(
                  label: Text("$count Seats"),
                  selected: isSelected,
                  selectedColor: const Color(0xFFFFD700),
                  backgroundColor: const Color(0xFF221F3A),
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.black : Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  onSelected: (_) {
                    setState(() => _seatCount = count);
                    Navigator.pop(context);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  void _openKickOutDialog() {
    final List<int> occupiedIndices = [];
    for (int i = 0; i < _localSeats.length; i++) {
      if (_localSeats[i] != null && _localSeats[i]!.trim().isNotEmpty) {
        occupiedIndices.add(i);
      }
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141226),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentOccupied = <int>[];
          for (int i = 0; i < _localSeats.length; i++) {
            if (_localSeats[i] != null && _localSeats[i]!.trim().isNotEmpty) {
              currentOccupied.add(i);
            }
          }

          return Container(
            height: 360,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  "Room Blacklist & Kick Out",
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: currentOccupied.isEmpty
                      ? const Center(
                          child: Text(
                            "No users currently seated on mic",
                            style:
                                TextStyle(color: Colors.white54, fontSize: 14),
                          ),
                        )
                      : ListView.builder(
                          itemCount: currentOccupied.length,
                          itemBuilder: (context, pos) {
                            final seatIdx = currentOccupied[pos];
                            final user = _localSeats[seatIdx]!;
                            return ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFF2A224E),
                                child: Icon(Icons.person,
                                    color: Color(0xFFFFD700)),
                              ),
                              title: Text(user,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                  seatIdx == 0 ? "Host Seat" : "Seat $seatIdx",
                                  style:
                                      const TextStyle(color: Colors.white54)),
                              trailing: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.redAccent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: () {
                                  widget.onKickSeat(seatIdx);
                                  setState(() {
                                    _localSeats[seatIdx] = null;
                                  });
                                  setSheetState(() {});
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content:
                                            Text("$user kicked out of seat")),
                                  );
                                },
                                child: const Text("Kick",
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold)),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int activeOnMic = _localSeats
        .where((s) => s != null && s.trim().isNotEmpty)
        .length;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.black, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "Room Settings",
          style: TextStyle(
              color: Colors.black, fontSize: 17, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text("Save",
                style: TextStyle(
                    color: Color(0xFF6C5CE7), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: ListView(
        children: [
          const SizedBox(height: 12),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              children: [
                TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: "Room Name",
                    border: UnderlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _descController,
                  decoration: const InputDecoration(
                    labelText: "Room Description",
                    border: UnderlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            color: Colors.white,
            child: Column(
              children: [
                ListTile(
                  title: const Text("Mic Seats"),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text("$_seatCount",
                          style: const TextStyle(
                              color: Colors.black54, fontSize: 15)),
                      const Icon(Icons.chevron_right, color: Colors.black38),
                    ],
                  ),
                  onTap: _openSeatsPicker,
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text("Room Blacklist & Kick Out"),
                  subtitle: Text("$activeOnMic user(s) on seat",
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black45)),
                  trailing:
                      const Icon(Icons.chevron_right, color: Colors.black38),
                  onTap: _openKickOutDialog,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
