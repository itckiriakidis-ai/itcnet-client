import 'package:flutter/material.dart';

/// Our technicians. The plugin on our site knows which Soft1 user each name is.
const kItcTechnicians = ['Νίκος', 'Γρηγόρης', 'Ραφαήλ'];

/// Who works on this computer now. A technician may use many computers and a computer
/// may serve many technicians, so the name is chosen here and goes with every connection.
/// Knows nothing about RustDesk; `itc_client_page.dart` connects it to the program.
class ItcTechnicianBar extends StatefulWidget {
  final String name;

  /// A computer that many use: ask again every time the program opens.
  final bool shared;
  final void Function(String name, bool shared) onChanged;

  const ItcTechnicianBar(
      {Key? key,
      required this.name,
      required this.shared,
      required this.onChanged})
      : super(key: key);

  @override
  State<ItcTechnicianBar> createState() => _ItcTechnicianBarState();
}

class _ItcTechnicianBarState extends State<ItcTechnicianBar> {
  late String _name = kItcTechnicians.contains(widget.name) ? widget.name : '';
  late bool _shared = widget.shared;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (_shared && _name.isNotEmpty) {
      _name = '';
      widget.onChanged(_name, _shared); // nobody works under the last name
    }
    if (_name.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
    }
  }

  Future<void> _ask() async {
    if (_asking || !mounted) return;
    _asking = true;
    final must = _name.isEmpty;
    await showDialog<void>(
      context: context,
      barrierDismissible: !must,
      builder: (context) => PopScope(
        canPop: !must,
        child: StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: const Text('Ποιος είσαι;'),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                      'Με αυτό το όνομα γράφονται στο Soft1 οι συνδέσεις που κάνεις από εδώ.'),
                  const SizedBox(height: 16),
                  for (final name in kItcTechnicians)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: name == _name
                                ? const BorderSide(
                                    color: Color(0xFFE81820), width: 2)
                                : null,
                          ),
                          onPressed: () {
                            setState(() => _name = name);
                            widget.onChanged(_name, _shared);
                            Navigator.of(context).pop();
                          },
                          child: Text(name,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: const Text(
                        'Κοινός υπολογιστής: να ρωτάει κάθε φορά που ανοίγει'),
                    value: _shared,
                    onChanged: (value) {
                      update(() => _shared = value ?? false);
                      widget.onChanged(_name, _shared);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _asking = false;
  }

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).textTheme.titleLarge?.color;
    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 11, top: 4, bottom: 8),
      child: Row(
        children: [
          Container(width: 2, height: 42, color: const Color(0xFFE81820)),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Συνδέεσαι ως',
                    style:
                        TextStyle(fontSize: 14, color: ink?.withOpacity(0.5))),
                Text(_name.isEmpty ? 'Κανένας' : _name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color:
                            _name.isEmpty ? const Color(0xFFE81820) : ink)),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 36)),
            onPressed: _ask,
            child: const Text('Αλλαγή', style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
