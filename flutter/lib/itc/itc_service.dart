import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

const kItcApi = 'https://www.kiriakidis.biz/wp-json/itc/v1';

enum ItcKind { request, order }

/// starting: asking our site who this computer is; signUp: it does not know it;
/// waiting: signed up, not approved yet; ready: the customer can send.
enum ItcState { starting, signUp, waiting, ready }

class ItcMachine {
  final String ref;
  final String name;
  const ItcMachine(this.ref, this.name);
}

class ItcMessage {
  final int id;
  final bool ours;
  final String text;
  final bool photo;
  final List<String> options;
  ItcMessage.fromJson(Map json)
      : id = json['id'] as int,
        ours = json['from'] == 'support',
        text = '${json['text']}',
        photo = json['photo'] == true,
        options = [for (final o in json['options'] as List) '$o'];
}

class ItcTicket {
  final int id;
  final String number;
  final ItcKind kind;
  final String program;
  final String machine;
  final String text;
  final bool photo;
  final bool closed;
  final DateTime created;
  final List<ItcMessage> messages;
  ItcTicket.fromJson(Map json)
      : id = json['id'] as int,
        number = '${json['number']}',
        kind = json['kind'] == ItcKind.order.name
            ? ItcKind.order
            : ItcKind.request,
        program = '${json['program']}',
        machine = '${json['machine']}',
        text = '${json['text']}',
        photo = json['photo'] == true,
        closed = json['closed'] == true,
        created = DateTime.parse('${json['created']}').toLocal(),
        messages = [
          for (final m in json['messages'] as List) ItcMessage.fromJson(m as Map)
        ];

  /// We wrote last, so the customer has something to read or answer.
  bool get answered => !closed && messages.isNotEmpty && messages.last.ours;
}

class ItcPhoto {
  final String name;
  final Uint8List bytes;
  const ItcPhoto(this.name, this.bytes);
}

/// What went wrong, in words for the customer. Status 0: no answer at all.
class ItcError implements Exception {
  final String message;
  final int status;
  final String code;
  const ItcError(this.message, [this.status = 0, this.code = '']);
}

/// This computer's side of kiriakidis.biz: sign-up, requests, orders and answers.
class ItcService extends ChangeNotifier {
  final http.Client client;

  /// The secret of this computer. It is kept with the program's settings, where the
  /// background service finds it too.
  final String Function() readToken;
  final void Function(String) writeToken;

  /// The ITC-NET number of this computer, so a technician finds it on the request.
  final String Function() itcId;
  final String computer;

  ItcService({
    required this.client,
    required this.readToken,
    required this.writeToken,
    required this.itcId,
    required this.computer,
  });

  ItcState state = ItcState.starting;
  String? problem;
  String customer = '';
  String person = '';
  String phone = '';
  List<ItcMachine> machines = [];
  List<ItcTicket> tickets = [];

  String _token = '';
  Timer? _timer;
  int _ticks = 0;
  bool _busy = false;
  bool _disposed = false;

