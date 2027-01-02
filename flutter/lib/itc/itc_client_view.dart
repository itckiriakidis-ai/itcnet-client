import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'itc_printers.dart';
import 'itc_service.dart';

const _red = Color(0xFFE81820);
const _bg = Color(0xFF18191E);
const _card = Color(0xFF24252B);
const _line = Color(0xFF3B3D46);
const _ink = Color(0xFFF1F2F4);
const _quiet = Color(0xFFA9ACB4);

const kItcPhone = '2384 50 18 50';
const kItcHours = 'Δευτέρα έως Παρασκευή, 09:00-17:00';
const _programs = [
  'SoftOne',
  'GO Retail',
  'Prosvasis GO',
  'Εργάνη',
  _printerProgram,
  'Κάτι άλλο'
];

const _printerProgram = 'Εκτυπωτής';
const kItcNotSure = 'Δεν είμαι σίγουρος';

/// Toner of laser printers; we do not sell ink.
const _toners = {
  'Μαύρο': Color(0xFF000000),
  'Κυανό': Color(0xFF00AEEF),
  'Ματζέντα': Color(0xFFEC008C),
  'Κίτρινο': Color(0xFFFFD800),
};
final _aboutPrinter =
    RegExp('toner|τ[οό]νερ|μελ[αά]ν|drum', caseSensitive: false);

enum ItcPage { home, request, order, list, remote, contact }

/// The whole window of the client edition. It knows nothing about RustDesk, so it can
/// be tested alone; `itc_client_page.dart` connects it to the program.
class ItcClientView extends StatefulWidget {
  final ValueNotifier<ItcPage> page;
  final ItcService service;
  final Future<ItcPhoto?> Function() pickPhoto;

  /// The printer models of this computer, asked when the order page opens.
  final List<String> Function() printers;
  final Widget logo;

  /// The ID of this computer, empty until the server answers.
  final Widget Function(BuildContext, Widget Function(String id)) idBuilder;
  final VoidCallback onCopyId;

  /// Null when this version is installed.
  final VoidCallback? onInstall;

  /// True when [onInstall] replaces an older installed version.
  final bool updates;
  final VoidCallback onSettings;

  const ItcClientView({
    Key? key,
    required this.page,
    required this.service,
    required this.pickPhoto,
    required this.printers,
    required this.logo,
    required this.idBuilder,
    required this.onCopyId,
    required this.onSettings,
    this.onInstall,
    this.updates = false,
  }) : super(key: key);

  @override
  State<ItcClientView> createState() => _ItcClientViewState();
}

class _ItcClientViewState extends State<ItcClientView> {
  final _text = TextEditingController();
  final _phone = TextEditingController();
  final _person = TextEditingController();
  final _afm = TextEditingController();
  final _name = TextEditingController();
  final _surname = TextEditingController();
  final _email = TextEditingController();
  final _replies = <int, _Reply>{};
  String _program = '';
  String _printer = '';
  final _colours = <String>{};
  List<ItcMachine> _printers = [];
  ItcPhoto? _photo;
  String? _error;
  bool _sending = false;

  /// Kept until the request is through, so trying again never makes a second one.
  String _uid = ItcService.newUid();

