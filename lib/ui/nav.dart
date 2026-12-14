import 'package:material_ui/material_ui.dart';

Future<T?> pushPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

Future<T?> replacePage<T>(BuildContext context, Widget page) =>
    Navigator.of(context)
        .pushReplacement<T, Object?>(MaterialPageRoute(builder: (_) => page));
