import 'package:material_ui/material_ui.dart';
import 'tv_text_gate.dart';

/// Kompaktes Suchfeld zum Filtern einer Liste (Downloads, NAS-Mediathek).
class FilterField extends StatefulWidget {
  const FilterField({super.key, required this.onChanged, this.hint = 'Suchen …', this.width = 280});

  final ValueChanged<String> onChanged;
  final String hint;
  final double width;

  @override
  State<FilterField> createState() => _FilterFieldState();
}

class _FilterFieldState extends State<FilterField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        height: 44,
        child: TvTextGate(child: TextField(
          controller: _controller,
          onChanged: (v) {
            widget.onChanged(v);
            setState(() {});
          },
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            hintText: widget.hint,
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Leeren',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: _clear,
                  ),
          ),
        )),
      );
}

/// Groß/klein- und umlautunabhängiger Vergleich für Suchfilter.
bool matchesFilter(String text, String query) {
  final q = _fold(query).trim();
  if (q.isEmpty) return true;
  final t = _fold(text);
  return q.split(RegExp(r'\s+')).every(t.contains);
}

String _fold(String s) => s
    .toLowerCase()
    .replaceAll('ä', 'a')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