  ItcService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    widget.page.addListener(_onPage);
    _service.addListener(_onService);
    _prepare();
  }

  @override
  void dispose() {
    widget.page.removeListener(_onPage);
    _service.removeListener(_onService);
    for (final c in [
      _text,
      _phone,
      _person,
      _afm,
      _name,
      _surname,
      _email
    ]) {
      c.dispose();
    }
    for (final r in _replies.values) {
      r.text.dispose();
    }
    super.dispose();
  }

  void _onService() {
    if (mounted) setState(_prepare);
  }

  void _onPage() {
    setState(() {
      _error = null;
      _prepare();
    });
    if (widget.page.value == ItcPage.list) _service.refresh();
  }

  void _prepare() {
    if (_phone.text.isEmpty) _phone.text = _service.phone;
    if (_person.text.isEmpty) _person.text = _service.person;
    final page = widget.page.value;
    if (page == ItcPage.order || page == ItcPage.request) {
      _printers = itcPrinterChoices(_service.machines, widget.printers());
    }
  }

  void _go(ItcPage page) => widget.page.value = page;

  /// Runs one thing at a time and puts what went wrong under the form.
  Future<void> _try(Future<void> Function() work) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    String? error;
    try {
      await work();
    } on ItcError catch (e) {
      error = e.message;
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = error;
        });
      }
    }
  }

  Future<void> _send(ItcKind kind) async {
    final phone = _phone.text.trim();
    final isRequest = kind == ItcKind.request;
    final colours =
        isRequest ? '' : _toners.keys.where(_colours.contains).join(', ');
    final text = [
      if (colours.isNotEmpty) 'Τόνερ: $colours',
      if (_text.text.trim().isNotEmpty) _text.text.trim(),
    ].join('\n');
    String? error;
    if (isRequest && _program.isEmpty) {
      error = 'Διαλέξτε για ποιο πρόγραμμα είναι.';
    } else if (text.isEmpty) {
      error = isRequest
          ? 'Γράψτε μας με λίγα λόγια τι συμβαίνει.'
          : 'Διαλέξτε χρώμα τόνερ ή γράψτε μας τι χρειάζεστε.';
    } else if (!isRequest &&
        _printers.isNotEmpty &&
        _printer.isEmpty &&
        _aboutPrinter.hasMatch(text)) {
      error = 'Διαλέξτε για ποιον εκτυπωτή είναι.';
    } else if (!_phoneOk(phone)) {
      error = 'Γράψτε ένα τηλέφωνο με 10 ψηφία.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    await _try(() async {
      await _service.send(
        uid: _uid,
        kind: kind,
        program: isRequest ? _program : '',
        machine: _aboutPrinters(kind) ? _printer : '',
        text: text,
        phone: phone,
        person: _person.text.trim(),
        photo: _photo,
      );
      if (!mounted) return;
      _uid = ItcService.newUid();
      _text.clear();
      _program = '';
      _printer = '';
      _colours.clear();
      _photo = null;
      _go(ItcPage.list);
    });
  }

  bool _aboutPrinters(ItcKind kind) =>
      kind == ItcKind.order || _program == _printerProgram;

  static final _emailForm = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static bool _phoneOk(String phone) =>
      phone.replaceAll(RegExp(r'\D'), '').length >= 10;

  Future<void> _signUp() async {
    final afm = _afm.text.replaceAll(RegExp(r'\D'), '');
    final name = _name.text.trim();
    final surname = _surname.text.trim();
    final email = _email.text.trim();
    final phone = _phone.text.trim();
    final error = !itcValidAfm(afm)
        ? 'Το ΑΦΜ δεν είναι σωστό. Ελέγξτε τα 9 ψηφία.'
        : name.isEmpty || surname.isEmpty
            ? 'Γράψτε το όνομα και το επώνυμό σας.'
            : email.isNotEmpty && !_emailForm.hasMatch(email)
                ? 'Το email δεν είναι σωστό. Διορθώστε το ή αφήστε το κενό.'
                : phone.isNotEmpty && !_phoneOk(phone)
                    ? 'Το κινητό θέλει 10 ψηφία. Διορθώστε το ή αφήστε το κενό.'
                    : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    await _try(() async {
      await _service.signUp(
          afm: afm, name: name, surname: surname, email: email, phone: phone);
      if (_person.text.isEmpty) _person.text = '$name $surname';
    });
  }

  Future<void> _addPhoto(void Function(ItcPhoto) use) async {
    final photo = await widget.pickPhoto();
    if (photo != null && mounted) setState(() => use(photo));
  }

  Future<void> _answer(ItcTicket ticket, _Reply reply, [String? button]) async {
    if (reply.sending) return;
    final text = button ?? reply.text.text.trim();
    final photo = button == null ? reply.photo : null;
    if (text.isEmpty && photo == null) {
      setState(() => reply.error = 'Γράψτε κάτι ή βάλτε φωτογραφία.');
      return;
    }
    setState(() {
      reply.sending = true;
      reply.error = null;
    });
    String? error;
    try {
      // the same words again are a second try; other words are another message
      final key = '$text|${photo?.name}';
      if (reply.key != key) {
        reply.key = key;
        reply.uid = ItcService.newUid();
      }
      await _service.reply(ticket.id, uid: reply.uid, text: text, photo: photo);
      reply.key = '';
      if (button == null) {
        reply.text.clear();
        reply.photo = null;
      }
    } on ItcError catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      reply.sending = false;
      reply.error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(primary: _red, secondary: _red),
      ),
      child: Material(
        color: _bg,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: _ink, fontSize: 15),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
            child: _buildPage(context),
          ),
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    final page = widget.page.value;
    // help and our phone number are there also before the sign-up
    if (_service.state != ItcState.ready &&
        page != ItcPage.remote &&
        page != ItcPage.contact) {
      return _welcome();
    }
    switch (page) {
      case ItcPage.home:
        return _home();
      case ItcPage.request:
        return _form(ItcKind.request);
      case ItcPage.order:
        return _form(ItcKind.order);
      case ItcPage.list:
        return _list();
      case ItcPage.remote:
        return _remote(context);
      case ItcPage.contact:
        return _sub('Τηλέφωνο και ωράριο', [
          const _Label('Τηλέφωνο'),
          const SelectableText(kItcPhone,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
          const _Label('Ωράριο'),
          const Text(kItcHours),
        ]);
    }
  }

  Widget _top() => Row(children: [
        Expanded(
            child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(height: 46, child: widget.logo))),
        IconButton(
          tooltip: 'Ρυθμίσεις',
          icon: const Icon(Icons.settings_outlined, size: 20, color: _quiet),
          onPressed: widget.onSettings,
        ),
      ]);

  static const _foot = Text(
    'Τηλ. $kItcPhone\n$kItcHours',
    style: TextStyle(fontSize: 13, color: _quiet, height: 1.55),
  );

  /// Until this computer is known to us.
  Widget _welcome() {
    final problem = _service.problem;
    final signUp = _service.state == ItcState.signUp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _top(),
        const SizedBox(height: 10),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (signUp) ...[
                  const _Title('Εγγραφή'),
                  const Text('Μία φορά μόνο, για να ξέρουμε ποιος είστε.',
                      style: TextStyle(color: _quiet, fontSize: 14)),
                  const _Label('ΑΦΜ επιχείρησης'),
                  _field(_afm, const Key('itc-afm'),
                      keyboard: TextInputType.number),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _Label('Όνομα'),
                            _field(_name, const Key('itc-name')),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _Label('Επώνυμο'),
                            _field(_surname, const Key('itc-surname')),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const _Label('Εταιρικό email (προαιρετικό)'),
                  _field(_email, const Key('itc-email'),
                      keyboard: TextInputType.emailAddress),
                  const _Label('Κινητό (προαιρετικό)'),
                  _field(_phone, const Key('itc-phone'),
                      keyboard: TextInputType.phone),
                ] else if (_service.state == ItcState.waiting) ...[
                  const _Title('Λάβαμε την εγγραφή σας'),
                  const Text(
                      'Μόλις την εγκρίνουμε, θα ανοίξει μόνο του. Δεν '
                      'χρειάζεται να κάνετε κάτι.',
                      style: TextStyle(height: 1.45)),
                ] else
                  const Text('Σύνδεση...', style: TextStyle(color: _quiet)),
                if ((_error ?? problem) != null) _Problem(_error ?? problem!),
              ],
            ),
          ),
        ),
        if (signUp) ...[
          const SizedBox(height: 10),
          _sendButton('Εγγραφή', _signUp),
        ],
        const SizedBox(height: 10),
        _RowButton(
            icon: Icons.desktop_windows_outlined,
            label: 'Απομακρυσμένη βοήθεια',
            onTap: () => _go(ItcPage.remote)),
        const SizedBox(height: 8),
        _foot,
      ],
    );
  }

  Widget _home() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _top(),
        const SizedBox(height: 8),
        Text(_service.customer,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: _quiet)),
        const SizedBox(height: 4),
        const Text('Πώς μπορούμε να βοηθήσουμε;',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
              child: _BigButton(
                  icon: Icons.chat_outlined,
                  label: 'Νέο αίτημα',
                  primary: true,
                  onTap: () => _go(ItcPage.request))),
          const SizedBox(width: 12),
          Expanded(
              child: _BigButton(
                  icon: Icons.shopping_cart_outlined,
                  label: 'Παραγγελία',
                  onTap: () => _go(ItcPage.order))),
        ]),
        const SizedBox(height: 12),
        _RowButton(
            icon: Icons.desktop_windows_outlined,
            label: 'Απομακρυσμένη βοήθεια',
            onTap: () => _go(ItcPage.remote)),
        const SizedBox(height: 12),
        _RowButton(
            icon: Icons.list_alt_outlined,
            label: _service.answered ? 'Σας απαντήσαμε' : 'Τα αιτήματά μου',
            count: _service.open,
            onTap: () => _go(ItcPage.list)),
        const Spacer(),
        if (widget.onInstall != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.onInstall,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: Text(widget.updates
                  ? 'Ενημέρωση της εγκατάστασης'
                  : 'Εγκατάσταση σε αυτόν τον υπολογιστή'),
            ),
          ),
        const Divider(color: _line),
        _foot,
      ],
    );
  }

  Widget _form(ItcKind kind) {
    final isRequest = kind == ItcKind.request;
    return _sub(
      isRequest ? 'Νέο αίτημα' : 'Παραγγελία',
      [
        if (isRequest) ...[
          const _Label('Για ποιο πρόγραμμα;'),
          _choices(_programs, {_program}, (p) => _program = p),
        ],
        if (_aboutPrinters(kind) && _printers.isNotEmpty) ...[
          _Label(isRequest
              ? 'Ποιος εκτυπωτής;'
              : 'Αν είναι για εκτυπωτή, για ποιον;'),
          _choices([
            for (final p in _printers) p.name,
            kItcNotSure
          ], {
            _printerName()
          }, (name) {
            final ref = name == kItcNotSure
                ? '?'
                : _printers.firstWhere((p) => p.name == name).ref;
            _printer = _printer == ref ? '' : ref;
          }),
        ],
        if (!isRequest) ...[
          const _Label('Αν είναι τόνερ, ποια χρώματα; (ένα ή περισσότερα)'),
          _choices(_toners.keys.toList(), _colours, (c) {
            if (!_colours.remove(c)) _colours.add(c);
          }, dots: _toners),
        ],
        _Label(isRequest ? 'Τι συμβαίνει;' : 'Τι χρειάζεστε;'),
        _field(_text, const Key('itc-text'),
            lines: 5,
            hint: isRequest
                ? 'π.χ. Δεν τυπώνει το τιμολόγιο'
                : 'π.χ. 2 από κάθε χρώμα, ή ένα ποντίκι'),
        const _Label('Τηλέφωνο για να σας πάρουμε'),
        _field(_phone, const Key('itc-phone'),
            keyboard: TextInputType.phone),
        const _Label('Ποιον να ζητήσουμε; (προαιρετικό)'),
        _field(_person, const Key('itc-person')),
        _photoButton(_photo, () => _addPhoto((p) => _photo = p),
            () => setState(() => _photo = null)),
        if (_error != null) _Problem(_error!),
      ],
      bottom: _sendButton('Αποστολή', () => _send(kind)),
    );
  }

  String _printerName() => _printer == '?'
      ? kItcNotSure
      : _printers
          .firstWhere((p) => p.ref == _printer,
              orElse: () => const ItcMachine('', ''))
          .name;

  Widget _sendButton(String label, VoidCallback onPressed) => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: _red,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFF7A1418),
          disabledForegroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        onPressed: _sending ? null : onPressed,
        child: Text(_sending ? 'Στέλνεται...' : label,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      );

  Widget _photoButton(
          ItcPhoto? photo, VoidCallback onAdd, VoidCallback onRemove) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Flexible(
            child: TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(photo?.name ?? 'Προσθήκη φωτογραφίας',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (photo != null)
            IconButton(
              tooltip: 'Χωρίς φωτογραφία',
              icon: const Icon(Icons.close, size: 18, color: _quiet),
              onPressed: onRemove,
            ),
        ]),
      );

  Widget _choices(
          List<String> options, Set<String> chosen, void Function(String) choose,
          {Map<String, Color> dots = const {}}) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in options)
          ChoiceChip(
            avatar: dots[o] == null
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(
                        color: dots[o],
                        shape: BoxShape.circle,
                        border: Border.all(color: _quiet)),
                    child: const SizedBox.square(dimension: 16)),
            label: Text(o),
            selected: chosen.contains(o),
            showCheckmark: false,
            backgroundColor: _card,
            selectedColor: const Color(0xFF3A1B1F),
            labelStyle: const TextStyle(color: _ink, fontSize: 14),
            side: BorderSide(color: chosen.contains(o) ? _red : _line),
            shape: const StadiumBorder(),
            onSelected: (_) => setState(() {
              choose(o);
              _error = null;
            }),
          ),
      ]);

  Widget _field(TextEditingController controller, Key key,
      {int lines = 1, String? hint, TextInputType? keyboard}) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: color));
    return TextField(
      key: key,
      controller: controller,
      minLines: lines,
      maxLines: lines,
      keyboardType: lines > 1 ? TextInputType.multiline : keyboard,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      style: const TextStyle(color: _ink, fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF7E818A)),
        filled: true,
        fillColor: _card,
        isDense: true,
        contentPadding: const EdgeInsets.all(12),
        enabledBorder: border(_line),
        focusedBorder: border(_red),
      ),
    );
  }

  Widget _list() => _sub('Τα αιτήματά μου', [
        if (_service.problem != null) _Problem(_service.problem!),
        if (_service.tickets.isEmpty)
          const Text('Δεν έχετε στείλει κάτι ακόμα.',
              style: TextStyle(color: _quiet)),
        for (final t in _service.tickets) _ticket(t),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Απαντάμε στο ωράριο 09:00-17:00. Για κάτι επείγον πάρτε μας στο '
            '$kItcPhone.',
            style: TextStyle(color: _quiet, fontSize: 13, height: 1.4),
          ),
        ),
      ]);

  Widget _ticket(ItcTicket t) {
    final reply = _replies.putIfAbsent(t.id, _Reply.new);
    return Container(
      key: ValueKey(t.id),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: t.answered ? _red : _line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            [
              t.kind == ItcKind.order ? 'Παραγγελία' : 'Αίτημα',
              if (t.program.isNotEmpty) t.program,
              if (t.machine.isNotEmpty) t.machine,
            ].join(' · '),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        SelectableText(t.text),
        if (t.photo) _photoLink(t),
        for (final m in t.messages) _message(t, m),
        if (t.answered && t.messages.last.options.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in t.messages.last.options)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: _ink,
                      side: const BorderSide(color: _red)),
                  onPressed: reply.sending ? null : () => _answer(t, reply, o),
                  child: Text(o),
                ),
            ]),
          ),
        if (!t.closed) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: _field(reply.text, Key('itc-reply-${t.id}'),
                    hint: t.answered ? 'Η απάντησή σας' : 'Ξεχάσατε κάτι;')),
            IconButton(
              tooltip: 'Αποστολή',
              icon: Icon(reply.sending ? Icons.hourglass_empty : Icons.send,
                  size: 20, color: _red),
              onPressed: reply.sending ? null : () => _answer(t, reply),
            ),
          ]),
          _photoButton(reply.photo, () => _addPhoto((p) => reply.photo = p),
              () => setState(() => reply.photo = null)),
        ],
        if (reply.error != null) _Problem(reply.error!),
        const SizedBox(height: 6),
        Text(
          [
            t.number,
            itcWhen(t.created),
            t.closed
                ? 'Έκλεισε'
                : t.answered
                    ? 'Περιμένουμε απάντησή σας'
                    : 'Το λάβαμε',
          ].join(' · '),
          style: const TextStyle(color: _quiet, fontSize: 12),
        ),
      ]),
    );
  }

  Widget _photoLink(ItcTicket t, [ItcMessage? m]) => TextButton.icon(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _PhotoView(_service.photo(t.id, m?.id)),
        ),
        icon: const Icon(Icons.image_outlined, size: 18),
        label: const Text('Άνοιγμα φωτογραφίας'),
      );

  Widget _message(ItcTicket t, ItcMessage m) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
            border: Border(
                left: BorderSide(color: m.ours ? _red : _line, width: 2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.ours ? 'I.T. Center' : 'Εσείς',
              style: const TextStyle(color: _quiet, fontSize: 12)),
          if (m.text.isNotEmpty) SelectableText(m.text),
          if (m.photo) _photoLink(t, m),
        ]),
      );

  Widget _remote(BuildContext context) => _sub('Απομακρυσμένη βοήθεια', [
        const Text(
          'Πείτε στον τεχνικό μας αυτόν τον αριθμό. Θα σας ζητηθεί να πατήσετε '
          '«Αποδοχή» πριν δει την οθόνη σας.',
          style: TextStyle(height: 1.45),
        ),
        const _Label('Ο αριθμός σας'),
        widget.idBuilder(
          context,
          (id) => id.isEmpty
              ? const Text('Σύνδεση...', style: TextStyle(color: _quiet))
              : Row(children: [
                  Expanded(
                    child: SelectableText(id,
                        style: const TextStyle(
                            fontSize: 28, fontWeight: FontWeight.w600)),
                  ),
                  IconButton(
                    tooltip: 'Αντιγραφή',
                    icon: const Icon(Icons.copy, size: 20, color: _quiet),
                    onPressed: widget.onCopyId,
                  ),
                ]),
        ),
        const SizedBox(height: 16),
        const Text(
          'Δώστε τον μόνο όταν μιλάτε με το I.T. Center KiriakidiS '
          'στο $kItcPhone.',
          style: TextStyle(color: _quiet, fontSize: 13, height: 1.4),
        ),
      ]);

  Widget _sub(String title, List<Widget> children, {Widget? bottom}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            IconButton(
              tooltip: 'Πίσω',
              icon: const Icon(Icons.arrow_back, color: _ink),
              onPressed: () => _go(ItcPage.home),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 6),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children),
            ),
          ),
          if (bottom != null) ...[const SizedBox(height: 10), bottom],
        ],
      );
}

