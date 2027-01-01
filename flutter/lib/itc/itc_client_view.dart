import 'package:flutter/material.dart';

import 'itc_requests.dart';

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
  'Εκτυπωτής',
  'Κάτι άλλο'
];

const kItcNotSure = 'Δεν είμαι σίγουρος';
final _aboutPrinter =
    RegExp('toner|τ[οό]νερ|μελ[αά]ν|drum', caseSensitive: false);

enum ItcPage { home, request, order, list, remote, contact }

/// The whole window of the client edition. It knows nothing about RustDesk, so it can
/// be tested alone; `itc_client_page.dart` connects it to the program.
class ItcClientView extends StatefulWidget {
  final ValueNotifier<ItcPage> page;
  final ItcRequestStore store;

  /// The printer models of this computer, asked when the order page opens.
  final List<String> Function() printers;
  final Widget logo;

  /// The ID of this computer, empty until the server answers.
  final Widget Function(BuildContext, Widget Function(String id)) idBuilder;
  final VoidCallback onCopyId;

  /// Null when the program is installed.
  final VoidCallback? onInstall;
  final VoidCallback onSettings;

  const ItcClientView({
    Key? key,
    required this.page,
    required this.store,
    required this.printers,
    required this.logo,
    required this.idBuilder,
    required this.onCopyId,
    required this.onSettings,
    this.onInstall,
  }) : super(key: key);

  @override
  State<ItcClientView> createState() => _ItcClientViewState();
}

class _ItcClientViewState extends State<ItcClientView> {
  final _text = TextEditingController();
  final _phone = TextEditingController();
  String _program = '';
  String _printer = '';
  List<String> _printers = [];
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.page.addListener(_onPage);
    _readPrinters();
  }

  @override
  void dispose() {
    widget.page.removeListener(_onPage);
    _text.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _onPage() => setState(() {
        _error = null;
        _readPrinters();
      });

  void _readPrinters() {
    if (widget.page.value == ItcPage.order) _printers = widget.printers();
  }

  void _go(ItcPage page) => widget.page.value = page;

  Future<void> _save(ItcKind kind) async {
    if (_saving) return;
    final text = _text.text.trim();
    final phone = _phone.text.trim();
    final isRequest = kind == ItcKind.request;
    String? error;
    if (isRequest && _program.isEmpty) {
      error = 'Διαλέξτε για ποιο πρόγραμμα είναι.';
    } else if (text.isEmpty) {
      error = isRequest
          ? 'Γράψτε μας με λίγα λόγια τι συμβαίνει.'
          : 'Γράψτε μας τι χρειάζεστε.';
    } else if (!isRequest &&
        _printers.isNotEmpty &&
        _printer.isEmpty &&
        _aboutPrinter.hasMatch(text)) {
      error = 'Διαλέξτε για ποιον εκτυπωτή είναι.';
    } else if (phone.replaceAll(RegExp(r'\D'), '').length < 10) {
      error = 'Γράψτε ένα τηλέφωνο με 10 ψηφία.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _saving = true;
    try {
      await widget.store.add(ItcRequest(
        kind: kind,
        program: isRequest ? _program : '',
        printer: isRequest ? '' : _printer,
        text: text,
        phone: phone,
        created: DateTime.now(),
      ));
    } finally {
      _saving = false;
    }
    if (!mounted) return;
    _text.clear();
    _program = '';
    _printer = '';
    _go(ItcPage.list);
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
    switch (widget.page.value) {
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

  Widget _home() {
    final waiting = widget.store.load().length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(height: 46, child: widget.logo))),
          IconButton(
            tooltip: 'Ρυθμίσεις',
            icon: const Icon(Icons.settings_outlined, size: 20, color: _quiet),
            onPressed: widget.onSettings,
          ),
        ]),
        const SizedBox(height: 14),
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
            label: 'Τα αιτήματά μου',
            count: waiting,
            onTap: () => _go(ItcPage.list)),
        const Spacer(),
        if (widget.onInstall != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.onInstall,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Εγκατάσταση σε αυτόν τον υπολογιστή'),
            ),
          ),
        const Divider(color: _line),
        const Text(
          'Δοκιμαστική έκδοση\nΤηλ. $kItcPhone\n$kItcHours',
          style: TextStyle(fontSize: 13, color: _quiet, height: 1.55),
        ),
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
          _choices(_programs, _program, (p) => _program = p),
        ] else if (_printers.isNotEmpty) ...[
          const _Label('Αν είναι για εκτυπωτή, για ποιον;'),
          _choices([..._printers, kItcNotSure], _printer,
              (p) => _printer = p == _printer ? '' : p),
        ],
        _Label(isRequest ? 'Τι συμβαίνει;' : 'Τι χρειάζεστε;'),
        _field(_text, const Key('itc-text'),
            lines: 5,
            hint: isRequest
                ? 'π.χ. Δεν τυπώνει το τιμολόγιο'
                : 'π.χ. 2 toner'),
        const _Label('Τηλέφωνο για να σας πάρουμε'),
        _field(_phone, const Key('itc-phone'),
            keyboard: TextInputType.phone),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!,
                style: const TextStyle(color: Color(0xFFFF8A8E), fontSize: 14)),
          ),
      ],
      bottom: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: _red,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        onPressed: () => _save(kind),
        child: const Text('Αποθήκευση',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _choices(
          List<String> options, String chosen, void Function(String) choose) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in options)
          ChoiceChip(
            label: Text(o),
            selected: chosen == o,
            showCheckmark: false,
            backgroundColor: _card,
            selectedColor: const Color(0xFF3A1B1F),
            labelStyle: const TextStyle(color: _ink, fontSize: 14),
            side: BorderSide(color: chosen == o ? _red : _line),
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

  Widget _list() {
    final items = widget.store.load();
    return _sub('Τα αιτήματά μου', [
      if (items.isEmpty)
        const Text('Δεν έχετε γράψει κάτι ακόμα.',
            style: TextStyle(color: _quiet))
      else ...[
        const Text(
          'Δοκιμαστική έκδοση: μένουν σε αυτόν τον υπολογιστή και δεν '
          'στέλνονται ακόμα. Για κάτι επείγον πάρτε μας στο $kItcPhone.',
          style: TextStyle(color: Color(0xFFFFC46B), fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 12),
        for (final r in items) _RequestCard(request: r),
      ],
    ]);
  }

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

class _RequestCard extends StatelessWidget {
  final ItcRequest request;
  const _RequestCard({required this.request});

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final d = request.created;
    final title = request.kind == ItcKind.order
        ? [
            'Παραγγελία',
            if (request.printer.isNotEmpty)
              request.printer == kItcNotSure
                  ? 'ο εκτυπωτής δεν είναι σίγουρος'
                  : request.printer
          ].join(' · ')
        : 'Αίτημα · ${request.program}';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(request.text, maxLines: 4, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 6),
        Text(
          '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}'
          ' · Δεν έχει σταλεί',
          style: const TextStyle(color: _quiet, fontSize: 12),
        ),
      ]),
    );
  }
}
