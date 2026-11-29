import 'package:flutter/material.dart';

/// بيانات تجريبية بس لعرض التصميم. بتنشال لما نربط السيرفر.
const String kImg = 'assets/images';
const String kAvAbu = '$kImg/av_abukhaled.png';
const String kAvFamily = '$kImg/av_family.png';
const String kAvFriends = '$kImg/av_friends.png';
const String kAvMother = '$kImg/av_mother.png';
const String kAvOmar = '$kImg/av_omar.png';
const String kAvSara = '$kImg/av_sara.png';
const String kAvOmarBig = '$kImg/av_omar_big.png';

class Person {
  const Person({
    required this.name,
    required this.status,
    this.avatar,
    this.online = false,
    this.phone = '+963 9XX XXX XXX',
    this.bigAvatar,
  });

  final String? bigAvatar;

  final String name;
  final String status;
  final String? avatar;
  final bool online;
  final String phone;
}

const Person kOmar = Person(
  name: 'عمر',
  status: 'متصل الآن',
  avatar: kAvOmar,
  bigAvatar: kAvOmarBig,
  online: true,
);

const List<Person> kContacts = [
  Person(name: 'أبو خالد', status: 'متصل الآن', avatar: kAvAbu, online: true),
  Person(name: 'أمي', status: 'آخر ظهور اليوم 8:10', avatar: kAvMother),
  kOmar,
  Person(name: 'سارة', status: 'آخر ظهور أمس', avatar: kAvSara),
];

class ChatPreview {
  const ChatPreview({
    required this.name,
    required this.message,
    required this.time,
    this.avatar,
    this.unread = 0,
    this.isGroup = false,
    this.delivered = false,
    this.emoji,
  });

  final String name;
  final String message;
  final String time;
  final String? avatar;
  final int unread;
  final bool isGroup;
  final bool delivered;
  final String? emoji;
}

const List<ChatPreview> kChats = [
  ChatPreview(
    name: 'أبو خالد',
    message: 'هل اتفقتم على موعد؟',
    time: '08:42',
    avatar: kAvAbu,
    unread: 2,
  ),
  ChatPreview(
    name: 'سارة',
    message: 'ممتاز.. نلتقي غداً إن شاء الله',
    time: '08:15',
    avatar: kAvSara,
  ),
  ChatPreview(
    name: 'العائلة',
    message: 'أمي: حياكم الله جميعاً',
    time: 'أمس',
    avatar: kAvFamily,
    unread: 5,
    isGroup: true,
    emoji: '❤️',
  ),
  ChatPreview(
    name: 'العمل',
    message: 'تم إرسال الملف المطلوب',
    time: 'أمس',
    isGroup: true,
    delivered: true,
  ),
  ChatPreview(
    name: 'أصدقاء الجامعة',
    message: 'خالد: ممتاز! 👍',
    time: 'السبت',
    avatar: kAvFriends,
    isGroup: true,
  ),
  ChatPreview(
    name: 'مريم',
    message: 'شكراً لك',
    time: 'السبت',
    avatar: kAvMother,
  ),
  ChatPreview(
    name: 'أحمد',
    message: 'مساء الخير',
    time: 'الجمعة',
    avatar: kAvOmar,
  ),
];

class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.mine,
    required this.time,
    this.voiceDuration,
  });

  final String text;
  final bool mine;
  final String time;
  final String? voiceDuration;
}

const List<ChatMessage> kOmarMessages = [
  ChatMessage(
    text: 'مساء الخير عمر، كيف الترتيبات لبكرة؟',
    mine: true,
    time: '20:42',
  ),
  ChatMessage(
    text: 'مساء النور! كل شيء جاهز إن شاء الله',
    mine: false,
    time: '20:43',
  ),
  ChatMessage(text: '', mine: false, time: '20:43', voiceDuration: '0:18'),
  ChatMessage(
    text: 'ممتاز جداً، بشوفك على الموعد',
    mine: true,
    time: '20:44',
  ),
];

enum CallKind { incoming, outgoing, missed }

class CallRecord {
  const CallRecord({
    required this.name,
    required this.kind,
    required this.when,
    this.avatar,
    this.duration = '',
  });

  final String name;
  final CallKind kind;
  final String when;
  final String? avatar;
  final String duration;
}

const List<CallRecord> kCalls = [
  CallRecord(
    name: 'عمر',
    kind: CallKind.outgoing,
    when: 'اليوم 8:42',
    avatar: kAvOmar,
    duration: '12:05',
  ),
  CallRecord(
    name: 'أمي',
    kind: CallKind.incoming,
    when: 'اليوم 7:15',
    avatar: kAvMother,
    duration: '4:30',
  ),
  CallRecord(
    name: 'أبو خالد',
    kind: CallKind.missed,
    when: 'أمس 21:10',
    avatar: kAvAbu,
  ),
  CallRecord(
    name: 'سارة',
    kind: CallKind.outgoing,
    when: 'أمس 18:00',
    avatar: kAvSara,
    duration: '1:12',
  ),
  CallRecord(
    name: 'أصدقاء الشام',
    kind: CallKind.incoming,
    when: 'السبت',
    avatar: kAvFriends,
    duration: '25:40',
  ),
];

class MessageRequest {
  const MessageRequest({
    required this.name,
    required this.phone,
    required this.text,
    required this.avatar,
  });

  final String name;
  final String phone;
  final String text;
  final String avatar;
}

const List<MessageRequest> kRequests = [
  MessageRequest(
    name: 'مستخدم جديد',
    phone: '+963 9XX XXX XXX',
    text: 'السلام عليكم، هل أنت صاحب المحل في الحي؟',
    avatar: kAvFamily,
  ),
  MessageRequest(
    name: 'ماهر',
    phone: '+90 5XX XXX XXXX',
    text: 'مرحباً، أخبرني أبو خالد عنك.',
    avatar: kAvFriends,
  ),
];

class Story {
  const Story(this.label, {this.person, this.icon});

  final String label;
  final Person? person;
  final IconData? icon;
}

const List<Story> kStories = [
  Story('العمل', icon: Icons.work_rounded),
  Story('العائلة', person: Person(name: 'العائلة', status: '', avatar: kAvFamily, online: true)),
  Story('خالد', person: Person(name: 'أبو خالد', status: 'متصل الآن', avatar: kAvAbu, online: true)),
  Story('سارة', person: Person(name: 'سارة', status: 'متصل الآن', avatar: kAvSara, online: true)),
  Story('أمي', person: Person(name: 'أمي', status: 'متصل الآن', avatar: kAvMother, online: true)),
  Story('إضافة'),
];