/// A photo of the customer over the whole window, with zoom.
class _PhotoView extends StatelessWidget {
  final Future<Uint8List> photo;
  const _PhotoView(this.photo);

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
        backgroundColor: _bg,
        child: Stack(children: [
          Positioned.fill(
            child: FutureBuilder<Uint8List>(
              future: photo,
              builder: (context, answer) {
                final error = answer.error;
                if (error != null) {
                  return Center(
                      child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: _Problem(error is ItcError
                              ? error.message
                              : 'Η φωτογραφία δεν άνοιξε.')));
                }
                final bytes = answer.data;
                if (bytes == null) {
                  return const Center(
                      child:
                          Text('Ανοίγει...', style: TextStyle(color: _quiet)));
                }
                return InteractiveViewer(
                  maxScale: 6,
                  child: Image.memory(bytes, fit: BoxFit.contain),
                );
              },
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filled(
              style: IconButton.styleFrom(
                  backgroundColor: _card, foregroundColor: _ink),
              tooltip: 'Κλείσιμο',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ]),
      );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(text, style: const TextStyle(color: _quiet, fontSize: 13)),
      );
}

class _Tile extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool primary;
  final double height;
  const _Tile(
      {required this.child,
      required this.onTap,
      required this.height,
      this.primary = false});

  @override
  Widget build(BuildContext context) => Material(
        color: primary ? _red : _card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: primary ? _red : _line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
              height: height,
              padding: const EdgeInsets.all(14),
              child: child),
        ),
      );
}

