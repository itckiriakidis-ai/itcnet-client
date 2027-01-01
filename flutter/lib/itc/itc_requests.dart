import 'dart:convert';

enum ItcKind { request, order }

/// A request or an order the customer wrote on this computer.
class ItcRequest {
  final ItcKind kind;
  final String program;

  /// The printer an order is for, empty when it is not about one.
  final String printer;
  final String text;
  final String phone;
  final DateTime created;

  const ItcRequest({
    required this.kind,
    required this.text,
    required this.phone,
    required this.created,
    this.program = '',
    this.printer = '',
  });

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'program': program,
        'printer': printer,
        'text': text,
        'phone': phone,
        'created': created.toUtc().toIso8601String(),
      };

  static ItcRequest? fromJson(dynamic json) {
    if (json is! Map) return null;
    final created = DateTime.tryParse('${json['created']}');
    final text = json['text'];
    if (created == null || text is! String) return null;
    return ItcRequest(
      kind: json['kind'] == ItcKind.order.name ? ItcKind.order : ItcKind.request,
      program: '${json['program'] ?? ''}',
      printer: '${json['printer'] ?? ''}',
      text: text,
      phone: '${json['phone'] ?? ''}',
      created: created.toLocal(),
    );
  }
}

/// Keeps the requests on this computer. Nothing is sent yet: the receiving side on
/// kiriakidis.biz is the next step, and the window says so.
class ItcRequestStore {
  static const _max = 100;

  final String Function() read;
  final Future<void> Function(String) write;

  ItcRequestStore({required this.read, required this.write});

  /// Newest first. An unreadable store counts as empty.
  List<ItcRequest> load() {
    try {
      final data = jsonDecode(read());
      if (data is! List) return [];
      return data.map(ItcRequest.fromJson).whereType<ItcRequest>().toList();
    } on FormatException {
      return [];
    }
  }

  Future<void> add(ItcRequest request) => write(jsonEncode(
      [request, ...load()].take(_max).map((e) => e.toJson()).toList()));
}
