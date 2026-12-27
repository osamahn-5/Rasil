# القناة المباشرة (٧.٣ السبورة و٧.٤ المشاهدة): العقد بين القطع

محادثة بين شخصين، جهة اتصال مقبولة بس. الدعوة بتمرق بجلسة سيغنال (متل إشارات المكالمة)، والباقي مباشر بـ WebRTC DataChannel بلا صوت ولا كاميرا.

```dart
// lib/services/live_link.dart
enum LiveKind { board, watch }
enum LiveState { inviting, ringing, connecting, open, reconnecting, closed }
class LiveInvite { final String peer, sid; final LiveKind kind; final Map<String, dynamic> info; }   // info صغيرة (٥١٢ بايت)
class LiveLink {
  static Stream<LiveInvite> get invites;
  static ValueListenable<LiveLink?> get current;            // جلسة وحدة بس بنفس الوقت
  static Future<LiveLink> invite(String peer, LiveKind kind, {Map<String, dynamic> info = const {}});
  static Future<LiveLink> accept(LiveInvite i);
  static Future<void> decline(LiveInvite i);
  String get peer; LiveKind get kind; bool get isCaller;
  ValueListenable<LiveState> get state;
  String? get closeReason;                                  // declined, busy, no_answer, failed, left
  Stream<Map<String, dynamic>> get messages;                // JSON مفحوص الحجم (٣٢ كيلوبايت بالكتير)
  bool send(Map<String, dynamic> m);                        // false إذا مسكّرة أو المخزن مليان
  Future<void> close();
}
```
كل شي بيوصل من الطرف التاني غير موثوق: حدود للحجم والعدد والمعدّل، وولا استثناء بيطلع.
السيرفر: بلا أي تغيير، ونفس إشارات المكالمات وحدودها.