class _BigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;
  const _BigButton(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.primary = false});

  @override
  Widget build(BuildContext context) => _Tile(
        height: 104,
        primary: primary,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, size: 28, color: _ink),
            Text(label,
                style: const TextStyle(
                    color: _ink, fontSize: 16, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}

class _RowButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;
  const _RowButton(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.count = 0});

  @override
  Widget build(BuildContext context) => _Tile(
        height: 58,
        onTap: onTap,
        child: Row(children: [
          Icon(icon, size: 26, color: _ink),
          const SizedBox(width: 14),
          Expanded(
            child: Text(label,
                style: const TextStyle(
                    color: _ink, fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          if (count > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                  color: _red, borderRadius: BorderRadius.circular(12)),
              child: Text('$count',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
            ),
        ]),
      );
}

class _Title extends StatelessWidget {
  final String text;
  const _Title(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
      );
}

class _Problem extends StatelessWidget {
  final String text;
  const _Problem(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(text,
            style: const TextStyle(color: Color(0xFFFF8A8E), fontSize: 14)),
      );
}

/// What the customer is writing under one of his requests.
class _Reply {
  final text = TextEditingController();
  ItcPhoto? photo;
  String? error;
  bool sending = false;
  String key = '';
  String uid = '';
}

String itcWhen(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

bool itcValidAfm(String afm) {
  if (!RegExp(r'^\d{9}$').hasMatch(afm) || afm == '000000000') return false;
  var sum = 0;
  for (var i = 0; i < 8; i++) {
    sum += int.parse(afm[i]) << (8 - i);
  }
  return sum % 11 % 10 == int.parse(afm[8]);
}