  int get open => tickets.where((t) => !t.closed).length;
  bool get answered => tickets.any((t) => t.answered);

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 15), (_) => tick());
    tick();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    client.close();
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Every 15 seconds: whatever the present state needs.
  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      _ticks++;
      if (state == ItcState.ready) {
        // the answers every minute, who we are every half hour
        if (_ticks % 120 == 0) await _open();
        if (_ticks % 4 == 0) await _refresh();
        return;
      }
      if (_token.isEmpty) _token = readToken();
      if (_token.isNotEmpty) {
        await _open();
      } else if (state == ItcState.starting && _ticks > 1) {
        // the settings come from the background service a moment after the start
        state = ItcState.signUp;
        _changed();
      } else if (state == ItcState.starting) {
        Timer(const Duration(seconds: 3), tick);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _open() async {
    try {
      _profile(await _call('/me') as Map);
      await _load();
      state = ItcState.ready;
      problem = null;
    } on ItcError catch (e) {
      if (e.status == 403 && e.code == 'itc_waiting') {
        state = ItcState.waiting;
        problem = null;
      } else if (e.status == 401 && e.code == 'itc_device') {
        _forget('Ο υπολογιστής δεν είναι ενεργός σε εμάς. Κάντε εγγραφή '
            'ή καλέστε μας.');
      } else {
        problem = e.message;
      }
    }
    _changed();
  }

  void _forget(String why) {
    _token = '';
    writeToken('');
    tickets = [];
    machines = [];
    state = ItcState.signUp;
    problem = why;
  }

  void _profile(Map me) {
    customer = '${me['customer'] ?? ''}';
    person = '${me['person'] ?? ''}';
    phone = '${me['phone'] ?? ''}';
    machines = [
      for (final m in (me['machines'] as List? ?? []).whereType<Map>())
        ItcMachine('${m['ref']}', '${m['name']}')
    ];
  }

  Future<void> _load() async => tickets = [
        for (final t in await _call('/tickets') as List)
          ItcTicket.fromJson(t as Map)
      ];

  Future<void> _refresh() async {
    try {
      await _load();
      problem = null;
    } on ItcError catch (e) {
      if (e.status == 401 && e.code == 'itc_device') return _open();
      problem = e.message;
    }
    _changed();
  }

  /// At once, when the customer opens the list.
  Future<void> refresh() async {
    if (state == ItcState.ready && !_busy) await _refresh();
  }

  Future<void> signUp(
      {required String afm,
      required String name,
      required String surname,
      String email = '',
      String phone = ''}) async {
    final answer = await _call('/register', fields: {
      'afm': afm,
      'name': name,
      'surname': surname,
      'email': email,
      'phone': phone,
      'pc': computer,
    }) as Map;
    _token = '${answer['token']}';
    writeToken(_token);
    state = ItcState.waiting;
    problem = null;
    _changed();
  }

  /// The same [uid] again is the same request: trying twice makes no second one.
  Future<void> send({
    required String uid,
    required ItcKind kind,
    required String text,
    required String phone,
    String program = '',
    String machine = '',
    String person = '',
    ItcPhoto? photo,
  }) async {
    final sent = await _call('/tickets',
        fields: {
          'uid': uid,
          'kind': kind.name,
          'program': program,
          'machine': machine,
          'text': text,
          'phone': phone,
          'person': person,
        },
        photo: photo);
    final ticket = ItcTicket.fromJson(sent as Map);
    tickets = [ticket, ...tickets.where((t) => t.id != ticket.id)];
    _changed();
  }

  Future<void> reply(int ticket,
      {required String uid, required String text, ItcPhoto? photo}) async {
    final sent = await _call('/tickets/$ticket/messages',
        fields: {'uid': uid, 'text': text}, photo: photo);
    final fresh = ItcTicket.fromJson(sent as Map);
    tickets = [for (final t in tickets) t.id == fresh.id ? fresh : t];
    _changed();
  }

  /// The photo of a request, or of one message in it.
  Future<Uint8List> photo(int ticket, [int? message]) async {
    final answer = await _ask(message == null
        ? '/tickets/$ticket/photo'
        : '/tickets/$ticket/messages/$message/photo');
    if (answer.statusCode != 200) {
      throw const ItcError('Η φωτογραφία δεν άνοιξε. Δοκιμάστε ξανά.');
    }
    return answer.bodyBytes;
  }

  static String newUid() => const Uuid().v4();

  Future<http.Response> _ask(String path,
      {Map<String, String>? fields, ItcPhoto? photo}) async {
    final url = Uri.parse('$kItcApi$path');
    final http.BaseRequest request;
    if (fields == null) {
      request = http.Request('GET', url);
    } else {
      request = http.MultipartRequest('POST', url)
        ..fields.addAll(fields)
        ..files.addAll([
          if (photo != null)
            http.MultipartFile.fromBytes('photo', photo.bytes,
                filename: 'photo')
        ]);
    }
    if (_token.isNotEmpty) request.headers['X-ITC-Device'] = _token;
    final id = itcId().replaceAll(RegExp(r'\s'), '');
    if (RegExp(r'^\d+$').hasMatch(id)) request.headers['X-ITC-Id'] = id;
    try {
      return await http.Response.fromStream(await client
              .send(request)
              .timeout(Duration(seconds: photo == null ? 30 : 120)))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw const ItcError('Δεν υπάρχει σύνδεση με το I.T. Center. '
          'Δοκιμάστε ξανά σε λίγο.');
    }
  }

  Future<dynamic> _call(String path,
      {Map<String, String>? fields, ItcPhoto? photo}) async {
    final answer = await _ask(path, fields: fields, photo: photo);
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(answer.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (answer.statusCode >= 200 && answer.statusCode < 300 && data != null) {
      return data;
    }
    final known = data is Map && '${data['code']}'.startsWith('itc_');
    throw ItcError(
        known
            ? '${data['message']}'
            : answer.statusCode == 413
                ? 'Η φωτογραφία είναι πολύ μεγάλη.'
                : 'Κάτι πήγε στραβά. Δοκιμάστε ξανά ή καλέστε μας.',
        answer.statusCode,
        known ? '${data['code']}' : '');
  }
}
